import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/settings/notification_settings_screen.dart';
import 'package:spendwise/services/notification_service.dart';
import 'package:spendwise/services/reminders.dart';

import 'loan_report_test.dart' show loan;

void main() {
  final calls = <MethodCall>[];
  var allowed = true;

  /// The ids planned since [calls] was last cleared.
  Set<int> planned() => {
    for (final c in calls)
      if (c.method == 'zonedSchedule') (c.arguments as Map)['id'] as int,
  };
  List<String> shown() => [
    for (final c in calls)
      if (c.method == 'show') (c.arguments as Map)['title'] as String,
  ];

  setUp(() async {
    allowed = true;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async {
            calls.add(call);
            return switch (call.method) {
              'initialize' => true,
              'requestNotificationsPermission' => allowed,
              _ => null,
            };
          },
        );
    await NotificationService.initialize();
    calls.clear();
  });

  Future<void> open(WidgetTester tester, Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 2000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationSettingsScreen(
          loans: [loan()],
          creditCards: [
            CreditCard(
              id: 'c',
              name: 'Visa',
              creditLimit: 9,
              outstandingAmount: 5,
              dueDate: DateTime(2027, 1, 20),
            ),
          ],
          currency: '₹',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('each reminder works as soon as it is switched on', (
    tester,
  ) async {
    await open(tester, {});
    expect(find.text('Save'), findsNothing);
    for (final (i, (key, id, title)) in [
      ('txn', 2000, 'Transaction reminders are on'),
      ('inv', 1000, 'Investment reminders are on'),
      ('loan', 3000, 'Loan reminders are on'),
      ('card', 4000, 'Credit card reminders are on'),
    ].indexed) {
      calls.clear();
      final toggle = find.byWidgetPredicate((w) => w is Switch).at(
        // Transactions has a second switch once it is on.
        i == 0 ? 0 : i + 1,
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('notif_${key}_enabled'), isTrue, reason: key);
      expect(planned(), {id}, reason: key);
      expect(shown(), [title]);

      calls.clear();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(p.getBool('notif_${key}_enabled'), isFalse, reason: key);
      expect(planned(), isEmpty);
      expect(calls.any((c) => c.method == 'cancel'), isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a blocked phone leaves the reminder off and says so', (
    tester,
  ) async {
    allowed = false;
    await open(tester, {});
    await tester.tap(find.byWidgetPredicate((w) => w is Switch).first);
    await tester.pumpAndSettle();
    expect(
      find.text('Notifications are blocked for SpendWise'),
      findsOneWidget,
    );
    expect(planned(), isEmpty);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('notif_txn_enabled'), isNull);
  });

  testWidgets('settings saved before still apply, and changes stick', (
    tester,
  ) async {
    await open(tester, {
      'notif_loan_enabled': true,
      'notif_loan_before': 5,
      'notif_loan_hour': 8,
    });
    expect(find.text('5 days before'), findsOneWidget);
    expect(find.text('8:00 AM'), findsOneWidget);
    // Two quick taps count both.
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pumpAndSettle();
    expect((await ReminderSettings.load()).before[Reminder.loans], 7);
    expect(planned(), {3000});
    expect(shown(), isEmpty);
  });

  test('a card with nothing to pay has no reminder', () async {
    SharedPreferences.setMockInitialValues({'notif_card_enabled': true});
    CreditCard card(String id, double owed) => CreditCard(
      id: id,
      name: id,
      creditLimit: 9,
      outstandingAmount: owed,
      dueDate: DateTime(2027, 1, 20),
    );
    await refreshReminders(
      loans: [],
      cards: [card('paid', 0), card('owed', 5)],
      currency: '₹',
    );
    final titles = [
      for (final c in calls)
        if (c.method == 'zonedSchedule') (c.arguments as Map)['title'],
    ];
    expect(titles, ['💳 Card Payment Due Soon: owed']);
  });

  test('all that are on are planned again when the app starts', () async {
    SharedPreferences.setMockInitialValues({
      'notif_txn_enabled': true,
      'notif_txn_daily': false,
      'notif_txn_days': '1,3',
      'notif_inv_enabled': true,
      'notif_card_enabled': false,
    });
    await refreshReminders(loans: [loan()], cards: [], currency: '₹');
    expect(planned(), {2001, 2003, 1000});
  });
}
