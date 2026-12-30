import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/repeats.dart';
import '../../utils/save_once.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/notice_banner.dart';
import '../../widgets/online_store.dart';
import '../../widgets/soft_panel.dart';
import 'transaction_details.dart';
import 'transactions_screens.dart';

/// "2 repeating transactions to add". Hidden while none is waiting.
class RepeatsBanner extends StatelessWidget {
  final String currency;
  final EdgeInsets margin;

  const RepeatsBanner({
    super.key,
    required this.currency,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Repeats.all,
    builder: (context, _, _) {
      final waiting = Repeats.waiting(DateTime.now());
      if (waiting.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: margin,
        child: NoticeBanner(
          icon: Icons.event_repeat,
          text: waiting.length == 1
              ? '${waiting.single.template.title} is due. Add it?'
              : '${waiting.length} repeating transactions to add',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => RepeatingScreen(currency: currency),
            ),
          ),
        ),
      );
    },
  );
}

enum _RepeatAction { edit, skip, pause, resume, delete }

/// The transactions that come back: what is due, what comes next.
class RepeatingScreen extends StatefulWidget {
  final String currency;

  const RepeatingScreen({super.key, required this.currency});

  @override
  State<RepeatingScreen> createState() => _RepeatingScreenState();
}

class _RepeatingScreenState extends State<RepeatingScreen> with SaveOnce {
  List<Category> _categories = [];
  MoneySources _sources = const MoneySources(
    accounts: [],
    cards: [],
    loans: [],
    methods: [],
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (categories, accounts, cards, loans, methods) = await (
      DataManager.getCategories(),
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
      DataManager.getPaymentMethods(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _categories = categories;
      _sources = MoneySources(
        accounts: accounts,
        cards: cards,
        loans: loans,
        methods: methods,
      );
    });
  }

  Future<void> _edit([Repeat? repeat]) => Navigator.push<Object?>(
    context,
    MaterialPageRoute<Object?>(
      builder: (_) => AddTransactionScreen(
        categories: _categories,
        currency: widget.currency,
        repeat: repeat,
        repeatOnly: true,
      ),
    ),
  );

