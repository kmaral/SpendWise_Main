import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/investment.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/glass_card.dart' show percent;
import '../../widgets/soft_panel.dart';

/// How a kind of investment looks.
class InvestmentMeta {
  final String label;
  final IconData icon;
  final Color color;

  /// The same colour for the dark card at the top of the page.
  final Color onDark;
  const InvestmentMeta(this.label, this.icon, this.color, this.onDark);

  static const all = <String, InvestmentMeta>{
    'mutual_fund': InvestmentMeta(
      'Mutual Fund',
      Icons.auto_graph,
      Color(0xFF8B5CF6),
      Color(0xFF9887EF),
    ),
    'sip': InvestmentMeta(
      'SIP',
      Icons.repeat,
      Color(0xFF3B82F6),
      Color(0xFF338CED),
    ),
    'stocks': InvestmentMeta(
      'Stocks',
      Icons.show_chart,
      Color(0xFF16A34A),
      Color(0xFF0AAC23),
    ),
    'gold': InvestmentMeta(
      'Gold',
      Icons.workspace_premium,
      Color(0xFFC98A04),
      Color(0xFFD28E05),
    ),
    'silver': InvestmentMeta(
      'Silver',
      Icons.circle_outlined,
      Color(0xFF6B7280),
      _neutral,
    ),
    'fd': InvestmentMeta(
      'Fixed Deposit',
      Icons.lock_clock,
      Color(0xFFE76624),
      Color(0xFFE76624),
    ),
    'rd': InvestmentMeta(
      'Recurring Deposit',
      Icons.savings,
      Color(0xFF14B8A6),
      Color(0xFF00A888),
    ),
    'ppf': InvestmentMeta(
      'PPF',
      Icons.account_balance,
      Color(0xFFDB3F7F),
      Color(0xFFE24D8B),
    ),
    'nps': InvestmentMeta(
      'NPS',
      Icons.elderly,
      Color(0xFFDC4446),
      Color(0xFFEB6263),
    ),
    'bonds': InvestmentMeta(
      'Bonds',
      Icons.receipt_long,
      Color(0xFF857A70),
      _neutral,
    ),
    'crypto': InvestmentMeta(
      'Crypto',
      Icons.currency_bitcoin,
      Color(0xFF64748B),
      _neutral,
    ),
    'other': _other,
  };
  static const _other = InvestmentMeta(
    'Other',
    Icons.folder_open,
    Color(0xFF6B7280),
    _neutral,
  );

  /// For the less common kinds; there are only so many colours that can be
  /// told apart.
  static const _neutral = Color(0xFFA5A1B8);

  /// The order kinds are drawn in next to each other. It keeps colours that
  /// look alike, also to the colour blind, apart.
  static const barOrder = [
    'sip',
    'fd',
    'rd',
    'gold',
    'ppf',
    'stocks',
    'mutual_fund',
    'nps',
    'silver',
    'bonds',
    'crypto',
    'other',
  ];

  static InvestmentMeta of(String type) => all[type] ?? _other;
}

/// What investments are put together by.
enum InvestmentGrouping {
  type,

  /// The bank, broker, exchange, issuer or fund house.
  holder,

  /// The stock, coin or fund itself, however often it was bought.
  name;

  /// The name [i] is grouped under; empty when it isn't filled in.
  String _titleFor(Investment i) => switch (this) {
    type => InvestmentMeta.of(i.type).label,
    holder => holderOf(i),
    name => i.name,
  }.trim();

  /// How to split up [investments] of one kind: by bank or broker as soon as
  /// there is more than one, otherwise by what suits the kind.
  static InvestmentGrouping within(Iterable<Investment> investments) {
    final holders = {for (final i in investments) holderOf(i).toLowerCase()};
    if (holders.length > 1) return holder;
    return investments.every(_hasLots) &&
            (holders.contains('') || investments.every(_isTraded))
        ? name
        : holder;
  }

  static bool _isTraded(Investment i) =>
      i.type == 'stocks' || i.type == 'crypto';

  /// Whether the same one is often bought again and again.
  static bool _hasLots(Investment i) => _isTraded(i) || isFund(i);

  /// Who [i] is held with. A fund without a broker goes by its fund house.
  static String holderOf(Investment i) {
    final held = i.heldWith?.trim() ?? '';
    return held.isEmpty && isFund(i) ? i.fundName?.trim() ?? '' : held;
  }

  static bool isFund(Investment i) =>
      i.type == 'mutual_fund' || i.type == 'sip';
}

class InvestmentGroup {
  /// The same for "HDFC Bank" and "hdfc bank".
  final String key;

  /// Null when what they are grouped by isn't filled in.
  final String? title;
  final InvestmentGrouping by;
  final List<Investment> items = [];

  InvestmentGroup._(this.key, this.title, this.by);

  double get value => items.fold(0, (s, i) => s + i.currentValue);
  double get invested => items.fold(0, (s, i) => s + i.investedAmount);
  double get gain => value - invested;
  double get gainPct => invested > 0 ? gain / invested * 100 : 0;

