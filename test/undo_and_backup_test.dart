import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/services/backup.dart';
import 'package:spendwise/services/transaction_balance_service.dart';
import 'package:spendwise/utils/budget.dart';
import 'package:spendwise/utils/recently_deleted.dart';

import 'loan_report_test.dart' show loan;

Transaction txn(
  String id, {
  double amount = 100,
  String type = 'expense',
  String? from = 'a',
  String? to,
}) => Transaction(
  id: id,
  description: 'Item $id',
  amount: amount,
  category: 'Food',
  type: type,
  date: DateTime(2026, 12, 5, 10),
  accountId: from,
  toAccountId: to,
);

Account account(String id, {bool usual = false}) => Account(
  id: id,
  name: 'Bank $id',
  type: 'bank',
  balance: 1000,
  isDefault: usual,
);

Future<double> balance([String id = 'a']) async =>
    (await DataManager.getAccounts()).firstWhere((a) => a.id == id).balance;

Future<List<String>> ids() async => [
  for (final t in await DataManager.getTransactions()) t.id,
];

void main() {
  late Directory folder;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await BudgetPlans.load();
    await DataManager.saveAccounts([account('a'), account('b')]);
    folder = Directory.systemTemp.createTempSync('spendwise_test');
    AutoBackups.folder = () async => folder;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  group('deleting', () {
    test('a transaction takes its balance along, both ways', () async {
      final t = txn('1');
      await DataManager.saveTransaction(t);
      await TransactionBalanceService.update(added: [t]);
      expect(await balance(), 900);
      var changes = 0;
      void count() => changes++;
      DataManager.changes.addListener(count);
      addTearDown(() => DataManager.changes.removeListener(count));

      final d = await RecentlyDeleted.transaction(t);
      expect(await ids(), isEmpty);
      expect(await balance(), 1000);
      expect((await RecentlyDeleted.load()).single.name, 'Item 1');
      await RecentlyDeleted.restore(d);
      // Twice changes nothing.
      await RecentlyDeleted.restore(d);
      expect(await ids(), ['1']);
      expect(await balance(), 900);
      expect(await RecentlyDeleted.load(), isEmpty);
      expect(changes, 1);
    });

    test('everything else comes back as it was', () async {
      final l = loan()..refreshRemaining();
      await DataManager.saveLoan(l);
      final a = (await DataManager.getAccounts()).first;
      final c = (await DataManager.getCategories()).first;
      final before = [
        for (final k in DataManager.collections)
          json.encode(await DataManager.readStored(k)),
      ];
      final gone = [
        await RecentlyDeleted.account(a),
        await RecentlyDeleted.loan((await DataManager.getLoans()).single),
        await RecentlyDeleted.category(c),
      ];
      expect(await DataManager.getLoans(), isEmpty);
      expect((await RecentlyDeleted.load()).length, 3);
      for (final d in gone) {
        await RecentlyDeleted.restore(d);
      }
      for (final (i, k) in DataManager.collections.indexed) {
        Set<String> items(String text) => {
          for (final e in json.decode(text) as List)
            json.encode({...e as Map}..remove('updatedAt')),
        };
        expect(
          items(json.encode(await DataManager.readStored(k))),
          items(before[i]),
          reason: k,
        );
      }
    });

    test('is forgotten after 30 days', () async {
      await DataManager.saveTransaction(txn('1'));
      await RecentlyDeleted.transaction(txn('1'));
      final later = DateTime.now().add(const Duration(days: 29, hours: 23));
      expect(await RecentlyDeleted.load(now: later), hasLength(1));
      expect(
        await RecentlyDeleted.load(now: later.add(const Duration(hours: 2))),
        isEmpty,
      );
    });

    testWidgets('can be undone from the message', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => EditTransactionScreen(
                      transaction: txn('1'),
                      categories: const [],
                      currency: '₹',
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await DataManager.saveTransaction(txn('1'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete));
      await tester.pumpAndSettle();
      expect(find.textContaining('"Item 1" will be deleted'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(await ids(), isEmpty);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await ids(), ['1']);
    });
  });

  test('there is one default account', () async {
    expect(DataManager.usualAccount([account('a'), account('b')])!.id, 'a');
    await DataManager.saveAccountAsOnlyDefault(account('a', usual: true));
    await DataManager.saveAccountAsOnlyDefault(account('b', usual: true));
    final all = await DataManager.getAccounts();
    expect([for (final a in all) a.isDefault], [false, true]);
    expect(DataManager.usualAccount(all)!.id, 'b');
    expect(DataManager.usualAccount([]), isNull);
  });

  testWidgets('a new transaction starts with the default account', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await DataManager.saveAccountAsOnlyDefault(account('b', usual: true));
    await tester.pumpWidget(
      const MaterialApp(
        home: AddTransactionScreen(categories: [], currency: '₹'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bank b'), findsOneWidget);
    expect(find.text('Bank a'), findsNothing);
  });

  group('backup', () {
    test('brings back everything as it was', () async {
      final prefs = await SharedPreferences.getInstance();
      await DataManager.saveTransactions([txn('1'), txn('2')]);
      await BudgetPlans.put(BudgetPlan(from: DateTime(2026, 12), amount: 5000));
      await prefs.setString('currency', r'$');
      await prefs.setStringList('importHandledMessages', ['m1']);
      await prefs.setInt('smsSyncedUpTo', 7);
      await prefs.setString('security_pin_hash', 'secret');
      final text = (await Backup.take()).encode();
      expect(text, isNot(contains('secret')));

      await DataManager.saveTransactions([txn('2', amount: 5), txn('3')]);
      await DataManager.deleteAccount('b');
      await BudgetPlans.put(BudgetPlan(from: DateTime(2026, 12), amount: 1));
      await prefs.setString('currency', '₹');
      await prefs.setStringList('importHandledMessages', ['m1', 'm2']);
      await prefs.setInt('smsSyncedUpTo', 9);

      await Backup.decode(text).restore();
      expect(await ids(), ['1', '2']);
      expect((await DataManager.getTransactions()).last.amount, 100);
      expect(await DataManager.getAccounts(), hasLength(2));
      expect(BudgetPlans.on(DateTime(2026, 12, 9))!.amount, 5000);
      expect(prefs.getString('currency'), r'$');
      expect(prefs.getStringList('importHandledMessages'), ['m1']);
      expect(prefs.getInt('smsSyncedUpTo'), 7);
      expect(prefs.getString('security_pin_hash'), 'secret');

      // How it was before that is kept.
      final copy = (await AutoBackups.list()).single;
      expect(copy.transactions, 2);
      await (await AutoBackups.read(copy)).restore();
      expect(await ids(), ['2', '3']);
    });

    test('keeps dates the server stored its own way', () {
      final backup = Backup(DateTime(2026), {
        'loans': [
          {'id': 'l', 'startDate': Timestamp.fromDate(DateTime(2025, 3, 4))},
        ],
      }, const {});
      expect(
        Backup.decode(backup.encode()).data['loans']!.single['startDate'],
        '2025-03-04T00:00:00.000',
      );
    });

    test('refuses other files and leaves everything alone', () async {
      await DataManager.saveTransactions([txn('1')]);
      final good = json.decode((await Backup.take()).encode()) as Map;
      for (final bad in [
        '',
        'hello',
        '[]',
        '{"app":"Other"}',
        json.encode({...good, 'format': 2}),
        json.encode({...good, 'at': 'x'}),
        json.encode({
          ...good,
          'data': {
            'transactions': [
              {'amount': 1},
            ],
          },
        }),
      ]) {
        expect(() => Backup.decode(bad), throwsA(isA<BackupProblem>()));
      }
      expect(await ids(), ['1']);
      File('${folder.path}/20261201T100000-5.json.gz').writeAsStringSync('no');
      final copy = (await AutoBackups.list()).single;
      expect(() => AutoBackups.read(copy), throwsA(isA<BackupProblem>()));
    });

    test('is made once a day, and old ones make room', () async {
      Future<void> onDay(int day, [int hour = 9]) =>
          AutoBackups.daily(now: DateTime(2026, 12, day, hour));
      await onDay(1);
      expect(await AutoBackups.list(), isEmpty, reason: 'nothing to keep');

      await DataManager.saveTransactions([
        for (var i = 0; i < 9; i++) txn('$i'),
      ]);
      await onDay(1);
      await onDay(1, 20);
      expect(await AutoBackups.list(), hasLength(1));
      // Most go missing without anyone noticing.
      await DataManager.saveTransactions([txn('1')]);
      for (var day = 2; day <= 20; day++) {
        await onDay(day);
      }
      final copies = await AutoBackups.list();
      expect(copies, hasLength(15));
      expect(copies.first.at, DateTime(2026, 12, 20, 9));
      expect((copies.last.at.day, copies.last.transactions), (1, 9));
      expect(copies[copies.length - 2].at.day, 7);
      expect(folder.listSync(), hasLength(15));
    });
  });
}
