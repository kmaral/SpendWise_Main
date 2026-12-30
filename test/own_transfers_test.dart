import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/services/message_import_service.dart';
import 'package:spendwise/services/sms_auto_sync.dart';
import 'package:spendwise/services/transaction_message_parser.dart';

final noon = DateTime(2026, 12, 20, 12);

ParsedMessage sms(
  String id,
  String type, {
  double amount = 500,
  String last4 = '1111',
  String? ref,
  String? who,
  int hours = 0,
  bool card = false,
  String text = 'moved',
}) => ParsedMessage(
  id: id,
  sender: 'BANK',
  date: noon.add(Duration(hours: hours)),
  amount: amount,
  type: type,
  merchant: who,
  last4: last4,
  reference: ref,
  isCreditCard: card,
  snippet: text,
);

ParsedMessage out(String id, {String? ref, String? who, double amount = 500}) =>
    sms(id, 'expense', ref: ref, who: who, amount: amount);
ParsedMessage into(String id, {String? ref, int hours = 1, String? who}) =>
    sms(id, 'income', last4: '2222', ref: ref, hours: hours, who: who);
ParsedMessage billPaid(String id, {int hours = 1}) => sms(
  id,
  'income',
  last4: '3333',
  hours: hours,
  card: true,
  text: 'payment received',
);

Future<List<ImportCandidate>> found(List<ParsedMessage> messages) =>
    MessageImportService.buildCandidates(messages);

Future<List<double>> balances() async => [
  for (final a in await DataManager.getAccounts()) a.balance,
];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await DataManager.saveAccounts([
      for (final n in ['1111', '2222'])
        Account(
          id: 'a$n',
          name: 'Bank $n',
          type: 'bank',
          balance: 1000,
          accountNumber: '9999$n',
        ),
    ]);
    await DataManager.saveCreditCards([
      CreditCard(
        id: 'c',
        name: 'Visa',
        creditLimit: 10000,
        outstandingAmount: 800,
        dueDate: DateTime(2027, 1, 9),
        cardNumber: '3333',
      ),
    ]);
  });

  test(
    'two messages with one reference become one transfer by itself',
    () async {
      final all = await found([
        out('o', ref: '1234567890'),
        into('i', ref: '1234567890'),
      ]);
      final c = all.single;
      expect(
        (c.type, c.sure, c.accountId, c.toAccountId),
        ('transfer', true, 'a1111', 'a2222'),
      );
      final (sure, unsure) = SmsAutoSync.split(all);
      expect((sure.length, unsure.length), (1, 0));

      await MessageImportService.addConfirmed(all);
      final t = (await DataManager.getTransactions()).single;
      expect((t.type, t.category, t.amount), ('transfer', 'Transfer', 500));
      expect(t.description, 'Transfer to Bank 2222');
      expect(await balances(), [500, 1500]);
      // Neither message comes up again.
      expect(await found([into('i', ref: '1234567890')]), isEmpty);
      expect(await found([out('o', ref: '1234567890')]), isEmpty);
    },
  );

  test('without a reference it asks, and can be taken apart', () async {
    final all = await found([out('o'), into('i')]);
    final c = all.single;
    expect((c.isTransfer, c.sure), (true, false));
    expect(SmsAutoSync.split(all).$2, [c]);
    expect([for (final h in c.halves) h.type], ['expense', 'income']);
    await MessageImportService.addConfirmed(c.halves);
    expect(
      {for (final t in await DataManager.getTransactions()) t.type},
      {'expense', 'income'},
    );
  });

  test('does not join what only happens to have the same amount', () async {
    Future<void> apart(List<ParsedMessage> m, String why) async => expect(
      (await found(m)).where((c) => c.isTransfer),
      isEmpty,
      reason: why,
    );
    await apart([
      out('o', ref: '1234567890'),
      into('i', ref: '9876543210'),
    ], 'two references');
    await apart([out('o', who: 'AMAZON'), into('i')], 'a shop');
    await apart([
      out('o'),
      sms('i', 'income', last4: '2222', text: 'refund credited'),
    ], 'a refund');
    await apart([out('o'), into('i', hours: 30)], 'too far apart');
    await apart([
      out('o'),
      sms('i', 'income', last4: '1111'),
    ], 'the same account');
    await apart([
      sms('o', 'expense', last4: '3333', card: true),
      into('i'),
    ], 'spent with a card');
    await apart([out('o1'), out('o2'), into('i')], 'anyone could be it');
  });

  test('paying the card bill is a transfer', () async {
    final all = await found([out('o', who: 'CRED'), billPaid('i', hours: 40)]);
    expect((all.single.sure, all.single.toAccountId), (true, 'card_c'));
    expect(all.single.description, 'Visa bill payment');
    await MessageImportService.addConfirmed(all);
    expect(await balances(), [500, 1000]);
    expect((await DataManager.getCreditCards()).single.outstandingAmount, 300);
  });

  test('a card payment on its own is no income', () async {
    final all = await found([billPaid('i')]);
    expect(SmsAutoSync.split(all).$1, isEmpty);
    await MessageImportService.addConfirmed(all);
    final t = (await DataManager.getTransactions()).single;
    expect((t.type, t.accountId, t.toAccountId), ('transfer', null, 'card_c'));
    expect((await DataManager.getCreditCards()).single.outstandingAmount, 300);
    expect(await balances(), [1000, 1000]);
  });

  test('a half that was added earlier becomes the whole', () async {
    await MessageImportService.addConfirmed(
      await found([out('o', ref: '1234567890')]),
    );
    expect(await balances(), [500, 1000]);
    final all = await found([into('i', ref: '1234567890', hours: 20)]);
    expect((all.single.sure, all.single.replaces?.id), (true, 'o'));
    final result = await MessageImportService.addConfirmed(all);
    expect(result.added, 1);
    final t = (await DataManager.getTransactions()).single;
    expect((t.id, t.type, t.toAccountId), ('o', 'transfer', 'a2222'));
    expect(await balances(), [500, 1500]);
    expect(await found([into('i', ref: '1234567890')]), isEmpty);
  });

  test('a half the user sorted is only changed after asking', () async {
    final first = await found([out('o', ref: '1234567890')]);
    first.single.category = 'Food';
    await MessageImportService.addConfirmed(first);
    final all = await found([into('i', ref: '1234567890')]);
    expect((all.single.isTransfer, all.single.sure), (true, false));
    // Without the reference it is left alone.
    expect((await found([into('j')])).single.isTransfer, isFalse);
  });

  test('a transfer entered by hand is not added again', () async {
    await DataManager.saveTransaction(
      Transaction(
        id: 't',
        description: 'To savings',
        amount: 500,
        category: 'Transfer',
        type: 'transfer',
        accountId: 'a1111',
        toAccountId: 'a2222',
        date: noon.subtract(const Duration(days: 1)),
      ),
    );
    expect((await found([out('o')])).single.possibleDuplicate, isTrue);
    expect((await found([into('i')])).single.possibleDuplicate, isTrue);
    expect(
      (await found([out('o'), into('i')])).single.possibleDuplicate,
      isTrue,
    );
    expect(
      (await found([out('o', amount: 5)])).single.possibleDuplicate,
      isFalse,
    );
  });

  test('changing what a number stands for reaches the right side', () async {
    final c = (await found([out('o'), into('i')])).single;
    c.useAccount('2222', 'card_c');
    expect((c.accountId, c.toAccountId), ('a1111', 'card_c'));
    expect(c.halves.last.accountId, 'card_c');
    expect(c.accountsByLast4, {'1111': 'a1111', '2222': 'card_c'});
  });
}