  String get titleOrMissing {
    if (title != null) return title!;
    final kinds = {for (final i in items) i.type};
    if (kinds.every(Investment.heldWithBank)) return 'No bank added';
    if (kinds.length > 1) return 'No bank or broker added';
    final label = Investment.heldWithLabel(kinds.single);
    return 'No ${label.toLowerCase()} added';
  }

  /// Whether this is one stock or fund on its own, with nothing to fold away.
  bool get isSingle => by == InvestmentGrouping.name && items.length == 1;

  /// Biggest first; those without a name last. Inside a group what was bought
  /// under one name stays together, oldest first.
  static List<InvestmentGroup> of(
    Iterable<Investment> investments,
    InvestmentGrouping by,
  ) {
    final groups = <String, InvestmentGroup>{};
    for (final i in investments) {
      final title = by._titleFor(i), key = title.toLowerCase();
      groups
          .putIfAbsent(
            key,
            () => InvestmentGroup._(key, title.isEmpty ? null : title, by),
          )
          .items
          .add(i);
    }
    for (final g in groups.values) {
      g.items.sort((a, b) {
        final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return byName != 0 ? byName : a.startDate.compareTo(b.startDate);
      });
    }
    return groups.values.toList()..sort((a, b) {
      if ((a.title == null) != (b.title == null)) {
        return a.title == null ? 1 : -1;
      }
      return b.value.compareTo(a.value);
    });
  }
}

/// How long until [maturity], such as "1 yr 2 mo left".
String timeLeft(DateTime maturity, DateTime today) {
  final to = DateTime.utc(maturity.year, maturity.month, maturity.day);
  final from = DateTime.utc(today.year, today.month, today.day);
  final days = to.difference(from).inDays;
  if (days <= 0) return 'Matured';
  final months =
      (to.year - from.year) * 12 +
      to.month -
      from.month -
      (to.day < from.day ? 1 : 0);
  if (months < 1) return '$days day${days == 1 ? '' : 's'} left';
  final years = months ~/ 12, rest = months % 12;
  return [
    if (years > 0) '$years yr',
    if (rest > 0) '$rest mo',
    'left',
  ].join(' ');
}

/// A group that folds away under its name and totals.
class InvestmentGroupCard extends StatelessWidget {
  final InvestmentGroup group;

  /// What everything shown is worth, to say how much of it this is.
  final double total;
  final String currency;
  final bool open;

  /// Whether rows without a heading say what kind they are, because the page
  /// shows several.
  final bool showKind;
  final VoidCallback onToggle;
  final ValueChanged<Investment> onOpen;

