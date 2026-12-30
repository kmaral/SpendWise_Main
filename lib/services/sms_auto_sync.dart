import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart' show DateUtils, TimeOfDay;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../data/data_manager.dart';
import '../firebase_options.dart';
import '../utils/budget.dart';
import 'auth_service.dart';
import 'budget_warnings.dart';
import 'group_service.dart';
import 'message_import_service.dart';
import 'notification_service.dart';
import 'reminders.dart';
import 'sms_reader_service.dart';

class SmsSyncState {
  final bool enabled;
  final TimeOfDay time;

  /// Null before the first sync.
  final DateTime? last;

  const SmsSyncState({
    this.enabled = true,
    this.time = SmsAutoSync.defaultTime,
    this.last,
  });
}

class SmsSyncResult {
  final int added;

  /// Left on the import page for the user to decide.
  final int toCheck;
  final bool balancesUpdated;

  const SmsSyncResult(this.added, this.toCheck, {this.balancesUpdated = true});

  bool get isEmpty => added == 0 && toCheck == 0;

  String get text {
    String count(int n) => '$n transaction${n == 1 ? '' : 's'}';
    return [
      if (added > 0) '${count(added)} added from SMS.',
      if (toCheck > 0) '${count(toCheck)} to check in Import from SMS.',
      if (!balancesUpdated)
        "Account balances couldn't be updated. Please check them.",
    ].join(' ');
  }
}

/// Adds new bank SMS once a day, at 9 PM unless the user chose another time.
///
/// Android runs it in the background, if it can. If the phone was off or
/// offline, the app catches up the next time it is open.
class SmsAutoSync {
  SmsAutoSync._();

  static const defaultTime = TimeOfDay(hour: 21, minute: 0);

  /// A sync this shortly before the daily time counts as that day's.
  static const recent = Duration(minutes: 30);

  static const _enabledKey = 'smsAutoSync';
  static const _minutesKey = 'smsAutoSyncMinutes';
  static const _lastKey = 'smsLastSync';

  /// Everything received before this has been dealt with.
  static const _upToKey = 'smsSyncedUpTo';
  static const _firstSeenKey = 'smsAutoSyncSince';
  static const _runningKey = 'smsSyncRunning';

  static const _task = 'smsDailySync';
  static const _portName = 'spendwise.smsSync';

  static final _state = ValueNotifier(const SmsSyncState());
  static ValueNotifier<SmsSyncState> get state => _state;

  static Future<SmsSyncState> load() async {
    final prefs = await SharedPreferences.getInstance();
    final minutes = prefs.getInt(_minutesKey);
    return _state.value = SmsSyncState(
      enabled: prefs.getBool(_enabledKey) ?? true,
      time: minutes == null
          ? defaultTime
          : TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      last: _date(prefs, _lastKey),
    );
  }

