import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/transactions/repeating_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/utils/repeats.dart';

Transaction rent({String? account = 'a', String title = 'Rent'}) => Transaction(
  id: 'first',
  description: title,
  amount: 100,
  category: 'Rent',
  type: 'expense',
  date: DateTime(2026, 1, 31, 9),
  accountId: account,
);

Repeat repeat({
  RepeatEvery every = RepeatEvery.month,
  DateTime? start,
  int done = 0,
  bool auto = true,
  String id = 'r',
  Transaction? template,
}) => Repeat(
  id: id,
  template: template ?? rent(),
  every: every,
  start: start ?? DateTime(2026, 1, 31, 9),
  done: done,
  auto: auto,
);

Future<List<Transaction>> all() => DataManager.getTransactions();
Future<double> balance() async =>
    (await DataManager.getAccounts()).single.balance;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await Repeats.load();
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'Bank', type: 'bank', balance: 1000),
    ]);
  });

  test('keeps to its day, also after a shorter month', () {
    String days(RepeatEvery e, int n) => [
      for (var i = 0; i < n; i++)
        '${repeat(every: e).dateOf(i)}'.substring(0, 16),
    ].join(', ');
    expect(
      days(RepeatEvery.month, 4),
      '2026-01-31 09:00, 2026-02-28 09:00, 2026-03-31 09:00, 2026-04-30 09:00',
    );
    expect(days(RepeatEvery.week, 2), '2026-01-31 09:00, 2026-02-07 09:00');
    expect(days(RepeatEvery.quarter, 2), '2026-01-31 09:00, 2026-04-30 09:00');
    expect(
      repeat(every: RepeatEvery.year, start: DateTime(2024, 2, 29)).dateOf(4),
      DateTime(2028, 2, 29),
    );
  });

  test('adds what is due, once, and catches up', () async {
    await Repeats.save(repeat());
    final now = DateTime(2026, 3, 31, 10);
    expect(await Repeats.addDue(now: now), 3);
    expect(await Repeats.addDue(now: now), 0);
    final added = await all();
    expect([for (final t in added) t.date.month], [1, 2, 3]);
    expect(added.first.id, 'repeat_r_20260131');
    expect(await balance(), 700);
    // Also after starting the app again, or if saving the count failed.
    await Repeats.load();
    expect(Repeats.all.value.single.next, DateTime(2026, 4, 30, 9));
    await Repeats.save(repeat());
    expect(await Repeats.addDue(now: now), 0);
    expect(await balance(), 700);
    expect(Repeats.of(added.last)!.id, 'r');
  });

  test('leaves out what an SMS or the user added already', () async {
    Transaction other(String id, DateTime at, {String? notes, String? title}) =>
        Transaction(
          id: id,
          description: title ?? 'LANDLORD',
          amount: 100,
          category: 'Rent',
          type: 'expense',
          date: at,
          notes: notes,
        );
    await DataManager.saveTransactions([
      other('sms', DateTime(2026, 2, 2), notes: 'Imported from SMS · Ref 1'),
      other('hand', DateTime(2026, 2, 27), title: 'rent '),
      // Something else for the same amount.
      other('shoes', DateTime(2026, 3, 31), title: 'Shoes'),
    ]);
    await Repeats.save(repeat());
    expect(await Repeats.addDue(now: DateTime(2026, 3, 31, 10)), 1);
    expect((await all()).last.date, DateTime(2026, 3, 31, 9));
  });

  test('stops when the account is gone', () async {
    await Repeats.save(repeat(template: rent(account: 'gone')));
    expect(await Repeats.addDue(now: DateTime(2026, 5)), 0);
    expect(Repeats.all.value.single.paused, isTrue);
    expect(await all(), isEmpty);
  });

  test('one that asks waits to be added or skipped', () async {
    await Repeats.save(repeat(auto: false));
    final now = DateTime(2026, 2, 28, 10);
    expect(await Repeats.addDue(now: now), 0);
    await Repeats.skip(Repeats.waiting(now).single);
    await Repeats.add(Repeats.waiting(now).single);
    expect(Repeats.waiting(now), isEmpty);
    expect((await all()).single.date, DateTime(2026, 2, 28, 9));
    expect(await balance(), 900);
  });

  test('starting again leaves out the days in between', () {
    expect(
      repeat().fromToday(DateTime(2026, 5, 31, 20)).next,
      DateTime(2026, 5, 31, 9),
    );
    expect(
      repeat().fromToday(DateTime(2026, 6, 1)).next,
      DateTime(2026, 6, 30, 9),
    );
  });

  Future<void> tapOn(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('is set up while adding a transaction', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: AddTransactionScreen(categories: [], currency: '₹'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Title'), 'Gym');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '50');
    expect(find.text('Add by itself'), findsNothing);
    await tapOn(tester, find.text('Does not repeat'));
    await tapOn(tester, find.text('Every month').last);
    expect(find.text('Add by itself'), findsOneWidget);
    await tapOn(tester, find.widgetWithText(ElevatedButton, 'Add Transaction'));

    final t = (await all()).single;
    final r = Repeats.all.value.single;
    expect((r.id, r.done, r.auto, r.template.title), (t.id, 1, true, 'Gym'));
    expect(r.next.isAfter(DateTime.now()), isTrue);
    expect(await Repeats.addDue(), 0);
  });

  testWidgets('the page adds, changes, pauses and stops them', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final today = DateTime.now();
    await Repeats.save(
      repeat(auto: false, start: DateTime(today.year, today.month, today.day)),
    );
    await Repeats.save(
      repeat(
        id: 'sip',
        template: rent(title: 'SIP'),
        start: DateTime(today.year, today.month, today.day + 3),
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(home: RepeatingScreen(currency: '₹')),
    );
    await tester.pumpAndSettle();
    expect(find.text('₹200'), findsOneWidget);
    expect(find.text('To add'), findsOneWidget);
    await tapOn(tester, find.widgetWithText(FilledButton, 'Add'));
    expect(find.text('To add'), findsNothing);
    expect(await balance(), 900);

    await tapOn(tester, find.text('SIP'));
    await tapOn(tester, find.text('Edit'));
    expect(find.text('Repeating Transaction'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '250');
    await tapOn(tester, find.widgetWithText(ElevatedButton, 'Save'));
    // Changing it adds nothing by itself.
    expect(await all(), hasLength(1));
    expect(find.text('₹350'), findsOneWidget);

    await tapOn(tester, find.text('SIP'));
    await tapOn(tester, find.text('Pause'));
    expect(find.text('Paused'), findsOneWidget);
    await tapOn(tester, find.text('SIP'));
    await tapOn(tester, find.text('Resume'));
    expect(find.text('Paused'), findsNothing);
    await tapOn(tester, find.text('SIP'));
    await tapOn(tester, find.text('Stop'));
    expect(find.text('SIP'), findsNothing);
    await tapOn(tester, find.text('Undo'));
    expect(find.text('SIP'), findsOneWidget);
  });
}
