enum MessageSource { sms, email }

/// A completed transaction recognised in a bank SMS or email.
class ParsedMessage {
  /// Stable across scans, so the same message is never imported twice.
  final String id;
  final MessageSource source;
  final String sender;
  final DateTime date;
  final double amount;

  /// 'income' or 'expense'.
  final String type;

  /// Who was paid / who paid, or null if the message doesn't say.
  final String? merchant;

  /// Last digits of the account or card the message is about.
  final String? last4;
  final bool isCreditCard;
  final String? upiId;

  /// Bank/UPI reference number.
  final String? reference;

  /// The part of the message the details were read from.
  final String snippet;

  const ParsedMessage({
    required this.id,
    required this.source,
    required this.sender,
    required this.date,
    required this.amount,
    required this.type,
    required this.snippet,
    this.merchant,
    this.last4,
    this.isCreditCard = false,
    this.upiId,
    this.reference,
  });

  /// A credit to a card is usually the user paying their own bill.
  bool get looksLikeCardPayment =>
      type == 'income' &&
      isCreditCard &&
      snippet.toLowerCase().contains('payment');
}

/// Recognises completed debits/credits in Indian bank, card and UPI alerts.
///
/// Everything runs on the device. Requests, reminders, failures, OTPs and
/// offers are rejected, because no money has moved.
class TransactionMessageParser {
  TransactionMessageParser._();

  static RegExp _re(String s) => RegExp(s, caseSensitive: false);

  static final _amount = _re(
    r'(?:\brs\.?|\binr\.?|₹)\s*([\d,]*\d(?:\.\d{1,2})?)'
    // SBI style: "debited by 20.0", with no currency.
    r'|\b(?:debited|credited)\s+(?:by|for|with)\s+([\d,]*\d(?:\.\d{1,2})?)\b',
  );
  static final _balanceBefore = _re(
    r'\b(?:bal|balance|limit|lmt|outstanding|due)\b[\s.:\-]*(?:is|of)?[\s:\-]*$',
  );
  static final _debit = _re(
    r'\b(?:debited|spent|withdrawn|paid|sent|charged|deducted|purchased|transferred)\b'
    r'|\bcredited to (?:the |your )?benef',
  );
  static final _credit = _re(
    r'\b(?:credited|received|deposited|refund(?:ed)?|reversed)\b(?! to (?:the |your )?benef)',
  );
  static final _weakDebit = _re(
    r'\b(?:payment|transaction|txn|purchase) (?:of|for)\b',
  );
  static final _otp = _re(
    r'\b\d{4,8}\s+is\s[^.\n]{0,40}\b(?:otp|one[- ]time|code|password)\b'
    r'|\b(?:otp|one[- ]time password|verification code)\b[^.\n]{0,60}\bis\b[\s:]*\d{4,8}\b'
    r'|\botp (?:for|to)\b',
  );
  static final _notCompleted = _re(
    r'\b(?:will|shall|to|would) be (?:auto[- ]?)?(?:debited|credited|deducted|charged|processed)\b'
    r'|\bdeclined\b|\bunsuccessful\b|\bnot (?:been )?(?:processed|completed)\b'
    r'|\bis due\b|\bdue (?:on|date|by)\b'
    r'|\bhas requested\b|\bcollect request\b|\brequested money\b'
    r'|\bmandate\b[^.\n]{0,60}\b(?:created|registered|set up|activated)\b',
  );
  static final _offer = _re(
    r'\bpre-?approved\b|\beligible\b|\bapply now\b|\bcongratulations\b',
  );
  static final _failed = _re(r'\bfailed\b');
  static final _returned = _re(r'\b(?:refund|revers)');
  static final _account = _re(
    r'\b(?:a/?c|acct|account|card)\b'
    r'(?:\s*(?:no\.?|number|ending|with|in|:))*[\s.:]*(?:\d*[x*•]+[\s\-]*)?(\d{3,6})\b',
  );
  static final _creditCardWord = _re(r'(?<!debit )\bcard\b');
  static final _vpa = RegExp(r'\b[\w.\-]{2,}@[a-zA-Z]+\b(?!\.[a-zA-Z])');
  static final _reference = _re(
    r'\b(?:ref|refno|rrn|utr|upi|txn|imps|neft)[^\d\n]{0,25}(\d{10,16})\b',
  );

