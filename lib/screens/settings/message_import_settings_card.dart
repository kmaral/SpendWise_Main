import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../services/gmail_reader_service.dart';
import '../../services/message_import_service.dart';
import '../../services/sms_reader_service.dart';

/// The SMS and Gmail on/off switches shown in Settings. Turning one on asks
/// for whatever permission is missing.
class MessageImportSwitches extends StatefulWidget {
  const MessageImportSwitches({super.key});

  @override
  State<MessageImportSwitches> createState() => _MessageImportSwitchesState();
}

class _MessageImportSwitchesState extends State<MessageImportSwitches>
    with WidgetsBindingObserver {
  bool _sms = false;
  bool _email = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The SMS permission can be changed in the phone's own settings.
    if (state == AppLifecycleState.resumed && !_busy) _load();
  }

  Future<void> _load() async {
    final sms =
        await MessageImportSettings.smsEnabled() != false &&
        await SmsReaderService.hasPermission();
    final email = await MessageImportSettings.emailEnabled();
    if (!mounted) return;
    setState(() {
      _sms = sms;
      _email = email;
    });
  }

  Future<void> _run(Future<void> Function() change) async {
    setState(() => _busy = true);
    try {
      await change();
    } finally {
      _busy = false;
      await _load();
    }
  }

  Future<void> _setSms(bool on) => _run(() async {
    if (!on) return MessageImportSettings.setSmsEnabled(false);
    final access = await SmsReaderService.requestPermission();
    if (access == SmsAccess.denied) return;
    await MessageImportSettings.setSmsEnabled(true);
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

  Future<void> _setEmail(bool on) => _run(() async {
    if (!on) {
      await MessageImportSettings.setEmailEnabled(false);
      await GmailReaderService.disconnect();
      return;
    }
    try {
      if (await GmailReaderService.connect()) {
        await MessageImportSettings.setEmailEnabled(true);
      }
    } on GmailException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    }
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SwitchListTile(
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
          value: _sms,
          onChanged: SmsReaderService.isSupported && !_busy ? _setSms : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.mail_outline),
          title: const Text(
            'Read Gmail',
            style: TextStyle(fontWeight: FontWeight.w500),
          ),
          subtitle: Text(
            GmailReaderService.isSupported
                ? 'Find transactions in bank emails (read-only)'
                : 'Only available on Android',
            style: const TextStyle(fontSize: 12),
          ),
          value: _email,
          onChanged: GmailReaderService.isSupported && !_busy
              ? _setEmail
              : null,
        ),
      ],
    );
  }
}
