import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/settings/message_import_settings_card.dart';
import 'package:spendwise/screens/sms/message_import_screen.dart';
import 'package:spendwise/services/message_import_service.dart';
import 'package:spendwise/services/sms_auto_sync.dart';

const nine = TimeOfDay(hour: 21, minute: 0);

/// The phone's inbox, newest first as Android returns it.
List<Map<String, Object?>> inbox = [];
bool permitted = true;

void receive(DateTime date, String body) => inbox.insert(0, {
  '_id': inbox.length,
  'thread_id': 1,
  'address': 'VM-HDFCBK-S',
  'body': body,
  'date': date.millisecondsSinceEpoch,
  'date_sent': date.millisecondsSinceEpoch,
  'read': 1,
});

String debit(int amount, String shop, [String ref = '']) =>
    'Rs.$amount debited from A/c XX1234 to $shop on 01-01-26 $ref';

Future<double> balance() async =>
    (await DataManager.getAccounts()).single.balance;

Future<Set<double>> amounts() async => {
  for (final t in await DataManager.getTransactions()) t.amount,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    inbox = [];
    permitted = true;
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await SmsAutoSync.load();
    await DataManager.saveAccounts([
      Account(
        id: 'a',
        name: 'Bank',
        type: 'bank',
        balance: 1000,
        accountNumber: '99991234',
      ),
    ]);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/permissions/methods'),
      (call) async =>
          call.method == 'checkPermissionStatus' ? (permitted ? 1 : 0) : null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel(
        'plugins.juliusgithaiga.com/querySMS',
        JSONMethodCodec(),
      ),
      (call) async {
        final start = (call.arguments as Map)['start'] as int;
        return start == 0 ? inbox : [];
      },
    );
  });

  test('is due once the time passes, unless it synced shortly before', () {
    DateTime at(int day, int hour, [int minute = 0]) =>
        DateTime(2026, 12, day, hour, minute);
    bool due(DateTime now, DateTime last) => SmsAutoSync.isDue(now, last, nine);

    expect(due(at(27, 20, 59), at(26, 21)), isFalse);
    expect(due(at(27, 21), at(26, 21)), isTrue);
    expect(due(at(27, 21), at(27, 20, 29)), isTrue);
    expect(due(at(27, 21), at(27, 20, 30)), isFalse);
    expect(due(at(27, 23), at(27, 21)), isFalse);
    // The phone was off at 9: caught up the next morning, once.
    expect(due(at(28, 8), at(26, 21)), isTrue);
    expect(due(at(28, 8), at(28, 7)), isFalse);

    expect(SmsAutoSync.nextSlot(at(27, 20), nine), at(27, 21));
    expect(SmsAutoSync.nextSlot(at(27, 21), nine), at(28, 21));
    expect(SmsAutoSync.nextSlot(at(31, 22), nine), DateTime(2027, 1, 1, 21));
  });

  test('adds what is new every day, once, and leaves doubts alone', () async {
    receive(DateTime(2026, 12, 26, 12), debit(11, 'OLD SHOP'));
    receive(DateTime(2026, 12, 27, 9), debit(100, 'ZOMATO'));
    Future<SmsSyncResult?> sync(int day, int hour, [int minute = 0]) =>
        SmsAutoSync.syncIfDue(now: DateTime(2026, 12, day, hour, minute));

    // The first look only notes where to start.
    expect(await sync(27, 10), isNull);
    expect(await sync(27, 20), isNull);
    expect(await amounts(), isEmpty);

    receive(DateTime(2026, 12, 27, 20, 30), debit(40, 'UBER'));
    // Two alerts that may be about one payment.
    receive(DateTime(2026, 12, 27, 20, 40), debit(40, 'UBER TRIP'));
    final first = (await sync(27, 21))!;
    expect((first.added, first.toCheck), (2, 1));
    expect(await amounts(), {100.0, 40.0});
    expect(await balance(), 860);
    expect(SmsAutoSync.state.value.last, DateTime(2026, 12, 27, 21));

    expect(await sync(27, 21, 5), isNull);
    expect(await sync(28, 20), isNull);
    receive(DateTime(2026, 12, 28, 13), debit(60, 'SWIGGY'));
    // The phone was off at 9 PM.
    expect((await sync(29, 7))!.added, 1);
    expect(await balance(), 800);
    expect(await DataManager.getTransactions(), hasLength(3));
  });

  test('does nothing when off, not permitted or already running', () async {
    receive(DateTime(2026, 12, 27, 9), debit(100, 'ZOMATO'));
    final now = DateTime(2026, 12, 27, 21);
    await SmsAutoSync.syncIfDue(now: DateTime(2026, 12, 27, 8));

    await SmsAutoSync.setEnabled(false);
    expect(await SmsAutoSync.syncIfDue(now: now), isNull);
    await SmsAutoSync.setEnabled(true);
    await SmsAutoSync.syncIfDue(now: DateTime(2026, 12, 27, 8));

    permitted = false;
    expect(await SmsAutoSync.syncIfDue(now: now), isNull);
    permitted = true;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('smsSyncRunning', now.millisecondsSinceEpoch);
    expect(await SmsAutoSync.syncIfDue(now: now), isNull);
    await prefs.remove('smsSyncRunning');

    expect((await SmsAutoSync.syncIfDue(now: now))!.added, 1);
  });

  testWidgets(
    'settings change the time and switch it off',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [MessageImportSwitch(), SmsAutoSyncSettings()],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('9:00 PM'), findsOneWidget);
      expect(find.text('Not synced yet'), findsOneWidget);

      await tester.tap(find.text('Sync time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AM'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('9:00 AM'), findsOneWidget);
      expect(
        (await SmsAutoSync.load()).time,
        const TimeOfDay(hour: 9, minute: 0),
      );

      await tester.tap(find.text('Sync every day'));
      await tester.pumpAndSettle();
      expect(find.text('Sync time'), findsNothing);
      expect((await SmsAutoSync.load()).enabled, isFalse);

      // Without SMS there is nothing to sync.
      await tester.tap(find.text('Read SMS'));
      await tester.pumpAndSettle();
      expect(find.text('Sync every day'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'the import page hides what is already synced',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = DateTime.now();
      receive(now, debit(100, 'ZOMATO'));
      receive(now, debit(70, 'CAFE'));
      // One is imported; the other was typed in by hand.
      await DataManager.saveTransactions([
        Transaction(
          id: 'manual',
          description: 'Coffee',
          amount: 70,
          category: 'Food',
          type: 'expense',
          date: now,
        ),
      ]);
      await tester.pumpWidget(
        const MaterialApp(home: MessageImportScreen(currency: '₹')),
      );
      await tester.pumpAndSettle();
      expect(find.text('New transactions (1)'), findsOneWidget);
      expect(find.text('CAFE'), findsNothing);
      await tester.tap(find.text('Select all'));
      await tester.pump();
      await tester.tap(find.text('Add 1 transaction'));
      await tester.pumpAndSettle();

      expect(find.text('All synced'), findsOneWidget);
      expect(find.textContaining('Up to date this month'), findsOneWidget);
      expect(find.text('ZOMATO'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      // Counts as a sync, so tonight's is skipped if it's within 30 minutes.
      expect(SmsAutoSync.state.value.last, isNotNull);

      await tester.ensureVisible(find.text('Probably already added (1)'));
      await tester.tap(find.text('Probably already added (1)'));
      await tester.pumpAndSettle();
      expect(find.text('CAFE', skipOffstage: false), findsOneWidget);
      expect(MessageImportSettings.smsOn.value, isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
