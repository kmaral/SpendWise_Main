import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/backup.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';
import 'message_import_settings_card.dart' show syncedWhen;

/// Saves everything to a file and brings it back, and undoes deletions.
class BackupScreen extends StatefulWidget {
  final String currency;

  /// Called after the currency and the like may have changed.
  final VoidCallback? onSettingsChanged;

  const BackupScreen({
    super.key,
    required this.currency,
    this.onSettingsChanged,
  });

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> with ReloadsRestored {
  List<BackupCopy> _copies = [];
  List<DeletedItem> _deleted = [];
  bool _loaded = false;
  bool _allCopies = false;

  /// What is going on; nothing else can be started meanwhile.
  String? _busy;

  @override
  void initState() {
    super.initState();
    reloadRestored();
  }

  @override
  Future<void> reloadRestored() async {
    final deleted = await RecentlyDeleted.load();
    var copies = const <BackupCopy>[];
    try {
      copies = await AutoBackups.list();
    } catch (e) {
      debugPrint('Backups not listed: $e');
    }
    if (!mounted) return;
    setState(() {
      _deleted = deleted;
      _copies = copies;
      _loaded = true;
    });
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Runs [action] under a progress line, and says so when it fails.
  Future<void> _run(
    String doing,
    Future<void> Function() action, {
    required String failed,
  }) async {
    if (_busy != null) return;
    setState(() => _busy = doing);
    try {
      await action();
    } on BackupProblem catch (e) {
      if (mounted) _say(e.message);
    } catch (e) {
      debugPrint('$doing: $e');
      if (mounted) _say(failed);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _saveFile() => _run(
    'Making a backup…',
    () async {
      final backup = await Backup.take();
      final day = DateFormat('yyyy-MM-dd').format(backup.at);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save the backup',
        fileName: 'SpendWise-backup-$day.json',
        bytes: Uint8List.fromList(utf8.encode(backup.encode())),
      );
      if (path != null && mounted) {
        _say('Backup saved: ${_transactions(backup.countOf('transactions'))}');
      }
    },
    failed: "Couldn't save the backup. Please try again.",
  );

  Future<void> _openFile() => _run(
    'Reading the backup…',
    () async {
      final picked = await FilePicker.platform.pickFiles(withData: true);
      final bytes = picked?.files.single.bytes;
      if (bytes == null) return;
      await _restore(
        Backup.decode(utf8.decode(bytes, allowMalformed: true)),
      );
    },
    failed: "Couldn't read this file.",
  );

  Future<void> _openCopy(BackupCopy copy) => _run(
    'Reading the backup…',
    () async => _restore(await AutoBackups.read(copy)),
    failed: "Couldn't read this backup.",
  );

  static String _transactions(int n) =>
      '$n transaction${n == 1 ? '' : 's'}';

  Future<void> _restore(Backup backup) async {
    if (!mounted) return;
    int count(String c) => backup.countOf(c);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Go back to this backup?'),
        content: Text(
          'From ${DateFormat('d MMM yyyy, h:mm a').format(backup.at)}: '
          '${_transactions(count('transactions'))}, '
          '${count('accounts')} accounts, ${count('creditCards')} cards, '
          '${count('loans')} loans and ${count('investments')} investments.'
          '\n\n'
          'Everything becomes as it was then. Anything added or changed since '
          'is replaced. A copy of how it is now is kept first, so you can go '
          'back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = 'Restoring… Keep the app open.');
    try {
      await backup.restore();
    } on BackupProblem {
      rethrow;
    } catch (e) {
      debugPrint('Restore failed: $e');
      throw const BackupProblem(
        "Couldn't finish. Try again, or go back with the newest copy on this "
        'phone.',
      );
    }
    widget.onSettingsChanged?.call();
    await reloadRestored();
    if (mounted) _say('Everything is back as it was');
  }

  Future<void> _bringBack(DeletedItem d) => _run(
    'Bringing it back…',
    () async {
      await RecentlyDeleted.restore(d);
      if (mounted) _say('"${d.name}" is back');
    },
    failed: "Couldn't bring it back. Please try again.",
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final latest = _copies.firstOrNull;
    final shown = _allCopies ? _copies : _copies.take(3).toList();
    const gap = SizedBox(height: 18);
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Backup'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: Column(
        children: [
          if (_busy case final busy?) ...[
            const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(busy, style: fadedText(context, size: 13)),
            ),
          ],
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                GlassCard(
                  label: 'Last copy on this phone',
                  amount: latest == null
                      ? _loaded
                            ? 'None yet'
                            : '…'
                      : toBeginningOfSentenceCase(syncedWhen(latest.at)),
                  note: Text(
                    'One is made each day you open the app. The last 14 are '
                    'kept.',
                    style: GlassCard.faded,
                  ),
                  stats: [
                    if (latest != null)
                      ('Transactions', '${latest.transactions}', null),
                    ('Copies', '${_copies.length}', null),
                    ('Deleted lately', '${_deleted.length}', null),
                  ],
                ),
                gap,
                SoftPanel(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      SoftRow(
                        logo: BrandLogo(
                          null,
                          icon: Icons.save_alt,
                          color: cs.primary,
                          size: 40,
                        ),
                        title: 'Save a backup file',
                        caption: 'To Google Drive or a folder you choose',
                        onTap: _busy == null ? _saveFile : null,
                      ),
                      SoftRow(
                        logo: BrandLogo(
                          null,
                          icon: Icons.settings_backup_restore,
                          color: cs.primary,
                          size: 40,
                        ),
                        title: 'Restore from a file',
                        caption: 'Everything becomes as it was in the backup',
                        onTap: _busy == null ? _openFile : null,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Text(
                    'The file has all your transactions, accounts, budgets '
                    'and settings, but not the app lock PIN. Anyone who has '
                    'the file can read it, so keep it somewhere private.',
                    style: fadedText(context),
                  ),
                ),
                gap,
                if (_copies.isNotEmpty) ...[
                  const ListTitle('Copies on this phone'),
                  SoftPanel(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final copy in shown)
                          SoftRow(
                            title: DateFormat(
                              'EEE, d MMM yyyy, h:mm a',
                            ).format(copy.at),
                            caption: _transactions(copy.transactions),
                            onTap: _busy == null ? () => _openCopy(copy) : null,
                          ),
                        if (_copies.length > shown.length)
                          TextButton(
                            onPressed: () => setState(() => _allCopies = true),
                            child: Text('Show all ${_copies.length}'),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(
                      'These go away with the app if it is removed, or if the '
                      'phone is lost. A backup file does not.',
                      style: fadedText(context),
                    ),
                  ),
                  gap,
                ],
                const ListTitle('Recently deleted'),
                if (_deleted.isEmpty)
                  EmptyState(
                    icon: Icons.delete_outline,
                    title: _loaded ? 'Nothing deleted' : 'Loading…',
                    subtitle: 'What you delete stays here for 30 days',
                  )
                else
                  SoftPanel(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: [for (final d in _deleted) _deletedRow(d)],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _deletedRow(DeletedItem d) {
    final t = d.transaction;
    final gone = DateTime.now().difference(d.at).inDays;
    final left = RecentlyDeleted.keep.inDays - gone;
    return SoftRow(
      logo: BrandLogo(
        null,
        icon: d.kind.icon,
        color: Theme.of(context).colorScheme.primary,
        size: 36,
      ),
      title: d.name,
      caption: [
        d.kind.label,
        if (t != null) formatMoney(t.amount, widget.currency, decimals: 0),
        left <= 1 ? 'last day' : '$left days left',
      ].join(' · '),
      amount: TextButton(
        onPressed: _busy == null ? () => _bringBack(d) : null,
        child: const Text('Restore'),
      ),
    );
  }
}
