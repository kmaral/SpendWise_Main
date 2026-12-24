import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'transaction_message_parser.dart';

class GmailException implements Exception {
  final String message;
  const GmailException(this.message);
  @override
  String toString() => message;
}

class GmailResult {
  final List<ParsedMessage> messages;

  /// True if there were more matching emails than we read.
  final bool truncated;
  const GmailResult(this.messages, {required this.truncated});
}

/// Reads bank alerts from Gmail with read-only access. Emails go straight
/// from Google to the device and are never stored.
class GmailReaderService {
  GmailReaderService._();

  /// The newest this many emails are read, to keep a scan reasonably quick.
  static const maxMessages = 1000;
  static const _scopes = [
    'email',
    'https://www.googleapis.com/auth/gmail.readonly',
  ];

  /// iOS needs its own Google client ID, which this project doesn't have.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // Deliberately separate from AuthService's sign-in, so that logging in to
  // SpendWise never asks for email access.
  static GoogleSignIn _signIn() => GoogleSignIn(scopes: _scopes);

  /// Shows Google's account and consent screens. False if cancelled.
  static Future<bool> connect() async {
    if (!isSupported) return false;
    try {
      return await _signIn().signIn() != null;
    } catch (e) {
      throw GmailException(
        'Google sign-in failed. Check your connection and that Gmail access '
        'is set up for this app. ($e)',
      );
    }
  }

  static Future<void> disconnect() async {
    if (isSupported) await _signIn().signOut();
  }

  /// Returns null if the user needs to [connect] (again).
  static Future<GmailResult?> read({
    required DateTime from,
    DateTime? to,
  }) async {
    if (!isSupported) return null;
    final account = await _signIn().signInSilently();
    if (account == null) return null;
    final client = http.Client();
    try {
      return await _read(client, account, from, to);
    } finally {
      client.close();
    }
  }

  static Future<GmailResult> _read(
    http.Client client,
    GoogleSignInAccount account,
    DateTime from,
    DateTime? to,
  ) async {
    var token = (await account.authentication).accessToken;

    Future<Map<String, dynamic>> get(
      String path,
      Map<String, String> query,
    ) async {
      final uri = Uri.https(
        'gmail.googleapis.com',
        '/gmail/v1/users/me/$path',
        query,
      );
      Future<http.Response> send() => client
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 30));

      var response = await send();
      if (response.statusCode == 401) {
        // The cached token expired; drop it and get a fresh one.
        await account.clearAuthCache();
        token = (await account.authentication).accessToken;
        response = await send();
      }
      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      throw GmailException(switch (response.statusCode) {
        403 => 'Gmail refused access. The Gmail API may not be enabled for this app.',
        429 => 'Gmail is busy. Please try again in a minute.',
        _ => 'Gmail returned an error (${response.statusCode}).',
      });
    }

    final ids = <String>[];
    String? pageToken;
    do {
      final page = await get('messages', {
        'q':
            'after:${from.millisecondsSinceEpoch ~/ 1000} '
            '${to == null ? '' : 'before:${to.millisecondsSinceEpoch ~/ 1000} '}'
            '-category:promotions -category:social '
            '{debited credited spent withdrawn transferred refunded upi}',
        'maxResults': '100',
        if (pageToken != null) 'pageToken': pageToken,
      });
      ids.addAll([
        for (final m in page['messages'] as List? ?? const [])
          m['id'] as String,
      ]);
      pageToken = page['nextPageToken'] as String?;
    } while (pageToken != null && ids.length < maxMessages);

    final wanted = ids.take(maxMessages).toList();
    final found = <ParsedMessage>[];
    const batch = 10;
    for (var i = 0; i < wanted.length; i += batch) {
      final messages = await Future.wait([
        for (final id in wanted.skip(i).take(batch))
          get('messages/$id', {'format': 'full'}),
      ]);
      found.addAll(messages.map(parseMessage).nonNulls);
    }
    return GmailResult(
      found,
      truncated: pageToken != null || ids.length > wanted.length,
    );
  }

  /// Parses a Gmail API `messages.get` response.
  @visibleForTesting
  static ParsedMessage? parseMessage(Map<String, dynamic> message) {
    final payload = message['payload'] as Map<String, dynamic>? ?? const {};
    final plain = <String>[], html = <String>[];

    void walk(Map<String, dynamic> part) {
      final data = (part['body'] as Map?)?['data'] as String?;
      final mime = part['mimeType'] as String? ?? '';
      if (data != null && mime.startsWith('text/')) {
        final text = utf8.decode(
          base64Url.decode(base64Url.normalize(data)),
          allowMalformed: true,
        );
        if (mime == 'text/html') {
          html.add(TransactionMessageParser.htmlToText(text));
        } else {
          // Plain-text emails are hard-wrapped mid-sentence; rejoin lines.
          plain.add(
            text
                .replaceAll('\r\n', '\n')
                .replaceAll(RegExp(r'(?<!\n)\n(?!\n)'), ' '),
          );
        }
      }
      for (final child in part['parts'] as List? ?? const []) {
        walk(child as Map<String, dynamic>);
      }
    }

    walk(payload);

    final from = (payload['headers'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .where((h) => (h['name'] as String).toLowerCase() == 'from')
        .map((h) => h['value'] as String)
        .firstOrNull;

    // Some banks put only a stub in the plain-text part, so try both.
    for (final body in [...plain, ...html]) {
      final parsed = TransactionMessageParser.parse(
        id: 'gmail_${message['id']}',
        source: MessageSource.email,
        sender: from ?? 'Email',
        body: body,
        date: DateTime.fromMillisecondsSinceEpoch(
          int.parse(message['internalDate'] as String),
        ),
      );
      if (parsed != null) return parsed;
    }
    return null;
  }
}