  static const _name = r"([a-z0-9][\w &'*@.\-]{1,40}?)";
  static const _nameEnd =
      r'(?=\s+(?:on|ref|refno|via|using|upi|avl|avbl|for|through|dated|is|has|was|info)\b|\.(?:\s|$)|\.(?=upi|not|avl)|[,;(\n]|\s*$)';
  static final _anyParty = [
    _re(r'\bvpa\s+\S+@\S+\s+' '$_name$_nameEnd'),
    _re(r'\bupi/p2[am]/\d+/([^/\n]{2,40})'),
  ];
  static final _payee = [
    _re(r';\s*([^;.\n]{2,40}?)\s+credited\b'),
    _re(r'\bat\s+' '$_name$_nameEnd'),
    _re(r'\bto\s+(?:vpa\s+)?' '$_name$_nameEnd'),
    // ICICI cards: "... on 01-Jan-26 on AMAZON."
    _re(r'\bon\s+\d{1,2}[-/]\w{2,3}[-/]\d{2,4}\s+(?:on|at)\s+' '$_name$_nameEnd'),
  ];
  static final _payer = [
    _re(r'\b(?:from|by)\s+(?:vpa\s+)?' '$_name$_nameEnd'),
  ];
  static final _notAName = _re(
    r'^(?:your|you|a/?c|ac|acct|account|card|vpa|the|us|this|xx|call|block|avoid|any|benef\w*|dear)\b'
    r'|^\d+$|\bbank\b.*\b(?:a/?c|ac|acct|account|card)\b|^(?:rs|inr)\b',
  );

  static ParsedMessage? parse({
    required String id,
    required MessageSource source,
    required String sender,
    required String body,
    required DateTime date,
  }) {
    // Telecom-registered promotional senders end in "-P".
    if (source == MessageSource.sms && RegExp(r'-P$').hasMatch(sender)) {
      return null;
    }
    final text = body
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[ \t\u00a0]+'), ' ')
        .trim();
    if (_otp.hasMatch(text)) return null;

    for (final match in _amount.allMatches(text)) {
      final before = text.substring(0, match.start);
      if (_balanceBefore.hasMatch(before)) continue;

      final value = double.tryParse(
        (match.group(1) ?? match.group(2))!.replaceAll(',', ''),
      );
      if (value == null || value <= 0) continue;

      final type = _direction(text, match);
      if (type == null) continue;

      // Emails carry long footers, so only judge the text around the amount.
      final snippet = text
          .substring(
            (match.start - 160).clamp(0, text.length),
            (match.end + 220).clamp(0, text.length),
          )
          .trim();
      if (_notCompleted.hasMatch(snippet)) return null;
      // Real alerts often advertise in the footer, so check this line only.
      final lineStart = before.lastIndexOf('\n') + 1;
      final lineEnd = text.indexOf('\n', match.end);
      final line = text.substring(
        lineStart,
        lineEnd < 0 ? text.length : lineEnd,
      );
      if (_offer.hasMatch(line)) return null;
      if (_failed.hasMatch(snippet) && !_returned.hasMatch(snippet)) {
        return null;
      }

      final digits = _account.firstMatch(snippet)?.group(1);
      final upiId = _vpa.firstMatch(snippet)?.group(0);
      final reference = _reference.firstMatch(snippet)?.group(1);
      final fromBusiness =
          source == MessageSource.sms && RegExp('[A-Za-z]').hasMatch(sender);
      if (digits == null &&
          upiId == null &&
          reference == null &&
          !fromBusiness) {
        continue;
      }

      return ParsedMessage(
        id: id,
        source: source,
        sender: sender,
        date: date,
        amount: value,
        type: type,
        merchant: _merchant(snippet, type) ?? upiId,
        last4: digits != null && digits.length > 4
            ? digits.substring(digits.length - 4)
            : digits,
        isCreditCard: _creditCardWord.hasMatch(snippet),
        upiId: upiId,
        reference: reference,
        snippet: snippet,
      );
    }
    return null;
  }

