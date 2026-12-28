import 'package:flutter/material.dart';

import '../data/brands.dart';
import '../models/models.dart';

/// Whose something is: the bank, UPI app, lender or broker, if it is one that
/// has a logo. Null otherwise.
abstract final class Brands {
  static final _found = <String, String?>{};

  /// Every name there is, longest first, so that "South Indian Bank" isn't
  /// taken for Indian Bank.
  static final _names = [
    for (final MapEntry(key: brand, value: names) in brandNames.entries)
      for (final name in names) (brand: brand, name: name),
  ]..sort((a, b) => b.name.length.compareTo(a.name.length));

  /// Names that share words with a brand without being it: co-operative and
  /// rural banks, Jan Dhan accounts, and small stock brokers.
  static final _other = RegExp(
    r' (co operative|cooperative|sahakari|gramin|grameen|grameena|grama|rural|'
    r'nagarik|nagari|urban|mahila|jan dhan|stock brokers|'
    r'stock and share brokers) ',
  );

  static String? named(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    return _found.putIfAbsent(text, () => _find(text));
  }

  static String? _find(String text) {
    final words = text
        .toLowerCase()
        .replaceAll('&', ' and ')
        .replaceAll(RegExp('[^a-z0-9]+'), ' ')
        .trim();
    final padded = ' $words ';
    if (_other.hasMatch(padded)) return null;
    for (final (:brand, :name) in _names) {
      if (padded.contains(' $name ')) return brand;
    }
    return null;
  }

  /// The app a UPI ID was made with, for the endings only one app gives out.
  static String? ofUpiId(String? upiId) {
    final at = upiId?.lastIndexOf('@') ?? -1;
    if (at < 0) return null;
    return switch (upiId!.substring(at + 1).trim().toLowerCase()) {
      'okhdfcbank' || 'okaxis' || 'oksbi' || 'okicici' => 'google_pay',
      'ybl' || 'ibl' || 'axl' => 'phonepe',
      'paytm' || 'ptyes' || 'ptaxis' || 'ptsbi' || 'pthdfc' => 'paytm',
      'apl' || 'yapl' || 'rapl' => 'amazon_pay',
      'waaxis' || 'wahdfcbank' || 'waicici' || 'wasbi' => 'whatsapp',
      'upi' => 'bhim',
      'ikwik' => 'mobikwik',
      'freecharge' => 'freecharge',
      'naviaxis' => 'navi',
      'jupiteraxis' => 'jupiter',
      'fam' => 'fampay',
      _ => null,
    };
  }

  /// With [accounts] and [cards], one that says nothing itself goes by what it
  /// pays from.
  static String? ofMethod(
    PaymentMethod m, {
    List<Account> accounts = const [],
    List<CreditCard> cards = const [],
  }) {
    final own =
        named(m.name) ??
        (m.type == 'upi' ? ofUpiId(m.upiId) : null) ??
        named(m.bankName);
    if (own != null) return own;
    for (final c in cards) {
      if (c.id == m.linkedCreditCardId) return ofCard(c);
    }
    for (final a in accounts) {
      if (a.id == m.linkedAccountId) return ofAccount(a);
    }
    return null;
  }

  static String? ofAccount(Account a) =>
      named(a.bankName) ?? named(a.name) ?? _ofIfsc(a.ifscCode);

  /// The first four letters of an IFSC code are the bank's.
  static String? _ofIfsc(String? code) {
    final text = code?.trim().toUpperCase() ?? '';
    return text.length < 4 ? null : ifscBanks[text.substring(0, 4)];
  }

  static String? ofCard(CreditCard c) => named(c.bank) ?? named(c.name);

  static String? ofLoan(Loan l) => named(l.lender) ?? named(l.name);

  /// Whose [accountId] of a transaction is: an account, card or loan.
  static String? ofAccountId(
    String? accountId, {
    required List<Account> accounts,
    required List<CreditCard> cards,
    required List<Loan> loans,
  }) {
    for (final a in accounts) {
      if (a.id == accountId) return ofAccount(a);
    }
    for (final c in cards) {
      if ('card_${c.id}' == accountId) return ofCard(c);
    }
    for (final l in loans) {
      if ('loan_${l.id}' == accountId) return ofLoan(l);
    }
    return null;
  }
}

/// The logo of [brand], or [icon] when there is none. The name is always
/// written next to it, so screen readers skip it.
class BrandLogo extends StatelessWidget {
  final String? brand;
  final IconData icon;
  final Color color;
  final double size;

  /// Without a logo, puts the icon on a tinted tile of the same size. Meant
  /// for the start of a row; next to small text the bare icon is enough.
  final bool tile;

  const BrandLogo(
    this.brand, {
    super.key,
    required this.icon,
    required this.color,
    this.size = 44,
    this.tile = true,
  });

  /// Beside small text or in a menu.
  const BrandLogo.small(
    this.brand, {
    super.key,
    required this.icon,
    required this.color,
    this.size = 20,
  }) : tile = false;

  @override
  Widget build(BuildContext context) {
    final fallback = tile
        ? Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(size * 0.28),
            ),
            child: Icon(icon, color: color, size: size * 0.5),
          )
        : Icon(icon, color: color, size: size);
    if (brand == null) return fallback;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * (tile ? 0.16 : 0.08)),
        // Always white: the logos are drawn for it, some of them in black.
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(size * 0.28),
          border: tile
              ? Border.all(
                  color: Theme.of(
                    context,
                  ).colorScheme.outline.withValues(alpha: 0.25),
                )
              : null,
        ),
        child: Image.asset(
          'assets/brands/$brand.png',
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => FittedBox(child: Icon(icon, color: color)),
        ),
      ),
    );
  }
}

/// The icon at the start of a text field, which turns into the logo of what is
/// written in it.
class BrandFieldIcon extends StatelessWidget {
  final TextEditingController controller;
  final IconData icon;

  const BrandFieldIcon({
    super.key,
    required this.controller,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.all(12),
      child: BrandLogo.small(
        Brands.named(controller.text),
        icon: icon,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        size: 24,
      ),
    ),
  );
}
