import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/data_manager.dart';
import '../theme/app_customization.dart';
import '../utils/budget.dart';
import '../utils/online_orders.dart';
import '../utils/recently_deleted.dart';
import '../utils/repeats.dart';
import 'budget_warnings.dart';
import 'sms_auto_sync.dart';

/// Why a backup can't be made or read, to show as it is.
class BackupProblem implements Exception {
  final String message;
  const BackupProblem(this.message);

  @override
  String toString() => message;
}

/// Everything in the app at one moment, except the app lock's PIN.
class Backup {
  final DateTime at;

  /// The records of each of [DataManager.collections], as they are stored.
  final Map<String, List<Map<String, dynamic>>> data;

  /// What is kept on the phone only: budgets, stores, choices.
  final Map<String, Object> settings;

  const Backup(this.at, this.data, this.settings);

  int countOf(String collection) => data[collection]?.length ?? 0;

  /// Those that belong to this phone or this moment rather than to the data.
  static bool _leaveOut(String key) =>
      DataManager.collections.contains(key) ||
      const {
        RecentlyDeleted.key,
        'smsSyncRunning',
        'userId',
        'localUserId',
        'currentGroupId',
        'groups_list',
        AutoBackups.lastKey,
        BudgetWarnings.warnedKey,
      }.contains(key) ||
      key.startsWith('security_') ||
      key.startsWith('user_profile_') ||
      key.startsWith('group_');

  static Future<Backup> take({DateTime? now}) async {
    if (!await DataManager.canTrustReads()) {
      throw const BackupProblem(
        "Your data can't be reached. Connect to the internet and try again.",
      );
    }
    final prefs = await SharedPreferences.getInstance();
    return Backup(
      now ?? DateTime.now(),
      {
        for (final c in DataManager.collections)
          c: await DataManager.readStored(c),
      },
      {
        for (final key in prefs.getKeys())
          if (!_leaveOut(key)) key: ?prefs.get(key),
      },
    );
  }

  String encode() => json.encode({
    'app': 'SpendWise',
    'format': 1,
    'at': at.toIso8601String(),
    'data': data,
    'settings': settings,
  }, toEncodable: (o) => o is Timestamp ? o.toDate().toIso8601String() : '$o');

  static Backup decode(String text) {
    const notOne = BackupProblem("This isn't a SpendWise backup.");
    final Map<String, dynamic> file;
    try {
      file = json.decode(text) as Map<String, dynamic>;
    } catch (_) {
      throw notOne;
    }
    if (file['app'] != 'SpendWise') throw notOne;
    if (file['format'] != 1) {
      throw const BackupProblem(
        'This backup was made by a newer version of the app. Update the app '
        'first.',
      );
    }
    try {
      final data = file['data'] as Map<String, dynamic>;
      return Backup(
        DateTime.parse(file['at'] as String),
        {
          for (final c in DataManager.collections)
            if (data[c] case final List<dynamic> records)
              c: [
                for (final r in records)
                  if ((r as Map<String, dynamic>)['id'] case final String id
                      when id.isNotEmpty)
                    r
                  else
                    throw notOne,
              ],
        },
        {
          for (final e in (file['settings'] as Map<String, dynamic>).entries)
            if (!_leaveOut(e.key)) e.key: ?e.value as Object?,
        },
      );
    } catch (_) {
      throw const BackupProblem('This backup is damaged and was not used.');
    }
  }

  /// Makes everything as it was in this backup. What there is now is kept in
  /// [AutoBackups] first.
  Future<void> restore() async {
    await AutoBackups.keep(await take());
    for (final MapEntry(key: collection, value: records) in data.entries) {
      await DataManager.replaceStored(collection, records);
    }
    final prefs = await SharedPreferences.getInstance();
    for (final MapEntry(:key, :value) in settings.entries) {
      switch (value) {
        case final bool v:
          await prefs.setBool(key, v);
        case final int v:
          await prefs.setInt(key, v);
        case final double v:
          await prefs.setDouble(key, v);
        case final String v:
          await prefs.setString(key, v);
        case final List<dynamic> v:
          await prefs.setStringList(key, v.cast<String>());
      }
    }
    await OnlineStores.load();
    await BudgetPlans.load();
    await AppCustomization.load();
    await SmsAutoSync.load();
    await Repeats.load();
    DataManager.changes.value++;
  }
}

/// A backup on this phone.
typedef BackupCopy = ({File file, DateTime at, int transactions});

/// Copies the app makes by itself, once a day when it is opened. They help
/// against mistakes, not against losing the phone or removing the app.
abstract final class AutoBackups {
  static const lastKey = 'autoBackupLast';
  static const _kept = 14;

  @visibleForTesting
  static Future<Directory> Function() folder = () async => Directory(
    '${(await getApplicationSupportDirectory()).path}/backups',
  );

  static final _name = RegExp(r'^(\d{8}T\d{6})-(\d+)\.json\.gz$');

  /// Newest first.
  static Future<List<BackupCopy>> list() async {
    final dir = await folder();
    if (!await dir.exists()) return [];
    return [
      await for (final f in dir.list())
        if (f is File)
          if (_name.firstMatch(f.uri.pathSegments.last) case final m?)
            (
              file: f,
              at: DateTime.parse(m.group(1)!),
              transactions: int.parse(m.group(2)!),
            ),
    ]..sort((a, b) => b.at.compareTo(a.at));
  }

  static Future<Backup> read(BackupCopy copy) async {
    try {
      return Backup.decode(
        utf8.decode(gzip.decode(await copy.file.readAsBytes())),
      );
    } on BackupProblem {
      rethrow;
    } catch (_) {
      throw const BackupProblem('This backup is damaged and was not used.');
    }
  }

  static Future<void> keep(Backup backup) async {
    final dir = await folder();
    await dir.create(recursive: true);
    final stamp = backup.at
        .toIso8601String()
        .replaceAll(RegExp(r'[-:]'), '')
        .substring(0, 15);
    final name = '$stamp-${backup.countOf('transactions')}.json.gz';
    // Under another name until it is whole.
    final part = File('${dir.path}/$name.part');
    await part.writeAsBytes(
      gzip.encode(utf8.encode(backup.encode())),
      flush: true,
    );
    await part.rename('${dir.path}/$name');

    final copies = await list();
    if (copies.length <= _kept) return;
    // The fullest stays too: if transactions went missing without anyone
    // noticing, the latest ones all lack them.
    final fullest = copies.reduce(
      (a, b) => b.transactions > a.transactions ? b : a,
    );
    for (final c in copies.skip(_kept)) {
      if (c != fullest) await c.file.delete();
    }
  }

  /// Makes today's, unless there is one or there is nothing to keep.
  static Future<void> daily({DateTime? now}) async {
    try {
      final at = now ?? DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      final today = at.toIso8601String().substring(0, 10);
      if (prefs.getString(lastKey) == today) return;
      final backup = await Backup.take(now: at);
      if (backup.countOf('transactions') == 0) return;
      await keep(backup);
      await prefs.setString(lastKey, today);
    } catch (e) {
      debugPrint('AutoBackups: not made: $e');
    }
  }
}
