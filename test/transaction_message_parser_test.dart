import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/services/gmail_reader_service.dart';
import 'package:spendwise/services/transaction_message_parser.dart';

ParsedMessage? parse(
  String body, {
  String sender = 'VM-HDFCBK-S',
  MessageSource source = MessageSource.sms,
}) => TransactionMessageParser.parse(
  id: 'x',
  source: source,
  sender: sender,
  body: body,
  date: DateTime(2026, 1, 1),
);

void main() {
  // body: (type, amount, merchant, last4)
  final transactions = {
    'Sent Rs.500.00\nFrom HDFC Bank A/C *1234\nTo ZOMATO\nOn 01/01/26\nRef 123456789012\nNot You? Call 18002586161/SMS BLOCK UPI':
        ('expense', 500.0, 'ZOMATO', '1234'),
    'ICICI Bank Acct XX123 debited for Rs 240.00 on 01-Jan-26; ZOMATO credited. UPI:123456789012. Call 18002662 for dispute.':
        ('expense', 240.0, 'ZOMATO', '123'),
    'Dear UPI user A/C X1234 debited by 20.0 on date 01Jan26 trf to RAMESH KUMAR Refno 123456789012. If not u? call 1800111109. -SBI':
        ('expense', 20.0, 'RAMESH KUMAR', '1234'),
    'INR 1,500.50 spent using ICICI Bank Card XX9876 on 01-Jan-26 on AMAZON. Avl Limit: INR 1,00,000.00. If not you, call 1800':
        ('expense', 1500.5, 'AMAZON', '9876'),
    'Rs.350.00 spent on your SBI Credit Card ending 4321 at BIG SHOPPING MALL on 01/01/26.':
        ('expense', 350.0, 'BIG SHOPPING MALL', '4321'),
    'INR 500.00 debited\nA/c no. XX1234\n01-01-26, 12:00:00\nUPI/P2M/123456789012/SWIGGY\nNot you? SMS BLOCKUPI':
        ('expense', 500.0, 'SWIGGY', '1234'),
    'Received Rs.750.00 in your Kotak Bank AC X1234 from ravi@okaxis on 01-01-26.UPI Ref:123456789012.':
        ('income', 750.0, 'ravi@okaxis', '1234'),
    'Your a/c XX1234 is credited with INR 50,000.00 on 01-01-26 towards SALARY. Avl Bal INR 75,000.00':
        ('income', 50000.0, null, '1234'),
    'Avl Bal: Rs 900.00. Rs 100.00 withdrawn from A/c XX1234 at ATM MG ROAD on 01-01-26':
        ('expense', 100.0, 'ATM MG ROAD', '1234'),
    'Rs 99 credited to your A/c XX1234 as reversal of failed UPI txn Ref 123456789012':
        ('income', 99.0, null, '1234'),
    'NEFT of Rs 5000.00 from A/c XX1234 credited to beneficiary ANIL on 01-01-26':
        ('expense', 5000.0, null, '1234'),
  };
  transactions.forEach((body, want) {
    test('reads: ${body.split('\n').first}', () {
      final p = parse(body)!;
      expect(p.type, want.$1);
      expect(p.amount, want.$2);
      if (want.$3 != null) expect(p.merchant, want.$3);
      expect(p.last4, want.$4);
    });
  });

  for (final body in [
    '123456 is the OTP for txn of INR 500.00 at AMAZON on your card XX1234. Do not share.',
    'Your OTP is 445566. Rs 500 will be paid from A/c XX1234',
    'Rs 199.00 will be debited from A/c XX1234 on 05-01-26 for NETFLIX mandate',
    'Txn of Rs 500 on card XX1234 declined due to insufficient funds',
    'Payment of Rs 500 from A/c XX1234 failed. Amount not debited',
    'Your credit card bill of Rs 5000 is due on 05-01-26. Card XX1234',
    'You are eligible for a loan. Rs 5,00,000 credited to your A/c in minutes',
    'RAVI has requested Rs 500 on UPI ravi@okaxis. Pay to have it debited',
    'Avl Bal in A/c XX1234 is Rs 900.00',
  ]) {
    test('skips: $body', () => expect(parse(body), isNull));
  }

  test('skips promotional senders and chats from people', () {
    const body = 'Rs 500 paid to me yesterday, thanks';
    expect(parse(body, sender: 'AD-OFFERS-P'), isNull);
    expect(parse(body, sender: '+919812345678'), isNull);
  });

  test('reads an HTML-only bank email', () {
    const html =
        '<html><head><style>.a{color:red}</style></head><body><p>Dear Customer,</p>'
        '<p>Rs.500.00 has been debited from account <b>1234</b> to VPA zomato@paytm\n'
        ' ZOMATO on 01-01-26.</p><p>Your UPI transaction reference number is 123456789012.</p>'
        '<p>Never share your OTP. You may be eligible for other products.</p></body></html>';
    final p = GmailReaderService.parseMessage({
      'id': 'abc',
      'internalDate': '1767225600000',
      'payload': {
        'headers': [
          {'name': 'From', 'value': 'HDFC Bank <alerts@hdfcbank.net>'},
        ],
        'mimeType': 'multipart/alternative',
        'parts': [
          {
            'mimeType': 'text/html',
            'body': {
              'data': base64Url.encode(utf8.encode(html)).replaceAll('=', ''),
            },
          },
        ],
      },
    });
    expect(p, isNotNull);
    expect(p!.id, 'gmail_abc');
    expect((p.type, p.amount, p.last4), ('expense', 500.0, '1234'));
    expect(p.merchant, 'ZOMATO');
    expect(p.reference, '123456789012');
  });
}
