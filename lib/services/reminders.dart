import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'notification_service.dart';

enum Reminder { transactions, investments, loans, cards }

/// The reminders the user chose. They are kept in this phone's preferences
/// only, and the app itself plans them: nothing goes through a server.
class ReminderSettings {
  final Set<Reminder> on = {};
  final Map<Reminder, TimeOfDay> times = {
    Reminder.transactions: const TimeOfDay(hour: 21, minute: 0),
    Reminder.investments: const TimeOfDay(hour: 10, minute: 0),
    Reminder.loans: const TimeOfDay(hour: 9, minute: 0),
    Reminder.cards: const TimeOfDay(hour: 9, minute: 0),
  };

  /// Transactions: every day, or on [days] (1 is Monday, 7 is Sunday).
  bool daily = true;
  List<int> days = [];

  /// Investments: the day of the month.
  int dayOfMonth = 1;

  /// Days before a payment is due.
  final Map<Reminder, int> before = {Reminder.loans: 3, Reminder.cards: 3};

  static String _key(Reminder r, String what) {
    final name = switch (r) {
      Reminder.transactions => 'txn',
      Reminder.investments => 'inv',
      Reminder.loans => 'loan',
      Reminder.cards => 'card',
    };
    return 'notif_${name}_$what';
  }

  static Future<ReminderSettings> load() async {
    final p = await SharedPreferences.getInstance();
    final s = ReminderSettings();
    for (final r in Reminder.values) {
      if (p.getBool(_key(r, 'enabled')) ?? false) s.on.add(r);
      final usual = s.times[r]!;
      s.times[r] = TimeOfDay(
        hour: p.getInt(_key(r, 'hour')) ?? usual.hour,
        minute: p.getInt(_key(r, 'min')) ?? usual.minute,
      );
    }
    s.daily = p.getBool(_key(Reminder.transactions, 'daily')) ?? s.daily;
    final days = p.getString(_key(Reminder.transactions, 'days')) ?? '';
    s.days = days.split(',').map(int.tryParse).nonNulls.toList();
    s.dayOfMonth =
        p.getInt(_key(Reminder.investments, 'day')) ?? s.dayOfMonth;
    for (final r in s.before.keys.toList()) {
      s.before[r] = p.getInt(_key(r, 'before')) ?? s.before[r]!;
    }
    return s;
  }

  Future<void> save(Reminder r) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_key(r, 'enabled'), on.contains(r));
    await p.setInt(_key(r, 'hour'), times[r]!.hour);
    await p.setInt(_key(r, 'min'), times[r]!.minute);
    switch (r) {
      case Reminder.transactions:
        await p.setBool(_key(r, 'daily'), daily);
        await p.setString(_key(r, 'days'), days.join(','));
      case Reminder.investments:
        await p.setInt(_key(r, 'day'), dayOfMonth);
      case Reminder.loans || Reminder.cards:
        await p.setInt(_key(r, 'before'), before[r]!);
    }
  }

  /// Plans the notifications of [r] as it is set, in place of earlier ones.
  Future<void> plan(
    Reminder r, {
    required List<Loan> loans,
    required List<CreditCard> cards,
    required String currency,
  }) {
    final TimeOfDay(:hour, :minute) = times[r]!;
    final isOn = on.contains(r);
    return switch (r) {
      Reminder.transactions =>
        isOn
            ? NotificationService.scheduleTransactionReminder(
                daily: daily,
                daysOfWeek: days,
                hour: hour,
                minute: minute,
              )
            : NotificationService.cancelTransactions(),
      Reminder.investments =>
        isOn
            ? NotificationService.scheduleInvestmentReminder(
                dayOfMonth: dayOfMonth,
                hour: hour,
                minute: minute,
              )
            : NotificationService.cancelInvestments(),
      Reminder.loans =>
        isOn
            ? NotificationService.scheduleLoanReminders(
                loans: loans,
                daysBefore: before[r]!,
                hour: hour,
                minute: minute,
                currency: currency,
              )
            : NotificationService.cancelLoans(),
      Reminder.cards =>
        isOn
            ? NotificationService.scheduleCreditCardReminders(
                cards: cards,
                daysBefore: before[r]!,
                hour: hour,
                minute: minute,
                currency: currency,
              )
            : NotificationService.cancelCards(),
    };
  }
}

/// Plans every reminder that is on again. Those for loans and cards carry the
/// names, amounts and due days from when they were planned.
Future<void> refreshReminders({
  required List<Loan> loans,
  required List<CreditCard> cards,
  required String currency,
}) async {
  final settings = await ReminderSettings.load();
  for (final r in settings.on) {
    await settings.plan(r, loans: loans, cards: cards, currency: currency);
  }
}
