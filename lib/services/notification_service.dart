import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tz;

import '../models/models.dart';

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  // Notification IDs
  static const int _transactionBaseId = 2000; // +0 = daily, +1..+7 = per weekday
  static const int _investmentsId = 1000;
  static const int _loansBaseId = 3000;
  static const int _cardsBaseId = 4000;

  static Future<void> initialize() async {
    tz.initializeTimeZones();
    try {
      final timeZoneName = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(timeZoneName));
    } catch (_) {
      // Fall back to UTC if timezone detection fails
    }

    const android =
        AndroidInitializationSettings('@mipmap/launcher_icon');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );
  }

  static Future<bool> requestPermissions() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();

    bool granted = true;
    if (android != null) {
      final r1 = await android.requestNotificationsPermission();
      await android.requestExactAlarmsPermission();
      granted = granted && (r1 ?? false);
    }
    if (ios != null) {
      final r2 = await ios.requestPermissions(
          alert: true, badge: true, sound: true);
      granted = granted && (r2 ?? false);
    }
    return granted;
  }

  // ── Channel helpers ───────────────────────────────────────────────────────

  static NotificationDetails _details(
      String channelId, String channelName, String channelDesc) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/launcher_icon',
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  static NotificationDetails get _txnDetails => _details(
        'spendwise_transactions',
        'Transaction Reminders',
        'Reminders to log your daily transactions',
      );

  static NotificationDetails get _invDetails => _details(
        'spendwise_investments',
        'Investment Updates',
        'Monthly reminder to update portfolio values',
      );

  static NotificationDetails get _loanDetails => _details(
        'spendwise_loans',
        'Loan EMI Reminders',
        'Reminders before loan EMI due dates',
      );

  static NotificationDetails get _cardDetails => _details(
        'spendwise_cards',
        'Credit Card Reminders',
        'Reminders before credit card payment due dates',
      );

  // ── Cancel helpers ────────────────────────────────────────────────────────

  static Future<void> cancelTransactions() async {
    await _plugin.cancel(_transactionBaseId);
    for (int i = 1; i <= 7; i++) {
      await _plugin.cancel(_transactionBaseId + i);
    }
  }

  static Future<void> cancelInvestments() async {
    await _plugin.cancel(_investmentsId);
  }

  static Future<void> cancelLoans() async {
    for (int i = 0; i < 50; i++) {
      await _plugin.cancel(_loansBaseId + i);
    }
  }

  static Future<void> cancelCards() async {
    for (int i = 0; i < 50; i++) {
      await _plugin.cancel(_cardsBaseId + i);
    }
  }

  static Future<void> cancelAll() => _plugin.cancelAll();

  // ── Schedule: Transactions ────────────────────────────────────────────────

  /// [daily] = true fires every day; false fires only on [daysOfWeek] (1=Mon…7=Sun)
  static Future<void> scheduleTransactionReminder({
    required bool daily,
    required List<int> daysOfWeek,
    required int hour,
    required int minute,
  }) async {
    await cancelTransactions();
    if (daily) {
      await _plugin.zonedSchedule(
        _transactionBaseId,
        '💳 Log Your Transactions',
        'Don\'t forget to record today\'s expenses.',
        _nextInstanceOfTime(hour, minute),
        _txnDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } else {
      for (final day in daysOfWeek) {
        await _plugin.zonedSchedule(
          _transactionBaseId + day,
          '💳 Log Your Transactions',
          'Time to review and record your transactions.',
          _nextWeekday(day, hour, minute),
          _txnDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      }
    }
  }

  // ── Schedule: Investments ─────────────────────────────────────────────────

  static Future<void> scheduleInvestmentReminder({
    required int dayOfMonth,
    required int hour,
    required int minute,
  }) async {
    await cancelInvestments();
    await _plugin.zonedSchedule(
      _investmentsId,
      '📈 Update Your Investments',
      'Review and update your portfolio values for this month.',
      _nextDayOfMonth(dayOfMonth, hour, minute),
      _invDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
    );
  }

  // ── Schedule: Loans ───────────────────────────────────────────────────────

  static Future<void> scheduleLoanReminders({
    required List<Loan> loans,
    required int daysBefore,
    required int hour,
    required int minute,
    required String currency,
  }) async {
    await cancelLoans();
    final active = loans.where((l) => l.status == 'active').toList();
    for (int i = 0; i < active.length && i < 50; i++) {
      final loan = active[i];
      final dueDay = loan.nextDueDate.day;
      int reminderDay = dueDay - daysBefore;
      if (reminderDay < 1) reminderDay = 1;
      await _plugin.zonedSchedule(
        _loansBaseId + i,
        '🏦 EMI Due Soon: ${loan.name}',
        '$currency${loan.emiAmount.toStringAsFixed(0)} EMI due in $daysBefore day${daysBefore != 1 ? 's' : ''}.',
        _nextDayOfMonth(reminderDay, hour, minute),
        _loanDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
      );
    }
  }

  // ── Schedule: Credit Cards ────────────────────────────────────────────────

  static Future<void> scheduleCreditCardReminders({
    required List<CreditCard> cards,
    required int daysBefore,
    required int hour,
    required int minute,
    required String currency,
  }) async {
    await cancelCards();
    final active = cards.where((c) => c.isActive).toList();
    for (int i = 0; i < active.length && i < 50; i++) {
      final card = active[i];
      final dueDay = card.dueDate.day;
      int reminderDay = dueDay - daysBefore;
      if (reminderDay < 1) reminderDay = 1;
      await _plugin.zonedSchedule(
        _cardsBaseId + i,
        '💳 Card Payment Due Soon: ${card.name}',
        'Payment of $currency${card.outstandingAmount.toStringAsFixed(0)} due in $daysBefore day${daysBefore != 1 ? 's' : ''}.',
        _nextDayOfMonth(reminderDay, hour, minute),
        _cardDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
      );
    }
  }

  // ── TZDateTime helpers ────────────────────────────────────────────────────

  static tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var t = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (t.isBefore(now)) t = t.add(const Duration(days: 1));
    return t;
  }

  static tz.TZDateTime _nextDayOfMonth(int day, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var t = tz.TZDateTime(tz.local, now.year, now.month, day, hour, minute);
    if (t.isBefore(now)) {
      t = tz.TZDateTime(tz.local, now.year, now.month + 1, day, hour, minute);
    }
    return t;
  }

  static tz.TZDateTime _nextWeekday(int weekday, int hour, int minute) {
    // weekday: 1=Mon … 7=Sun (same as DateTime.weekday)
    final now = tz.TZDateTime.now(tz.local);
    var t = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    while (t.weekday != weekday || t.isBefore(now)) {
      t = t.add(const Duration(days: 1));
    }
    return t;
  }
}
