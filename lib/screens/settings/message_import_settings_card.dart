import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../services/message_import_service.dart';
import '../../services/sms_auto_sync.dart';
import '../../services/sms_reader_service.dart';

/// "today, 9:00 PM", "yesterday, 9:00 PM" or "3 Dec, 9:00 PM".
String syncedWhen(DateTime date) {
  final now = DateTime.now();
  final time = DateFormat('h:mm a').format(date);
  final day = DateUtils.isSameDay(date, now)
      ? 'today'
      : DateUtils.isSameDay(date, DateTime(now.year, now.month, now.day - 1))
      ? 'yesterday'
      : DateFormat('d MMM').format(date);
  return '$day, $time';
}

/// The daily sync and its time. Hidden while SMS isn't read at all.
class SmsAutoSyncSettings extends StatefulWidget {
  const SmsAutoSyncSettings({super.key});

  @override
  State<SmsAutoSyncSettings> createState() => _SmsAutoSyncSettingsState();
}

class _SmsAutoSyncSettingsState extends State<SmsAutoSyncSettings> {
  @override
  void initState() {
    super.initState();
    SmsAutoSync.load();
  }

  Future<void> _pickTime(TimeOfDay current) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      helpText: 'Sync SMS every day at',
    );
    if (picked != null) await SmsAutoSync.setTime(picked);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      MessageImportSettings.smsOn,
      SmsAutoSync.state,
    ]),
    builder: (context, _) {
      if (!MessageImportSettings.smsOn.value) return const SizedBox.shrink();
      final sync = SmsAutoSync.state.value;
      final last = sync.last;
      return Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.sync),
            title: const Text(
              'Sync every day',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
            subtitle: Text(
              last == null ? 'Not synced yet' : 'Last sync ${syncedWhen(last)}',
              style: const TextStyle(fontSize: 12),
            ),
            value: sync.enabled,
            onChanged: SmsAutoSync.setEnabled,
          ),
          if (sync.enabled)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: const Text(
                'Sync time',
                style: TextStyle(fontWeight: FontWeight.w500),
              ),
              subtitle: const Text(
                'Skipped if it synced in the 30 minutes before',
                style: TextStyle(fontSize: 12),
              ),
              trailing: Text(
                sync.time.format(context),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              onTap: () => _pickTime(sync.time),
            ),
        ],
      );
    },
  );
}

/// The SMS on/off switch shown in Settings. Turning it on asks for the
/// permission if it's missing.
class MessageImportSwitch extends StatefulWidget {
  const MessageImportSwitch({super.key});

  @override
  State<MessageImportSwitch> createState() => _MessageImportSwitchState();
}

class _MessageImportSwitchState extends State<MessageImportSwitch>
    with WidgetsBindingObserver {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MessageImportSettings.refreshSms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The SMS permission can be changed in the phone's own settings.
    if (state == AppLifecycleState.resumed) MessageImportSettings.refreshSms();
  }

  Future<void> _run(Future<void> Function() change) async {
    setState(() => _busy = true);
    try {
      await change();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setSms(bool on) => _run(() async {
    if (!on) return MessageImportSettings.setSmsEnabled(false);
    final access = await MessageImportSettings.allowSms();
    if (access != SmsAccess.permanentlyDenied || !mounted) return;
    // Android won't show its prompt again, so point to the phone settings.
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Allow SMS access'),
        content: const Text(
          'SMS permission is blocked for SpendWise. Open the phone settings, '
          'tap Permissions, then allow SMS.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (open == true) await openAppSettings();
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: MessageImportSettings.smsOn,
    builder: (context, on, _) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.sms_outlined),
      title: const Text(
        'Read SMS',
        style: TextStyle(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        SmsReaderService.isSupported
            ? 'Find transactions in bank SMS'
            : 'Only available on Android',
        style: const TextStyle(fontSize: 12),
      ),
      value: on,
      onChanged: SmsReaderService.isSupported && !_busy ? _setSms : null,
    ),
  );
}