  Future<void> _open(Repeat r) async {
    final t = r.template;
    final transfer = t.type == 'transfer';
    final action = await DetailsSheet<_RepeatAction>(
      kind: 'Repeating',
      logo: TransactionLogo(t, category: categoryOf(t, _categories), size: 48),
      title: t.title,
      subtitle: r.every.label,
      amount: signedAmount(t, widget.currency),
      amountColor: amountColor(context, t),
      facts: [
        ('Next', r.paused ? 'Paused' : _day(r.next)),
        ('Added', r.auto ? 'By itself' : 'After asking you'),
        ('Category', t.category),
        (transfer ? 'From' : 'Account', _sources.of(t.accountId)?.name),
        if (transfer) ('To', _sources.of(t.toAccountId)?.name),
        ('Payment method', _sources.methodOf(t)?.name),
        ('Notes', t.notes),
      ],
      actions: [
        const (
          value: _RepeatAction.edit,
          label: 'Edit',
          icon: Icons.edit_outlined,
          danger: false,
        ),
        if (r.paused)
          const (
            value: _RepeatAction.resume,
            label: 'Resume',
            icon: Icons.play_arrow_outlined,
            danger: false,
          )
        else ...const [
          (
            value: _RepeatAction.skip,
            label: 'Skip next',
            icon: Icons.skip_next_outlined,
            danger: false,
          ),
          (
            value: _RepeatAction.pause,
            label: 'Pause',
            icon: Icons.pause,
            danger: false,
          ),
        ],
        const (
          value: _RepeatAction.delete,
          label: 'Stop',
          icon: Icons.delete_outline,
          danger: true,
        ),
      ],
    ).show(context);
    if (action == null || !mounted) return;
    switch (action) {
      case _RepeatAction.edit:
        await _edit(r);
      case _RepeatAction.skip:
        await saveOnce(() => Repeats.skip(r));
      case _RepeatAction.pause:
        await saveOnce(() => Repeats.save(r.copyWith(paused: true)));
      case _RepeatAction.resume:
        await saveOnce(
          () =>
              Repeats.save(r.fromToday(DateTime.now()).copyWith(paused: false)),
        );
      case _RepeatAction.delete:
        await saveOnce(() => Repeats.remove(r));
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '"${t.title}" no longer repeats. What was added stays.',
              ),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => Repeats.save(r),
              ),
            ),
          );
    }
  }

  static String _day(DateTime date) {
    final days = DateUtils.dateOnly(
      date,
    ).difference(DateUtils.dateOnly(DateTime.now())).inDays;
    return switch (days) {
      0 => 'Today',
      1 => 'Tomorrow',
      // The year only where it could be taken for another.
      _ => DateFormat(days < 300 ? 'd MMM' : 'd MMM yyyy').format(date),
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const LogoTitle('Repeating'),
      flexibleSpace: Container(
        decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
      ),
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _edit,
      icon: const Icon(Icons.add),
      label: const Text('Add'),
    ),
    body: ValueListenableBuilder(
      valueListenable: Repeats.all,
      builder: (context, all, _) {
        final waiting = Repeats.waiting(DateTime.now());
        final coming = [
          for (final r in all)
            if (!r.paused && !waiting.contains(r)) r,
        ];
        final paused = all.where((r) => r.paused).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            if (all.isEmpty)
              const EmptyState(
                icon: Icons.event_repeat,
                title: 'Nothing repeats yet',
                subtitle:
                    'Add the rent, a SIP or a subscription once, and it is '
                    'added again when it is due',
              )
            else
              _summary(all, coming),
            if (waiting.isNotEmpty) ...[
              const ListTitle('To add'),
              for (final r in waiting) _waitingCard(r),
              const SizedBox(height: 8),
            ],
            if (coming.isNotEmpty) ...[
              const ListTitle('Coming up'),
              _panel(coming),
            ],
            if (paused.isNotEmpty) ...[
              const ListTitle('Paused'),
              _panel(paused),
            ],
          ],
        );
      },
    ),
  );

  Widget _summary(List<Repeat> all, List<Repeat> coming) {
    double monthly(String type) => all
        .where((r) => !r.paused && r.template.type == type)
        .fold(0, (sum, r) => sum + r.template.amount * r.every.perMonth);
    final next = coming.firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: GlassCard(
        label: 'Going out each month',
        count: '${all.length} repeating',
        amount: formatMoney(monthly('expense'), widget.currency, decimals: 0),
        stats: [
          (
            'Coming in',
            formatMoney(monthly('income'), widget.currency, decimals: 0),
            AppColors.incomeDark,
          ),
          if (next != null)
            ('Next: ${next.template.title}', _day(next.next), null),
        ],
      ),
    );
  }

  Widget _logo(Repeat r) => TransactionLogo(
    r.template,
    category: categoryOf(r.template, _categories),
  );

  Widget _panel(List<Repeat> list) => SoftPanel(
    margin: const EdgeInsets.only(bottom: 18),
    child: Column(
      children: [
        for (final r in list)
          SoftRow(
            logo: _logo(r),
            title: r.template.title,
            caption: r.paused
                ? r.every.label
                : '${r.every.label} · next ${_day(r.next)}',
            amount: AmountAndNote(
              signedAmount(r.template, widget.currency),
              amountColor: amountColor(context, r.template),
              note: r.auto ? null : 'Asks first',
            ),
            onTap: () => _open(r),
          ),
      ],
    ),
  );

  Widget _waitingCard(Repeat r) => SoftPanel(
    child: Column(
      children: [
        SoftRow(
          logo: _logo(r),
          title: r.template.title,
          caption: 'Due ${DateFormat('EEE, d MMM').format(r.next)}',
          amount: AmountAndNote(
            signedAmount(r.template, widget.currency),
            amountColor: amountColor(context, r.template),
          ),
          onTap: () => _open(r),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => saveOnce(() => Repeats.skip(r)),
                  child: const Text('Skip'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => saveOnce(() => Repeats.add(r)),
                  child: const Text('Add'),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
