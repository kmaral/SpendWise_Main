import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_sms_inbox/flutter_sms_inbox.dart';
import 'package:permission_handler/permission_handler.dart';

import 'transaction_message_parser.dart';

enum SmsAccess { granted, denied, permanentlyDenied, unsupported }

class SmsReaderService {
  SmsReaderService._();

  /// Only Android lets apps read the SMS inbox.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> hasPermission() async =>
      isSupported && await Permission.sms.isGranted;

  static Future<SmsAccess> requestPermission() async {
    if (!isSupported) return SmsAccess.unsupported;
    final status = await Permission.sms.request();
    if (status.isGranted) return SmsAccess.granted;
    return status.isPermanentlyDenied
        ? SmsAccess.permanentlyDenied
        : SmsAccess.denied;
  }

  static Future<List<ParsedMessage>> read({
    required DateTime from,
    DateTime? to,
  }) async {
    const pageSize = 500;
    final found = <ParsedMessage>[];

    // The inbox is returned newest first; stop at the first page that
    // reaches past the cutoff.
    for (var start = 0; ; start += pageSize) {
      final page = await SmsQuery().querySms(start: start, count: pageSize);
      var reachedCutoff = false;
      for (final sms in page) {
        final date = sms.date;
        if (date == null) continue;
        if (date.isBefore(from)) {
          reachedCutoff = true;
          continue;
        }
        if (to != null && !date.isBefore(to)) continue;
        final sender = sms.address ?? '';
        final body = sms.body ?? '';
        final hash = sha1.convert(
          utf8.encode('$sender|${date.millisecondsSinceEpoch}|$body'),
        );
        final parsed = TransactionMessageParser.parse(
          id: 'sms_$hash',
          source: MessageSource.sms,
          sender: sender,
          body: body,
          date: date,
        );
        if (parsed != null) found.add(parsed);
      }
      if (reachedCutoff || page.length < pageSize) return found;
    }
  }
}