  /// The verb closest to the amount decides: "debited for Rs 240; ZOMATO
  /// credited" is money out even though it also says "credited".
  static String? _direction(String text, RegExpMatch amount) {
    final start = (amount.start - 90).clamp(0, text.length);
    final end = (amount.end + 90).clamp(0, text.length);
    final window = text.substring(start, end);

    int distance(RegExp verb) {
      var best = 1 << 20;
      for (final m in verb.allMatches(window)) {
        final from = m.start + start, to = m.end + start;
        final d = to <= amount.start
            ? amount.start - to
            : from >= amount.end
            ? from - amount.end
            : 0;
        if (d < best) best = d;
      }
      return best;
    }

    final debit = distance(_debit), credit = distance(_credit);
    if (debit == credit) return _weakDebit.hasMatch(window) ? 'expense' : null;
    return debit < credit ? 'expense' : 'income';
  }

  static String? _merchant(String text, String type) {
    for (final pattern in [
      ..._anyParty,
      ...type == 'income' ? _payer : _payee,
    ]) {
      for (final match in pattern.allMatches(text)) {
        final name = match.group(1)!.trim();
        if (name.length > 1 && !_notAName.hasMatch(name)) return name;
      }
    }
    return null;
  }

  static final _expenseCategories = {
    'Groceries': _re(r'bigbasket|blinkit|zepto|d-?mart|jiomart|instamart|grocer'),
    'Food': _re(r'zomato|swiggy|restaurant|\bcafe|domino|pizza|\bkfc\b|mcdonald|starbucks'),
    'Fuel': _re(r'petrol|\bfuel|hpcl|bpcl|iocl|indian ?oil|\bshell\b'),
    'Transport': _re(r'\buber|\bola\b|rapido|\bmetro\b|irctc|redbus'),
    'Entertainment': _re(r'netflix|spotify|hotstar|bookmyshow|prime video|\bpvr\b|\binox\b'),
    'Shopping': _re(r'amazon|flipkart|myntra|\bajio\b|meesho|nykaa'),
    'Bills': _re(r'electric|bescom|airtel|\bjio\b|vodafone|broadband|recharge'),
    'Health': _re(r'pharma|apollo|hospital|medplus|\b1mg\b|clinic'),
    'Rent': _re(r'\brent\b'),
  };
  static final _incomeCategories = {
    'Salary': _re(r'\bsalary\b|\bpayroll\b'),
    'Refund': _re(r'\brefund|\brevers|\bcashback\b'),
    'Investment': _re(r'\bdividend\b'),
    'Interest': _re(r'\binterest\b'),
  };
  static final _cash = _re(r'\bwithdrawn\b|\batm\b');

  /// A likely category name, or null when there's nothing to go on. It may
  /// not be one of the user's categories.
  static String? suggestCategory(ParsedMessage message) => suggestFor(
    type: message.type,
    party: '${message.merchant ?? ''} ${message.upiId ?? ''}',
    text: message.snippet,
  );

  /// [party] is who was paid; [text] is anything else known about it.
  static String? suggestFor({
    required String type,
    required String party,
    required String text,
  }) {
    if (type == 'income') {
      for (final e in _incomeCategories.entries) {
        if (e.value.hasMatch(text)) return e.key;
      }
      return null;
    }
    for (final e in _expenseCategories.entries) {
      if (e.value.hasMatch(party)) return e.key;
    }
    return _cash.hasMatch(text) ? 'Cash Withdrawal' : null;
  }

  static String htmlToText(String html) {
    const named = {
      'nbsp': ' ', 'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"',
      'apos': "'", 'rsquo': "'", 'lsquo': "'", 'ndash': '-', 'mdash': '-',
    };
    return html
        .replaceAll(_re(r'<!--[\s\S]*?-->'), ' ')
        .replaceAll(_re(r'<(style|script|head)\b[\s\S]*?</\1\s*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(_re(r'<(?:br|/p|/div|/tr|/li|/h\d)\b[^>]*>'), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAllMapped(_re(r'&(#x?[0-9a-f]+|[a-z]+);'), (m) {
          final entity = m[1]!.toLowerCase();
          if (!entity.startsWith('#')) return named[entity] ?? ' ';
          final code = entity.startsWith('#x')
              ? int.tryParse(entity.substring(2), radix: 16)
              : int.tryParse(entity.substring(1));
          return code == null || code > 0x10FFFF
              ? ' '
              : String.fromCharCode(code);
        });
  }
}