  static DateTime? _date(SharedPreferences prefs, String key) {
    final ms = prefs.getInt(key);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, value);
    if (value) {
      // Don't add what arrived while it was off; the import page has it.
      await prefs.remove(_upToKey);
      await prefs.remove(_firstSeenKey);
    }
    await load();
    await schedule();
  }

  static Future<void> setTime(TimeOfDay time) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_minutesKey, time.hour * 60 + time.minute);
    await load();
    await _workmanager((w) => w.cancelByTag(_task));
    await schedule();
  }

  // ── When ──────────────────────────────────────────────────────────────────

  static DateTime _slot(DateTime day, TimeOfDay time, [int addDays = 0]) =>
      DateTime(day.year, day.month, day.day + addDays, time.hour, time.minute);

  static DateTime nextSlot(DateTime now, TimeOfDay time) {
    final today = _slot(now, time);
    return today.isAfter(now) ? today : _slot(now, time, 1);
  }

  /// Whether the latest daily time has passed without a sync at it, after it
  /// or within [recent] before it.
  static bool isDue(DateTime now, DateTime last, TimeOfDay time) {
    final today = _slot(now, time);
    final latest = now.isBefore(today) ? _slot(now, time, -1) : today;
    return last.isBefore(latest.subtract(recent));
  }

  static Future<void> _workmanager(
    Future<void> Function(Workmanager) action,
  ) async {
    if (!SmsReaderService.isSupported) return;
    try {
      await action(Workmanager());
    } catch (e) {
      // The app still catches up when it is opened.
      debugPrint('SmsAutoSync: scheduling failed: $e');
    }
  }

  /// Plans the next daily run, or cancels it when it's switched off.
  static Future<void> schedule() async {
    final sync = await load();
    if (!sync.enabled || !MessageImportSettings.smsOn.value) {
      return _workmanager((w) => w.cancelByTag(_task));
    }
    final now = DateTime.now();
    final next = nextSlot(now, sync.time);
    await _workmanager(
      (w) => w.registerOneOffTask(
        // A name for each run: the one under way must not be replaced.
        '$_task-${next.toIso8601String()}',
        _task,
        tag: _task,
        initialDelay: next.difference(now) + const Duration(seconds: 1),
        existingWorkPolicy: ExistingWorkPolicy.keep,
        constraints: DataManager.usesFirebase
            ? Constraints(networkType: NetworkType.connected)
            : null,
      ),
    );
  }

  // ── The open app ──────────────────────────────────────────────────────────

  /// Lets the background run hand over to the open app, so the two never
  /// write at the same time. Returns a function that stops it.
  static VoidCallback attach(void Function(SmsSyncResult) onSynced) {
    if (!SmsReaderService.isSupported) return () {};
    final port = ReceivePort();
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(port.sendPort, _portName);

    Future<void> check() async {
      final result = await syncIfDue();
      if (result != null) onSynced(result);
    }

    port.listen((message) {
      if (message is SendPort) {
        message.send(true);
        check();
      } else if (message is List) {
        // The background run finished while the app was starting.
        load();
        onSynced(
          SmsSyncResult(
            message[0] as int,
            message[1] as int,
            balancesUpdated: message[2] as bool,
          ),
        );
      }
    });

    final lifecycle = AppLifecycleListener(onResume: check);
    void onSmsChanged() => schedule();
    MessageImportSettings.smsOn.addListener(onSmsChanged);
    () async {
      await _workmanager((w) => w.initialize(smsSyncDispatcher));
      await check();
      await schedule();
    }();

    return () {
      lifecycle.dispose();
      MessageImportSettings.smsOn.removeListener(onSmsChanged);
      IsolateNameServer.removePortNameMapping(_portName);
      port.close();
    };
  }

  // ── Syncing ───────────────────────────────────────────────────────────────

  /// Syncs if the daily time has come. Null if it didn't sync.
  static Future<SmsSyncResult?> syncIfDue({DateTime? now}) async {
    now ??= DateTime.now();
    SharedPreferences? locked;
    try {
      if (!await MessageImportSettings.refreshSms()) return null;
      final prefs = await SharedPreferences.getInstance();
      // The background run has its own copy of the preferences.
      await prefs.reload();
      final sync = await load();
      if (!sync.enabled) return null;

      // Starts with today's messages. Older ones may be in the account
      // balances already, so they're the user's to add on the import page.
      final firstSeen = _date(prefs, _firstSeenKey);
      if (firstSeen == null) {
        await prefs.setInt(_firstSeenKey, now.millisecondsSinceEpoch);
        await prefs.setInt(
          _upToKey,
          DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
        );
        return null;
      }
      final last = sync.last;
      final since = last == null || last.isBefore(firstSeen) ? firstSeen : last;
      if (!isDue(now, since, sync.time)) return null;

      final running = _date(prefs, _runningKey);
      if (running != null &&
          now.difference(running).abs() < const Duration(minutes: 5)) {
        return null;
      }
      if (!await _isAllowed(prefs) || !await DataManager.canTrustReads()) {
        return null;
      }

      await prefs.setInt(_runningKey, now.millisecondsSinceEpoch);
      locked = prefs;
      return await _sync(prefs, _date(prefs, _upToKey) ?? firstSeen, now);
    } catch (e) {
      debugPrint('SmsAutoSync: failed: $e');
      return null;
    } finally {
      await locked?.remove(_runningKey);
    }
  }

  /// Group admins can switch SMS import off for members.
  static Future<bool> _isAllowed(SharedPreferences prefs) async {
    if (AuthService.currentGroupId != null) {
      return GroupService.canPerformAction('importSMS');
    }
    // In the background nobody is signed in yet, so it can't be checked.
    return prefs.getString('currentGroupId') == null;
  }

  static Future<SmsSyncResult?> _sync(
    SharedPreferences prefs,
    DateTime from,
    DateTime now,
  ) async {
    final usedFirebase = DataManager.usesFirebase;
    final messages = await SmsReaderService.read(from: from, to: now);
    final found = await MessageImportService.buildCandidates(messages);
    // It changed because a read failed; the lists can't be trusted.
    if (DataManager.usesFirebase != usedFirebase) return null;

    final (sure, unsure) = split(found);
    final result = await MessageImportService.addConfirmed(sure);
    await _save(prefs, now);
    return SmsSyncResult(
      result.added,
      unsure.length,
      balancesUpdated: result.balancesUpdated,
    );
  }

  /// Those that can be added without asking, and those that can't: they may
  /// be in the app already, or two alerts may be about one payment.
  static (List<ImportCandidate>, List<ImportCandidate>) split(
    List<ImportCandidate> found,
  ) {
    final sure = <ImportCandidate>[], unsure = <ImportCandidate>[];
    bool maySame(ImportCandidate a, ImportCandidate b) =>
        a.type == b.type &&
        (a.amount - b.amount).abs() < 0.005 &&
        DateUtils.isSameDay(a.message.date, b.message.date) &&
        (a.message.reference == null || b.message.reference == null);
    for (final c in found) {
      final ask =
          c.possibleDuplicate ||
          (c.isTransfer ? !c.sure : c.message.looksLikeCardPayment) ||
          sure.any((s) => maySame(s, c));
      (ask ? unsure : sure).add(c);
    }
    return (sure, unsure);
  }

  static Future<void> _save(SharedPreferences prefs, DateTime now) async {
    await prefs.setInt(_lastKey, now.millisecondsSinceEpoch);
    await prefs.setInt(_upToKey, now.millisecondsSinceEpoch);
    await load();
  }

  /// The import page showed everything between [from] and [now] and nothing
  /// is left to add, so the next daily sync can start from here.
  static Future<void> markSynced({
    required DateTime from,
    required DateTime now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final upTo = _date(prefs, _upToKey);
    if (upTo != null && upTo.isBefore(from)) return;
    await prefs.setInt(
      _firstSeenKey,
      prefs.getInt(_firstSeenKey) ?? now.millisecondsSinceEpoch,
    );
    await _save(prefs, now);
  }

  // ── In the background ─────────────────────────────────────────────────────

  static Future<void> _runInBackground() async {
    final app = IsolateNameServer.lookupPortByName(_portName);
    if (app != null) {
      final reply = ReceivePort();
      app.send(reply.sendPort);
      final answered = await reply.first.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
      reply.close();
      if (answered == true) return;
    }

    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    } catch (e) {
      debugPrint('SmsAutoSync: Firebase unavailable: $e');
      return;
    }
    final result = await syncIfDue();
    if (result == null) return;
    final opened = IsolateNameServer.lookupPortByName(_portName);
    opened?.send([result.added, result.toCheck, result.balancesUpdated]);
    if (opened == null && !result.isEmpty) {
      await NotificationService.initialize();
      await NotificationService.showSmsSynced(result.text);
      if (result.added > 0) await _afterAdding();
    }
  }

  /// What the open app does when transactions change.
  static Future<void> _afterAdding() async {
    final prefs = await SharedPreferences.getInstance();
    final currency = prefs.getString('currency') ?? '₹';
    await BudgetPlans.load();
    final (categories, transactions, loans, cards) = await (
      DataManager.getCategories(),
      DataManager.getTransactions(),
      DataManager.getLoans(),
      DataManager.getCreditCards(),
    ).wait;
    await BudgetWarnings.check(categories, transactions, currency: currency);
    // An empty answer may be a failed one; the reminders planned are better.
    if (loans.isEmpty && cards.isEmpty) return;
    await refreshReminders(loans: loans, cards: cards, currency: currency);
  }
}

/// Where Android starts the background run.
@pragma('vm:entry-point')
void smsSyncDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await SmsAutoSync._runInBackground();
    } catch (e) {
      debugPrint('SmsAutoSync: background run failed: $e');
    }
    // Plan tomorrow's whatever happened today.
    await MessageImportSettings.refreshSms();
    await SmsAutoSync.schedule();
    return true;
  });
}
