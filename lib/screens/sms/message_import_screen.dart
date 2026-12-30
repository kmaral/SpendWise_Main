import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';

import '../../services/message_import_service.dart';
import '../../services/sms_auto_sync.dart';
import '../../services/sms_reader_service.dart';
import '../../services/transaction_message_parser.dart';
import '../../theme/app_colors.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/online_store.dart';
import '../../utils/money_format.dart';
import '../../utils/online_orders.dart';
import '../../utils/period.dart';
import '../../utils/uncategorized.dart';
import '../../widgets/month_year_picker.dart';
import '../../widgets/needs_category_banner.dart';
import '../categories/category_picker_sheet.dart';
import '../categories/uncategorized_screen.dart';
import '../settings/message_import_settings_card.dart' show syncedWhen;

/// Finds transactions in SMS and adds the ones the user confirms.
/// Nothing is saved until they tap "Add".
class MessageImportScreen extends StatefulWidget {
  final String currency;

  const MessageImportScreen({super.key, required this.currency});

  @override
  State<MessageImportScreen> createState() => _MessageImportScreenState();
}

class _MessageImportScreenState extends State<MessageImportScreen>
    with WidgetsBindingObserver {
  /// The month being imported, unless the user picked [_dates] instead.
  Period _month = Period.current(PeriodUnit.month);
  DateTimeRange? _dates;
  bool _scanning = true;
  bool _saving = false;
  bool _openedSettings = false;
  int _scanId = 0;

  bool _smsReady = false;

  String? _smsError;

  /// Up to when, and from when, the SMS on show were read.
  DateTime _scannedAt = DateTime.now();
  DateTime? _scannedFrom;

  List<ImportCandidate> _candidates = [];

  /// Those most likely in the app already are kept out of the way.
  bool _showAdded = false;
  List<ImportCandidate> get _new => [
    for (final c in _candidates)
      if (!c.possibleDuplicate) c,
  ];
  List<ImportCandidate> get _probablyAdded => [
    for (final c in _candidates)
      if (c.possibleDuplicate) c,
  ];
  final Set<ImportCandidate> _selected = {};
  List<Category> _categories = [];
  List<Account> _accounts = [];
  List<CreditCard> _cards = [];

  /// Saved transactions still waiting for a category.
  int _needCategory = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the system settings, where SMS may now be allowed.
    if (state == AppLifecycleState.resumed && _openedSettings) {
      _openedSettings = false;
      _scan();
    }
  }

  Future<void> _start() async {
    // Ask for SMS access if it's missing, unless SMS was switched off.
    final sms = await MessageImportSettings.smsEnabled();
    if (SmsReaderService.isSupported &&
        sms != false &&
        !await SmsReaderService.hasPermission()) {
      // Scanning saves the choice if it was given.
      await SmsReaderService.requestPermission();
    }
    await _scan();
  }

  /// "this month", "in November 2026" or "from 1 Jan 2026 to 31 Mar 2026".
  String get _rangeText {
    final dates = _dates;
    if (dates == null) return _month.inWords;
    final format = DateFormat('d MMM yyyy');
    return 'from ${format.format(dates.start)} to ${format.format(dates.end)}';
  }

  static DateTime get _firstDate => DateTime(DateTime.now().year - 5);

  void _showMonth(Period month) {
    _dates = null;
    _month = month;
    _scan();
  }

  Future<void> _pickMonth() async {
    final picked = await showMonthYearPicker(
      context,
      initialDate: _month.start,
      firstDate: _firstDate,
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) {
      _showMonth(Period(PeriodUnit.month, picked));
    }
  }

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final dates = await showDateRangePicker(
      context: context,
      firstDate: _firstDate,
      lastDate: now,
      initialDateRange: _dates,
      helpText: 'Find transactions between',
      saveText: 'Find',
    );
    if (dates == null || !mounted) return;
    _dates = dates;
    await _scan();
  }

  Widget _buildRangePicker(ColorScheme cs) {
    final dates = _dates;
    final short = DateFormat('d MMM yy');
    return Column(
      children: [
        if (dates == null)
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                icon: const Icon(Icons.chevron_left),
                onPressed: _saving || !_month.start.isAfter(_firstDate)
                    ? null
                    : () => _showMonth(_month.previous),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: _saving ? null : _pickMonth,
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.expand_more, size: 20),
                  label: Text(
                    _month.label,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: cs.onSurface,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                icon: const Icon(Icons.chevron_right),
                onPressed: _saving || _month.isCurrent
                    ? null
                    : () => _showMonth(_month.next),
              ),
            ],
          ),
        dates == null
            ? TextButton.icon(
                onPressed: _saving ? null : _pickDates,
                icon: const Icon(Icons.date_range, size: 18),
                label: const Text('More than a month? Choose dates'),
              )
            : InputChip(
                avatar: const Icon(Icons.date_range, size: 18),
                label: Text(
                  '${short.format(dates.start)} – ${short.format(dates.end)}',
                ),
                onPressed: _saving ? null : _pickDates,
                deleteButtonTooltipMessage: 'Back to one month',
                onDeleted: _saving ? null : () => _showMonth(_month),
              ),
      ],
    );
  }

  Future<void> _countNeedCategory() async {
    try {
      final all = await DataManager.getTransactions();
      if (mounted) {
        setState(() => _needCategory = all.where(needsCategory).length);
      }
    } catch (_) {
      // Only a reminder; the Transactions page shows it too.
    }
  }

  Future<void> _chooseCategories() async {
    // The snackbar can outlive this page.
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UncategorizedScreen(currency: widget.currency),
      ),
    );
    if (mounted) await _refreshCategories();
  }

  /// After sorting, new categories may exist for the remaining messages.
  Future<void> _refreshCategories() async {
    await _countNeedCategory();
    try {
      final categories = await DataManager.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        for (final c in _candidates.where((c) => c.lacksCategory)) {
          c.category = MessageImportService.findCategory(
            categories,
            c.suggestedCategory,
            c.type,
          )?.name;
        }
      });
    } catch (_) {
      // Keep the categories already loaded.
    }
  }

  Future<void> _scan() async {
    final scanId = ++_scanId;
    if (!mounted) return;
    _countNeedCategory();
    setState(() {
      _scanning = true;
      _smsError = null;
    });

    final smsReady = await MessageImportSettings.refreshSms();

    final dates = _dates;
    final scannedAt = DateTime.now();
    final from = dates?.start ?? _month.start;
    // The last chosen day counts in full.
    final to = dates == null
        ? _month.end
        : DateTime(dates.end.year, dates.end.month, dates.end.day + 1);

    Future<List<ParsedMessage>> readSms() async {
      if (!smsReady) return const [];
      try {
        return await SmsReaderService.read(from: from, to: to);
      } catch (e) {
        _smsError = "Couldn't read SMS";
        return const [];
      }
    }

    try {
      final sms = await readSms();
      final (candidates, categories, accounts, cards) = await (
        MessageImportService.buildCandidates(sms),
        DataManager.getCategories(),
        DataManager.getAccounts(),
        DataManager.getCreditCards(),
      ).wait;
      if (!mounted || scanId != _scanId) return;
      setState(() {
        _smsReady = smsReady;

        _scannedAt = scannedAt;
        _scannedFrom = smsReady && _smsError == null && to.isAfter(scannedAt)
            ? from
            : null;
        _candidates = candidates;
        _categories = categories;
        _accounts = accounts;
        _cards = cards;
        _selected.clear();
      });
      await _markSynced();
    } catch (e) {
      if (mounted && scanId == _scanId) {
        _showMessage("Couldn't load your transactions. Please try again.");
      }
    } finally {
      if (mounted && scanId == _scanId) setState(() => _scanning = false);
    }
  }

  /// With nothing new left up to now, the daily sync needn't look again.
  Future<void> _markSynced() async {
    final from = _scannedFrom;
    if (from == null || _new.isNotEmpty) return;
    await SmsAutoSync.markSynced(from: from, now: _scannedAt);
  }

  void _showMessage(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _allowSms() async {
    final access = await MessageImportSettings.allowSms();
    if (!mounted) return;
    if (access == SmsAccess.granted) {
      await _scan();
    } else if (access == SmsAccess.permanentlyDenied) {
      _openedSettings = true;
      await openAppSettings();
    }
  }

  Future<void> _ignore(ImportCandidate c) async {
    final index = _candidates.indexOf(c);
    setState(() {
      _candidates.remove(c);
      _selected.remove(c);
    });
    await MessageImportService.ignore(c);
    if (!mounted) return;
    _showMessage(
      "Ignored. It won't be shown again.",
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await MessageImportService.undoIgnore(c);
          if (!mounted || _candidates.contains(c)) return;
          setState(
            () => _candidates.insert(index.clamp(0, _candidates.length), c),
          );
        },
      ),
    );
  }

  /// Candidates that should get the same answer as [c] when its category is
  /// missing: same suggested category or, failing that, same description.
  List<ImportCandidate> _sameCategoryQuestion(ImportCandidate c) {
    String key(ImportCandidate x) => x.suggestedCategory != null
        ? 's|${x.type}|${x.suggestedCategory!.toLowerCase()}'
        : 'd|${x.type}|${x.description.toLowerCase()}';
    return _candidates
        .where((x) => x == c || (x.category == null && key(x) == key(c)))
        .toList();
  }

  /// Optional: anything left without a category can be sorted after importing.
  Future<void> _askCategory(ImportCandidate c) async {
    final group = c.category == null ? _sameCategoryQuestion(c) : [c];
    final missing = c.category == null ? c.suggestedCategory : null;
    final choice = await showCategoryPicker(
      context,
      type: c.type,
      categories: _categories.where((x) => x.isFor(c.type)).toList(),
      missing: missing,
      selected: c.category,
      currency: widget.currency,
      tags: c.tags,
      onCreated: (created) {
        if (mounted) setState(() => _categories.add(created));
      },
      transactions: [
        for (final x in [c, ...group.where((x) => x != c)])
          PickerTransaction(
            name: x.description,
            amount: x.amount,
            date: x.message.date,
            account: _accountName(x.accountId),
            message: x.message.snippet,
          ),
      ],
    );
    if (choice == null || !mounted) return;
    setState(() {
      for (final x in group) {
        x.category = choice.category.name;
        x.tags = [...choice.tags];
      }
    });
  }

  /// Goes back to what the messages said on their own.
  void _notATransfer(ImportCandidate c) {
    final at = _candidates.indexOf(c);
    if (at < 0) return;
    setState(() {
      _selected.remove(c);
      _candidates.replaceRange(at, at + 1, c.halves);
    });
  }

  Future<void> _edit(ImportCandidate c) async {
    final before = c.accountsByLast4;
    final oldType = c.type;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _EditSheet(
          candidate: c,
          currency: widget.currency,
          accounts: _accounts,
          cards: _cards,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    final changed = {
      for (final MapEntry(key: last4, value: id) in c.accountsByLast4.entries)
        if (before[last4] != id) last4: id,
    };
    setState(() {
      if (c.type != oldType) {
        // Income and expense have separate categories.
        c.category = MessageImportService.findCategory(
          _categories,
          c.category,
          c.type,
        )?.name;
      }
      for (final MapEntry(key: last4, value: id) in changed.entries) {
        for (final x in _candidates.where((x) => x != c)) {
          x.useAccount(last4, id);
        }
      }
    });
    for (final MapEntry(key: last4, value: id) in changed.entries) {
      await MessageImportService.rememberAccount(last4, id);
    }
  }

  Future<void> _addSelected() async {
    final chosen = _candidates.where(_selected.contains).toList();
    setState(() => _saving = true);
    try {
      if (DataManager.usesFirebase) {
        final network = await Connectivity().checkConnectivity();
        if (network.every((n) => n == ConnectivityResult.none)) {
          if (mounted) {
            _showMessage("You're offline. Connect and try again.");
          }
          return;
        }
      }
      final result = await MessageImportService.addConfirmed(chosen);
      if (!mounted) return;
      setState(() {
        _candidates.removeWhere(chosen.contains);
        _selected.clear();
      });
      await _markSynced();
      await _countNeedCategory();
      if (!mounted) return;
      final unsorted = result.added == 0
          ? 0
          : chosen.where((c) => c.lacksCategory).length;
      final added =
          'Added ${result.added} transaction${result.added == 1 ? '' : 's'}';
      _showMessage(
        result.balancesUpdated
            ? unsorted == 0
                  ? added
                  : '$added. $unsorted still need${unsorted == 1 ? 's' : ''} '
                        'a category.'
            : "$added, but account balances couldn't be updated. "
                  'Please check them.',
        action: unsorted == 0
            ? null
            : SnackBarAction(label: 'Choose', onPressed: _chooseCategories),
      );
    } catch (e) {
      if (mounted) {
        _showMessage("Couldn't add the transactions. Please try again.");
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fresh = _new, added = _probablyAdded;
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Import transactions'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            sliver: SliverList.list(
              children: [
                _buildRangePicker(cs),
                const SizedBox(height: 8),
                _buildSmsTile(),
                NeedsCategoryBanner(
                  count: _needCategory,
                  currency: widget.currency,
                  margin: const EdgeInsets.only(top: 8),
                  onDone: _refreshCategories,
                ),
              ],
            ),
          ),
          if (_scanning)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (fresh.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  icon: _smsReady
                      ? Icons.check_circle_outline
                      : Icons.sms_outlined,
                  title: _smsReady ? 'All synced' : 'Allow SMS',
                  subtitle: _smsReady
                      ? 'No new transactions $_rangeText'
                      : 'Bank alerts are read on this phone. New ones are '
                            'added once a day.',
                ),
              )
            else ...[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                sliver: SliverToBoxAdapter(child: _summary(fresh)),
              ),
              SliverToBoxAdapter(child: _buildListHeader(cs, fresh)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverList.builder(
                  itemCount: fresh.length,
                  itemBuilder: (_, i) => _buildCandidate(fresh[i]),
                ),
              ),
            ],
            if (added.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(
                    'Probably already added (${added.length})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Same amount and day as one you have',
                    style: TextStyle(fontSize: 12),
                  ),
                  trailing: Icon(
                    _showAdded ? Icons.expand_less : Icons.expand_more,
                  ),
                  onTap: () => setState(() {
                    _showAdded = !_showAdded;
                    // Nothing gets added that isn't on show.
                    if (!_showAdded) _selected.removeAll(added);
                  }),
                ),
              ),
              if (_showAdded)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  sliver: SliverList.builder(
                    itemCount: added.length,
                    itemBuilder: (_, i) => _buildCandidate(added[i]),
                  ),
                ),
            ],
          ],
        ],
      ),
      bottomNavigationBar:
          _scanning || (fresh.isEmpty && (added.isEmpty || !_showAdded))
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_selected.any((c) => c.lacksCategory))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '${_selected.where((c) => c.lacksCategory).length}'
                          ' without a category. You can choose it later.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      ),
                    FilledButton.icon(
                      onPressed: _selected.isEmpty || _saving
                          ? null
                          : _addSelected,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      label: Text(
                        _selected.isEmpty
                            ? 'Select transactions to add'
                            : 'Add ${_selected.length} transaction${_selected.length == 1 ? '' : 's'}',
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  /// What the new messages come to.
  Widget _summary(List<ImportCandidate> fresh) {
    double sum(String type) =>
        fresh.where((c) => c.type == type).fold(0.0, (s, c) => s + c.amount);
    return GlassCard(
      label: 'Found in SMS',
      amount: '${fresh.length} new',
      stats: [
        (
          'Money in',
          formatMoney(sum('income'), widget.currency, decimals: 0),
          AppColors.incomeDark,
        ),
        (
          'Money out',
          formatMoney(sum('expense'), widget.currency, decimals: 0),
          AppColors.expenseDark,
        ),
      ],
    );
  }

  /// The store it is from, or else the bank or card it was paid with.
  Widget _logoOf(ImportCandidate c) {
    final store = c.isTransfer ? null : OnlineStores.inText(c.description);
    if (store != null) return StoreLogo(store, size: 36);
    final income = c.type == 'income';
    return BrandLogo(
      Brands.ofAccountId(
        c.accountId ?? c.toAccountId,
        accounts: _accounts,
        cards: _cards,
        loans: const [],
      ),
      icon: c.isTransfer
          ? Icons.swap_horiz
          : income
          ? Icons.south_west
          : Icons.north_east,
      color: income
          ? AppColors.income(context)
          : Theme.of(context).colorScheme.primary,
      size: 36,
    );
  }

  Widget _buildSmsTile() {
    if (!SmsReaderService.isSupported) {
      return const _SourceTile(
        icon: Icons.sms_outlined,
        title: 'SMS',
        status: 'Only available on Android',
      );
    }
    return _SourceTile(
      icon: Icons.sms_outlined,
      title: 'SMS',
      status:
          _smsError ??
          (_scanning
              ? 'Checking…'
              : _smsReady
              ? _syncStatus
              : 'Permission needed to read bank SMS'),
      isError: _smsError != null,
      actionLabel: _scanning || _smsReady ? null : 'Allow',
      onAction: _allowSms,
    );
  }

  String get _syncStatus {
    final count = _new.length, last = SmsAutoSync.state.value.last;
    return [
      count == 0 ? 'Up to date $_rangeText' : '$count new $_rangeText',
      if (last != null) 'Last sync ${syncedWhen(last)}',
    ].join(' · ');
  }

  Widget _buildListHeader(ColorScheme cs, List<ImportCandidate> fresh) {
    final all = _selected.containsAll(fresh);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'New transactions (${fresh.length})',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: cs.onSurface,
              ),
            ),
          ),
          TextButton(
            onPressed: _saving
                ? null
                : () => setState(() {
                    if (all) {
                      _selected.clear();
                    } else {
                      _selected.addAll(fresh);
                    }
                  }),
            child: Text(all ? 'Clear' : 'Select all'),
          ),
        ],
      ),
    );
  }

  String? _accountName(String? id) => id == null
      ? null
      : _accounts.where((a) => a.id == id).firstOrNull?.name ??
            _cards.where((c) => 'card_${c.id}' == id).firstOrNull?.name;

  Widget _buildCandidate(ImportCandidate c) {
    final cs = Theme.of(context).colorScheme;
    final selected = _selected.contains(c);
    final income = c.type == 'income';
    final muted = cs.onSurface.withValues(alpha: 0.6);
    final account = c.isTransfer
        ? '${_accountName(c.accountId) ?? 'Another account'}'
              ' → ${_accountName(c.toAccountId) ?? 'another account'}'
        : _accountName(c.accountId) ??
              (c.message.last4 != null
                  ? 'A/C ••${c.message.last4}'
                  : 'No account');
    final saved = c.replaces;
    final warning = c.possibleDuplicate
        ? 'You may have already added this'
        : c.isTransfer
        ? c.halves.isEmpty
              ? null
              : saved != null
              ? 'Looks like the other half of "${saved.title}", which you '
                    'have already. They become one transfer.'
              : c.sure
              ? 'Two messages about one transfer'
              : c.halves.length == 1
              ? 'Card bill payment. It lowers what you owe on the card. Edit '
                    'to choose where it was paid from.'
              : 'Looks like a move between your own accounts'
        : c.message.looksLikeCardPayment
        ? 'Looks like a card bill payment. Adding it counts as income.'
        : null;

    return Card(
      key: ValueKey(c.message.id),
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: selected
          ? Color.alphaBlend(
              cs.primary.withValues(alpha: 0.1),
              cs.surfaceContainerHighest,
            )
          : cs.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: selected ? cs.primary : Colors.transparent),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: _saving
            ? null
            : () => setState(
                () => selected ? _selected.remove(c) : _selected.add(c),
              ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(
                value: selected,
                onChanged: _saving
                    ? null
                    : (_) => setState(
                        () => selected ? _selected.remove(c) : _selected.add(c),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 12),
                child: _logoOf(c),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${c.isTransfer
                              ? ''
                              : income
                              ? '+'
                              : '-'}${formatMoney(c.amount, widget.currency)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: income ? AppColors.income(context) : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${DateFormat('dd MMM, hh:mm a').format(c.message.date)}'
                      ' · $account',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                    if (warning != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        warning,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: c.sure && !c.possibleDuplicate
                              ? muted
                              : AppColors.warning(context),
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: c.isTransfer
                                ? c.halves.isEmpty
                                      ? const SizedBox.shrink()
                                      : ActionChip(
                                          visualDensity: VisualDensity.compact,
                                          avatar: Icon(
                                            Icons.call_split,
                                            size: 16,
                                            color: cs.primary,
                                          ),
                                          label: const Text('Not a transfer'),
                                          onPressed: _saving
                                              ? null
                                              : () => _notATransfer(c),
                                        )
                                : ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    avatar: Icon(
                                      Icons.sell_outlined,
                                      size: 16,
                                      color: c.category == null
                                          ? muted
                                          : cs.primary,
                                    ),
                                    label: Text(
                                      c.category == null
                                          ? 'Category later'
                                          : [
                                              c.category!,
                                              ...c.tags,
                                            ].join(' · '),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onPressed: _saving
                                        ? null
                                        : () => _askCategory(c),
                                  ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: _saving ? null : () => _edit(c),
                        ),
                        IconButton(
                          tooltip: 'Ignore',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: _saving ? null : () => _ignore(c),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String status;
  final bool isError;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _SourceTile({
    required this.icon,
    required this.title,
    required this.status,
    this.isError = false,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      tileColor: cs.surfaceContainerHighest,
      leading: BrandLogo(null, icon: icon, color: cs.primary, size: 40),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        status,
        style: TextStyle(fontSize: 12, color: isError ? cs.error : null),
      ),
      trailing: actionLabel == null
          ? null
          : FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
    );
  }
}

class _EditSheet extends StatefulWidget {
  final ImportCandidate candidate;
  final String currency;
  final List<Account> accounts;
  final List<CreditCard> cards;

  const _EditSheet({
    required this.candidate,
    required this.currency,
    required this.accounts,
    required this.cards,
  });

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _description = TextEditingController(
    text: widget.candidate.description,
  );
  late final _amount = TextEditingController(
    text: widget.candidate.amount.toStringAsFixed(2),
  );
  late String _type = widget.candidate.type;
  late String? _accountId = widget.candidate.accountId;
  late String? _toAccountId = widget.candidate.toAccountId;

  /// Whether the message is about money coming in, so its account is where a
  /// transfer goes.
  late final bool _moneyIn = widget.candidate.message.type == 'income';

  void _setType(String type) {
    if (type == _type) return;
    final was = _type;
    setState(() {
      _type = type;
      if (_moneyIn && type == 'transfer') {
        _toAccountId = _accountId;
        _accountId = null;
      } else if (_moneyIn && was == 'transfer') {
        _accountId = _toAccountId;
        _toAccountId = null;
      }
    });
  }

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    widget.candidate
      ..description = _description.text.trim()
      ..amount = double.parse(_amount.text)
      ..type = _type
      ..accountId = _accountId
      ..toAccountId = _type == 'transfer' ? _toAccountId : null;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final last4 = widget.candidate.message.last4;
    final remembered = last4 == null
        ? 'Its balance is updated when you add this'
        : 'Remembered for messages about ••$last4';
    return AppBottomSheetShell(
      title: 'Edit transaction',
      footer: FilledButton(
        onPressed: _save,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        child: const Text('Done'),
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // One that was put together goes back to its messages instead.
              if (widget.candidate.halves.isEmpty) ...[
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'expense', label: Text('Expense')),
                    ButtonSegment(value: 'income', label: Text('Income')),
                    ButtonSegment(value: 'transfer', label: Text('Transfer')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (v) => _setType(v.first),
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount',
                  prefixText: widget.currency,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0
                    ? 'Enter an amount'
                    : null,
              ),
              const SizedBox(height: 16),
              if (_type == 'transfer') ...[
                _accountField(
                  'From',
                  _accountId,
                  (v) => setState(() => _accountId = v),
                  helper: _moneyIn ? null : remembered,
                ),
                const SizedBox(height: 16),
                _accountField(
                  'To',
                  _toAccountId,
                  (v) => setState(() => _toAccountId = v),
                  helper: _moneyIn ? remembered : null,
                  validator: (v) => v == null && _accountId == null
                      ? 'Choose at least one account'
                      : v != null && v == _accountId
                      ? 'Choose another account than the one it came from'
                      : null,
                ),
              ] else
                _accountField(
                  'Account or card',
                  _accountId,
                  (v) => _accountId = v,
                  helper: remembered,
                ),
              const SizedBox(height: 16),
              Text(
                'From ${widget.candidate.message.sender}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                widget.candidate.message.snippet,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountField(
    String label,
    String? value,
    ValueChanged<String?> onChanged, {
    String? helper,
    String? Function(String?)? validator,
  }) => DropdownButtonFormField<String?>(
    // The two of a transfer can trade places.
    key: ValueKey('$_type $label'),
    initialValue: value,
    isExpanded: true,
    validator: validator,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      border: const OutlineInputBorder(),
    ),
    items: [
      DropdownMenuItem(
        child: Text(_type == 'transfer' ? 'Another account' : 'No account'),
      ),
      for (final a in widget.accounts)
        DropdownMenuItem(
          value: a.id,
          child: Row(
            children: [
              BrandLogo.small(
                Brands.ofAccount(a),
                icon: a.icon,
                color: a.color,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(a.name, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      for (final c in widget.cards)
        DropdownMenuItem(
          value: 'card_${c.id}',
          child: Row(
            children: [
              BrandLogo.small(
                Brands.ofCard(c),
                icon: Icons.credit_card,
                color: const Color(0xFF9C27B0),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${c.name} (credit card)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
    ],
    onChanged: onChanged,
  );
}