  const InvestmentGroupCard({
    super.key,
    required this.group,
    required this.total,
    required this.currency,
    required this.open,
    this.showKind = false,
    required this.onToggle,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final kinds = {for (final i in group.items) i.type};
    final kind = InvestmentMeta.of(group.items.first.type);
    final icon =
        group.by == InvestmentGrouping.holder &&
            (kinds.length > 1 || kinds.every(Investment.heldWithBank))
        ? Icons.account_balance
        : kind.icon;
    final count = group.items.length;

    return FoldingPanel(
      logo: BrandLogo(
        group.by == InvestmentGrouping.holder
            ? Brands.named(group.title)
            : null,
        icon: icon,
        color: kinds.length > 1 ? cs.primary : kind.color,
        size: 42,
      ),
      title: group.titleOrMissing,
      caption:
          '$count holding${count == 1 ? '' : 's'}'
          '${total > 0 && group.value > 0 ? ' · ${percent(group.value / total)}' : ''}',
      amount: _valueAndGain(context, group.value, group.gainPct, currency),
      open: open,
      onToggle: onToggle,
      rows: () => _contents(context),
    );
  }

  List<Widget> _contents(BuildContext context) => switch (group.by) {
    InvestmentGrouping.type => _split(
      context,
      InvestmentGrouping.within(group.items),
    ),
    // All of one kind when the page shows only that kind.
    InvestmentGrouping.holder => _split(context, InvestmentGrouping.type),
    InvestmentGrouping.name => [
      for (final i in group.items) _row(i, isLot: group.items.length > 1),
    ],
  };

  Widget _row(
    Investment i, {
    bool isLot = false,
    bool showHolder = true,
    bool showType = false,
  }) => InvestmentRow(
    investment: i,
    currency: currency,
    isLot: isLot,
    showHolder: showHolder,
    showType: showType,
    onOpen: onOpen,
  );

  /// The rows, under a heading for each bank, broker or kind when there are
  /// several of them.
  List<Widget> _split(BuildContext context, InvestmentGrouping by) {
    final held = group.by == InvestmentGrouping.holder;
    if (by == InvestmentGrouping.name) {
      return _lots(context, group.items, showHolder: true);
    }
    final subs = InvestmentGroup.of(group.items, by);
    final sameKind = by == InvestmentGrouping.type && subs.length == 1;
    final rows = <Widget>[];
    for (final sub in subs) {
      // One bank with one deposit says so in its row.
      final headed =
          subs.length > 1 ||
          (!sameKind && sub.title != null && sub.items.length > 1);
      if (headed) rows.add(_subheader(context, sub));
      rows.addAll(
        _lots(
          context,
          sub.items,
          showHolder: !held && !headed,
          showType: sameKind && showKind,
        ),
      );
    }
    return rows;
  }

  /// [items] with those of one name under a heading of their own, for kinds
  /// that are bought again and again.
  List<Widget> _lots(
    BuildContext context,
    List<Investment> items, {
    required bool showHolder,
    bool showType = false,
  }) {
    if (!items.every(InvestmentGrouping._hasLots)) {
      return [
        for (final i in items)
          _row(i, showHolder: showHolder, showType: showType),
      ];
    }
    return [
      for (final lots in InvestmentGroup.of(
        items,
        InvestmentGrouping.name,
      )) ...[
        if (lots.items.length > 1) _subheader(context, lots),
        for (final i in lots.items)
          _row(
            i,
            isLot: lots.items.length > 1,
            showHolder: showHolder,
            showType: showType,
          ),
      ],
    ];
  }

  Widget _subheader(BuildContext context, InvestmentGroup sub) {
    final cs = Theme.of(context).colorScheme;
    // Purchases of one stock sit a step below its broker.
    final isLots = sub.by == InvestmentGrouping.name;
    final style = TextStyle(
      fontWeight: isLots ? FontWeight.w600 : FontWeight.w700,
      fontSize: 12.5,
      color: cs.onSurface.withValues(alpha: isLots ? 0.75 : 1),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, isLots ? 6 : 12, 16, 4),
      child: Row(
        children: [
          if (!isLots) ...[
            BrandLogo.small(
              sub.by == InvestmentGrouping.holder
                  ? Brands.named(sub.title)
                  : null,
              icon: sub.by == InvestmentGrouping.type
                  ? InvestmentMeta.of(sub.items.first.type).icon
                  : Icons.account_balance,
              color: cs.primary,
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              '${sub.titleOrMissing} (${sub.items.length})',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          const SizedBox(width: 8),
          Text(formatMoney(sub.value, currency, decimals: 0), style: style),
        ],
      ),
    );
  }
}

Widget _valueAndGain(
  BuildContext context,
  double value,
  double pct,
  String currency,
) => AmountAndNote(
  formatMoney(value, currency, decimals: 0),
  note: '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%',
  noteColor: pct >= 0 ? AppColors.income(context) : AppColors.expense(context),
);

/// One investment in short. Tapping it shows the rest.
class InvestmentRow extends StatelessWidget {
  final Investment investment;
  final String currency;

  /// Whether it is one of several purchases listed under its name. They are
  /// told apart by when they were bought.
  final bool isLot;
  final bool showHolder;
  final bool showType;
  final ValueChanged<Investment> onOpen;

  const InvestmentRow({
    super.key,
    required this.investment,
    required this.currency,
    required this.onOpen,
    this.isLot = false,
    this.showHolder = true,
    this.showType = false,
  });

  /// The one thing worth knowing at a glance: how long it still runs, or what
  /// goes into it each month.
  String? get _fact {
    final i = investment;
    if (i.maturityDate case final maturity?) {
      return timeLeft(maturity, DateTime.now());
    }
    if ((i.type == 'sip' || i.type == 'rd') && (i.sipAmount ?? 0) > 0) {
      return '${formatMoney(i.sipAmount!, currency, decimals: 0)} a month'
          '${i.type == 'sip' && !i.isSipActive ? ' · Paused' : ''}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final i = investment;
    final date = DateFormat('dd MMM yyyy').format(i.startDate);
    final holder = InvestmentGrouping.holderOf(i);
    final maturity = i.maturityDate;
    final fact = _fact;
    final matured = maturity != null && fact == 'Matured';
    // Where the heading above doesn't already show it.
    final brand = showHolder ? Brands.named(holder) : null;
    return SoftRow(
      logo: brand == null
          ? null
          : BrandLogo(
              brand,
              icon: Icons.account_balance,
              color: Theme.of(context).colorScheme.primary,
              size: 34,
            ),
      title: isLot ? 'Bought $date' : i.name,
      caption: [
        if (showType) InvestmentMeta.of(i.type).label,
        if (showHolder && holder.isNotEmpty) holder,
        if (fact != null && !matured) fact else if (!isLot && !matured) date,
      ].join(' · '),
      alert: matured ? 'Matured' : null,
      alertColor: AppColors.warning(context),
      progress: maturity == null || matured
          ? null
          : DateTime.now().difference(i.startDate).inHours /
                max(1, maturity.difference(i.startDate).inHours),
      progressColor: InvestmentMeta.of(i.type).color,
      amount: _valueAndGain(context, i.currentValue, i.gainLossPct, currency),
      onTap: () => onOpen(i),
    );
  }

  static String ordinal(int n) {
    if (n >= 11 && n <= 13) return '${n}th';
    return switch (n % 10) {
      1 => '${n}st',
      2 => '${n}nd',
      3 => '${n}rd',
      _ => '${n}th',
    };
  }
}
