import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tz;

import '../models/models.dart';
import '../utils/money_format.dart';

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  // Notification IDs
  static const int _transactionBaseId =
      2000; // +0 = daily, +1..+7 = per weekday
  static const int _investmentsId = 1000;
  static const int _loansBaseId = 3000;
  static const int _cardsBaseId = 4000;
  static const int _smsSyncId = 5000;
  static const int _reminderOnBaseId = 6000;
  static const int _budgetId = 7000;

  static const _tzChannel = MethodChannel('com.spendwise.app/timezone');

  static Future<void> initialize() async {
    tz.initializeTimeZones();
    await _setLocalTimezone();

    const android = AndroidInitializationSettings('@mipmap/launcher_icon');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      const InitializationSettings(android: android, iOS: ios),
    );
  }

  /// Reads the device's IANA timezone ID via a native channel and sets tz.local.
  /// Without this, tz.local defaults to UTC and all scheduled times would be
  /// in UTC instead of the user's local time.
  static Future<void> _setLocalTimezone() async {
    try {
      final name = await _tzChannel.invokeMethod<String>('getTimezone');
      if (name != null) {
        tz.setLocalLocation(tz.getLocation(name));
        debugPrint('NotificationService: timezone set to $name');
      } else {
        debugPrint('NotificationService: timezone returned null — using UTC');
      }
    } catch (e) {
      debugPrint('NotificationService: timezone detection failed → $e');
    }
  }

  static Future<bool> requestPermissions() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();

    bool granted = true;
    if (android != null) {
      final r1 = await android.requestNotificationsPermission();
      granted = granted && (r1 ?? false);
    }
    if (ios != null) {
      final r2 = await ios.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      granted = granted && (r2 ?? false);
    }
    return granted;
  }

  /// Whether the phone lets the app show notifications at all.
  static Future<bool> areAllowed() async {
    if (!Platform.isAndroid) return true;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.areNotificationsEnabled() ?? true;
  }

  /// Returns true if the app can schedule exact alarms.
  /// On Android 12+, the user must grant "Alarms & Reminders" in system settings.
  static Future<bool> canScheduleExactAlarms() async {
    if (!Platform.isAndroid) return true;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await android?.canScheduleExactNotifications() ?? false;
  }

  /// Opens the system "Alarms & Reminders" settings page for the user to grant
  /// exact alarm permission (Android 12+).
  static Future<void> openExactAlarmSettings() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.requestExactAlarmsPermission();
  }

  // ── Channel helpers ───────────────────────────────────────────────────────

  static NotificationDetails _details(
    String channelId,
    String channelName,
    String channelDesc,
  ) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDesc,
        importance: Importance.max,
        priority: Priority.max,
        icon: '@mipmap/launcher_icon',
        playSound: true,
        enableVibration: true,
        enableLights: true,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  // Channel IDs use _v2 suffix to force fresh channel creation with max importance.
  // Old _v1 channels cached by Android at Importance.high won't show heads-up banners.
  static NotificationDetails get _txnDetails => _details(
    'spendwise_transactions_v2',
    'Transaction Reminders',
    'Reminders to log your daily transactions',
  );

  static NotificationDetails get _invDetails => _details(
    'spendwise_investments_v2',
    'Investment Updates',
    'Monthly reminder to update portfolio values',
  );

  static NotificationDetails get _loanDetails => _details(
    'spendwise_loans_v2',
    'Loan EMI Reminders',
    'Reminders before loan EMI due dates',
  );

  static NotificationDetails get _cardDetails => _details(
    'spendwise_cards_v2',
    'Credit Card Reminders',
    'Reminders before credit card payment due dates',
  );

  /// Tells the user what the daily SMS sync added while the app was closed.
  static Future<void> showSmsSynced(String body) => _plugin.show(
    _smsSyncId,
    'SMS synced',
    body,
    _details(
      'spendwise_sms_sync',
      'SMS sync',
      'What the daily SMS sync added',
    ),
  );

  /// Says that a budget is running out. All of [body] shows when it is opened
  /// up.
  static Future<void> showBudgetWarning(String title, String body) =>
      _plugin.show(
        _budgetId,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'spendwise_budget',
            'Budget warnings',
            channelDescription: 'When a budget is nearly or quite used up',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/launcher_icon',
            styleInformation: BigTextStyleInformation(body),
          ),
          iOS: const DarwinNotificationDetails(),
        ),
      );

  /// Tells the user at once that a reminder was switched on, which also shows
  /// that notifications get through.
  static Future<void> showReminderOn(int which, String title, String body) =>
      _plugin.show(_reminderOnBaseId + which, title, body, switch (which) {
        0 => _txnDetails,
        1 => _invDetails,
        2 => _loanDetails,
        _ => _cardDetails,
      });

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
      await _schedule(
        id: _transactionBaseId,
        title: '💳 Log Your Transactions',
        body: "Don't forget to record today's expenses.",
        when: _nextInstanceOfTime(hour, minute),
        details: _txnDetails,
        repeat: DateTimeComponents.time,
      );
    } else {
      for (final day in daysOfWeek) {
        await _schedule(
          id: _transactionBaseId + day,
          title: '💳 Log Your Transactions',
          body: 'Time to review and record your transactions.',
          when: _nextWeekday(day, hour, minute),
          details: _txnDetails,
          repeat: DateTimeComponents.dayOfWeekAndTime,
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
    await _schedule(
      id: _investmentsId,
      title: '📈 Update Your Investments',
      body: 'Review and update your portfolio values for this month.',
      when: _nextDayOfMonth(dayOfMonth, hour, minute),
      details: _invDetails,
      repeat: DateTimeComponents.dayOfMonthAndTime,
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
      final reminderDay = reminderDayFor(loan.nextDueDate, daysBefore);
      await _schedule(
        id: _loansBaseId + i,
        title: '🏦 EMI Due Soon: ${loan.name}',
        body:
            '${formatMoney(loan.emiAmount, currency, decimals: 0)} EMI due in $daysBefore day${daysBefore != 1 ? 's' : ''}.',
        when: _nextDayOfMonth(reminderDay, hour, minute),
        details: _loanDetails,
        repeat: DateTimeComponents.dayOfMonthAndTime,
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
    // Nothing to pay: nothing to be reminded of.
    final active = cards
        .where((c) => c.isActive && c.outstandingAmount >= 1)
        .toList();
    for (int i = 0; i < active.length && i < 50; i++) {
      final card = active[i];
      final reminderDay = reminderDayFor(card.dueDate, daysBefore);
      await _schedule(
        id: _cardsBaseId + i,
        title: '💳 Card Payment Due Soon: ${card.name}',
        body:
            'Payment of ${formatMoney(card.outstandingAmount, currency, decimals: 0)} due in $daysBefore day${daysBefore != 1 ? 's' : ''}.',
        when: _nextDayOfMonth(reminderDay, hour, minute),
        details: _cardDetails,
        repeat: DateTimeComponents.dayOfMonthAndTime,
      );
    }
  }

  /// The day of the month [daysBefore] a payment is due; for one due on the
  /// 2nd that is at the end of the month before.
  static int reminderDayFor(DateTime due, int daysBefore) =>
      DateTime(due.year, due.month, due.day - daysBefore).day;

  // ── Private schedule helper ───────────────────────────────────────────────

  /// Schedules a repeating zoned notification. Uses exact alarms if permitted,
  /// otherwise falls back to inexact (fires within a window — acceptable for
  /// reminders). Catches and logs any scheduling errors instead of crashing.
  static Future<void> _schedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime when,
    required NotificationDetails details,
    required DateTimeComponents repeat,
  }) async {
    try {
      final canExact = await canScheduleExactAlarms();
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        when,
        details,
        androidScheduleMode: canExact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: repeat,
      );
    } catch (e) {
      debugPrint('NotificationService: schedule failed id=$id → $e');
    }
  }

  // ── TZDateTime helpers ────────────────────────────────────────────────────

  static tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var t = tz.TZDateTime(tz.local, now.year, now.month, now.day, hour, minute);
    if (t.isBefore(now)) t = t.add(const Duration(days: 1));
    // debugPrint(
    //   'NotificationService: scheduling daily at $t (tz=${tz.local.name}, now=$now)',
    // );
    return t;
  }

  static tz.TZDateTime _nextDayOfMonth(int day, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    // Skips months without that day: the 31st of June would be 1 July.
    for (var month = now.month; ; month++) {
      final t = tz.TZDateTime(tz.local, now.year, month, day, hour, minute);
      if (t.day == day && !t.isBefore(now)) return t;
    }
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
