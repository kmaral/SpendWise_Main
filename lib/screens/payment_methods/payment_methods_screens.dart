import 'dart:async';
import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/bank_field.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';
import '../../utils/save_once.dart';
import '../../theme/app_colors.dart';
import '../../utils/copy_item.dart';
import '../../utils/money_format.dart';
import '../accounts/account_details.dart';
import '../cards/card_details.dart';

/// Everything the user can pay with: UPI apps, credit cards and accounts, and
/// the payment methods that use them.
class PaymentMethodsScreen extends StatefulWidget {
  /// Shown until the latest have loaded.
  final List<Account> accounts;
  final List<CreditCard> creditCards;
  final String currency;
  final VoidCallback onChanged;

  const PaymentMethodsScreen({
    super.key,
    required this.accounts,
    required this.creditCards,
    required this.currency,
    required this.onChanged,
  });

  @override
  State<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends State<PaymentMethodsScreen> {
  List<PaymentMethod> _methods = [];
  // Kept here rather than read from the widget: this is a pushed route, so
  // the lists it was opened with never refresh on their own.
  late List<Account> _accounts = widget.accounts;
  late List<CreditCard> _cards = widget.creditCards;
  final _subscriptions = <StreamSubscription<void>>[];

  @override
  void initState() {
    super.initState();
    _load();
    void follow<T>(Stream<List<T>>? stream, void Function(List<T>) show) {
      if (stream == null) return;
      _subscriptions.add(
        stream.listen((items) {
          if (mounted) setState(() => show(items));
        }),
      );
    }

    follow(DataManager.watchPaymentMethods(), (l) => _methods = l);
    follow(DataManager.watchAccounts(), (l) => _accounts = l);
    follow(DataManager.watchCreditCards(), (l) => _cards = l);
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final (methods, accounts, cards) = await (
      DataManager.getPaymentMethods(),
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
    ).wait;
    if (!mounted) return;
    setState(() {
      // Firestore reads come back empty when they fail; keep what was shown.
      if (methods.isNotEmpty || _methods.length < 2) _methods = methods;
      if (accounts.isNotEmpty || _accounts.length < 2) _accounts = accounts;
      if (cards.isNotEmpty || _cards.length < 2) _cards = cards;
    });
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    await _load();
    widget.onChanged();
  }

  void _edit(PaymentMethod m) => _open(
    EditPaymentMethodScreen(
      method: m,
      accounts: _accounts,
      creditCards: _cards,
    ),
  );

  void _add({Account? account, CreditCard? card}) => _open(
    AddPaymentMethodScreen(
      accounts: _accounts,
      creditCards: _cards,
      forAccount: account,
      forCard: card,
    ),
  );

  CreditCard? _cardOf(PaymentMethod m) =>
      _cards.where((c) => c.id == m.linkedCreditCardId).firstOrNull;

  Account? _accountOf(PaymentMethod m) =>
      _accounts.where((a) => a.id == m.linkedAccountId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final upi = _methods.where((m) => m.type == 'upi');
    // A debit or credit card is listed with the account or card it uses.
    final others = _methods.where(
      (m) => m.type != 'upi' && _cardOf(m) == null && _accountOf(m) == null,
    );
    final sections = [
      ('UPI apps', [for (final m in upi) _methodTile(m)]),
      ('Credit cards', [for (final c in _cards) _cardTile(c)]),
      ('Accounts', [for (final a in _accounts) _accountTile(a)]),
      ('Other cards and cash', [for (final m in others) _methodTile(m)]),
    ].where((s) => s.$2.isNotEmpty);

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Payment Methods'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: sections.isEmpty
          ? const Center(
              child: EmptyState(
                icon: Icons.payment_outlined,
                title: 'No payment methods yet',
                subtitle: 'Tap + to add your first payment method',
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                _summary(),
                const SizedBox(height: 20),
                for (final (title, tiles) in sections) ...[
                  ListTitle('$title (${tiles.length})'),
                  SoftPanel(
                    margin: const EdgeInsets.only(bottom: 20),
                    child: Column(children: tiles),
                  ),
                ],
                Text(
                  'Logos belong to their owners.',
                  textAlign: TextAlign.center,
                  style: fadedText(context),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add Method'),
      ),
    );
  }

  /// What can be paid with right now.
  Widget _summary() {
    final own = _accounts.fold(0.0, (s, a) => s + a.balance);
    final credit = _cards
        .where((c) => c.isActive)
        .fold(0.0, (s, c) => s + c.available);
    final whole = own + credit;
    String money(double v) => formatMoney(v, widget.currency, decimals: 0);
    return GlassCard(
      label: 'Ready to spend',
      count:
          '${_methods.length} payment method${_methods.length == 1 ? '' : 's'}',
      amount: money(whole),
      stats: [
        ('In accounts', money(own), null),
        ('Card credit left', money(credit), null),
      ],
      parts: [
        if (own > 0 && credit > 0) ...[
          (label: 'Yours', share: own / whole, color: GlassCard.aqua),
          (label: 'Credit', share: credit / whole, color: GlassCard.orange),
        ],
      ],
    );
  }

  Widget _methodTile(PaymentMethod m) {
    final account = _accountOf(m), card = _cardOf(m);
    final uses = card?.name ?? account?.name;
    return SoftRow(
      logo: BrandLogo(
        Brands.ofMethod(m, accounts: _accounts, cards: _cards),
        icon: m.icon,
        color: m.color,
        size: 42,
      ),
      title: m.name,
      caption: switch (m.type) {
        'upi' => m.displayInfo,
        'cash' => 'Cash',
        final type =>
          '${type == 'debit_card' ? 'Debit' : 'Credit'} card · ${m.displayInfo}',
      },
      onTap: () => _edit(m),
      below: uses == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  BrandLogo.small(
                    card != null
                        ? Brands.ofCard(card)
                        : Brands.ofAccount(account!),
                    icon: Icons.link,
                    color: Theme.of(context).colorScheme.primary,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Pays from $uses',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: fadedText(context),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Future<void> _changed(Future<bool> opened) async {
    if (!await opened) return;
    await _load();
    widget.onChanged();
  }

  Widget _cardTile(CreditCard c) => CreditCardRow(
    card: c,
    currency: widget.currency,
    onTap: () => _changed(openCreditCard(context, c, widget.currency)),
    below: _usedBy(
      _methods.where((m) => m.linkedCreditCardId == c.id),
      () => _add(card: c),
    ),
  );

  Widget _accountTile(Account a) => AccountRow(
    account: a,
    currency: widget.currency,
    onTap: () => _changed(openAccount(context, a, widget.currency, _cards)),
    below: _usedBy(
      _methods.where((m) => m.linkedAccountId == a.id && _cardOf(m) == null),
      // Cash is paid as it is.
      a.type == 'cash' ? null : () => _add(account: a),
    ),
  );

  /// The payment methods of an account or card, and a way to add one.
  Widget _usedBy(Iterable<PaymentMethod> methods, VoidCallback? onAdd) => Wrap(
    spacing: 8,
    children: [
      for (final m in methods)
        ActionChip(
          tooltip: 'Edit payment method',
          visualDensity: VisualDensity.compact,
          avatar: BrandLogo.small(
            Brands.ofMethod(m, accounts: _accounts, cards: _cards),
            icon: m.icon,
            color: m.color,
          ),
          label: Text(m.name),
          onPressed: () => _edit(m),
        ),
      if (onAdd != null)
        ActionChip(
          visualDensity: VisualDensity.compact,
          avatar: const Icon(Icons.add, size: 18),
          label: Text(methods.isEmpty ? 'Add a way to pay' : 'Add'),
          onPressed: onAdd,
        ),
    ],
  );
}

class AddPaymentMethodScreen extends StatefulWidget {
  final List<Account> accounts;
  final List<CreditCard> creditCards;

  /// Fills the form in from this one.
  final PaymentMethod? copyFrom;

  /// Fills in a UPI app of this account, or this credit card.
  final Account? forAccount;
  final CreditCard? forCard;

  const AddPaymentMethodScreen({
    super.key,
    required this.accounts,
    required this.creditCards,
    this.copyFrom,
    this.forAccount,
    this.forCard,
  });

  @override
  State<AddPaymentMethodScreen> createState() => _AddPaymentMethodScreenState();
}

class _AddPaymentMethodScreenState extends State<AddPaymentMethodScreen>
    with SaveOnce {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _last4Ctrl = TextEditingController();
  String _type = 'upi';
  String? _linkedAccountId;
  String? _linkedCreditCardId;

  @override
  void initState() {
    super.initState();
    if (widget.forAccount case final account?) {
      _linkedAccountId = account.id;
      _bankCtrl.text = account.bankName ?? '';
    }
    if (widget.forCard case final card?) {
      _type = 'credit_card';
      _nameCtrl.text = card.name;
      _bankCtrl.text = card.bank ?? '';
      _linkedCreditCardId = card.id;
      final digits = card.cardNumber?.replaceAll(RegExp(r'\D'), '') ?? '';
      if (digits.length >= 4) {
        _last4Ctrl.text = digits.substring(digits.length - 4);
      }
    }
    final from = widget.copyFrom;
    if (from == null) return;
    _type = from.type;
    _nameCtrl.text = from.name;
    _upiCtrl.text = from.upiId ?? '';
    _bankCtrl.text = from.bankName ?? '';
    _last4Ctrl.text = from.last4Digits ?? '';
    // Unless what it was linked to has been deleted.
    _linkedAccountId = widget.accounts
        .where((a) => a.id == from.linkedAccountId)
        .firstOrNull
        ?.id;
    _linkedCreditCardId = widget.creditCards
        .where((c) => c.id == from.linkedCreditCardId)
        .firstOrNull
        ?.id;
  }

  @override
  Widget build(BuildContext context) {
    final showUpi = _type == 'upi';
    final showCard = _type == 'debit_card' || _type == 'credit_card';
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(
          widget.copyFrom == null
              ? 'Add Payment Method'
              : 'Copy Payment Method',
        ),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: Theme.of(
                    context,
                  ).colorScheme.outline.withValues(alpha: 0.2),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Payment Type',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'upi',
                          label: Text('UPI'),
                          icon: Icon(Icons.qr_code),
                        ),
                        ButtonSegment(
                          value: 'debit_card',
                          label: Text('Debit'),
                          icon: Icon(Icons.credit_card),
                        ),
                        ButtonSegment(
                          value: 'credit_card',
                          label: Text('Credit'),
                          icon: Icon(Icons.credit_score),
                        ),
                      ],
                      selected: {_type},
                      onSelectionChanged: (v) =>
                          setState(() => _type = v.first),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: 'e.g., BHIM, GPay, CRED, Cash',
                border: const OutlineInputBorder(),
                prefixIcon: BrandFieldIcon(
                  controller: _nameCtrl,
                  icon: Icons.label,
                ),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            if (showUpi)
              TextFormField(
                controller: _upiCtrl,
                decoration: InputDecoration(
                  labelText: 'UPI ID',
                  hintText: 'e.g., yourname@upi',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.alternate_email),
                  filled: true,
                  fillColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (v) =>
                    v?.isEmpty ?? true ? 'Required for UPI' : null,
              ),
            if (showUpi) const SizedBox(height: 16),
            if (showCard)
              TextFormField(
                controller: _last4Ctrl,
                decoration: InputDecoration(
                  labelText: 'Last 4 digits',
                  hintText: 'XXXX',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.numbers),
                  filled: true,
                  fillColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ),
                keyboardType: TextInputType.number,
                maxLength: 4,
                validator: (v) =>
                    v != null && v.length == 4 ? null : 'Enter 4 digits',
              ),
            if (showCard) const SizedBox(height: 16),
            BankField(
              controller: _bankCtrl,
              decoration: InputDecoration(
                labelText: 'Bank Name (Optional)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.account_balance),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _linkedAccountId,
              decoration: InputDecoration(
                labelText: 'Link to Account (Optional)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.account_balance_wallet),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('None')),
                ...widget.accounts.map(
                  (a) => DropdownMenuItem(
                    value: a.id,
                    child: Row(
                      children: [
                        BrandLogo.small(
                          Brands.ofAccount(a),
                          icon: a.icon,
                          color: a.color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(a.name, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _linkedAccountId = v),
            ),
            if (_type == 'credit_card' && widget.creditCards.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: _linkedCreditCardId,
                decoration: InputDecoration(
                  labelText: 'Link to Credit Card (Optional)',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.credit_card),
                  filled: true,
                  fillColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('None')),
                  ...widget.creditCards.map(
                    (c) => DropdownMenuItem(
                      value: c.id,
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
                              c.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _linkedCreditCardId = v),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => saveOnce(_save),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Add Payment Method',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final method = PaymentMethod(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text,
      type: _type,
      upiId: _type == 'upi' ? _upiCtrl.text : null,
      last4Digits: _type == 'upi' ? null : _last4Ctrl.text,
      linkedAccountId: _linkedAccountId,
      linkedCreditCardId: _type == 'credit_card' ? _linkedCreditCardId : null,
      bankName: _bankCtrl.text.isEmpty ? null : _bankCtrl.text,
    );

    if (widget.copyFrom != null &&
        (await DataManager.getPaymentMethods()).any(
          (o) => paymentMethodKey(o) == paymentMethodKey(method),
        )) {
      if (mounted)
        showSameItem(
          context,
          method.name,
          'name, bank, UPI ID or last 4 digits',
        );
      return;
    }

    final methods = await DataManager.getPaymentMethods();
    methods.add(method);
    await DataManager.savePaymentMethods(methods);
    if (mounted) Navigator.pop(context, true);
  }
}

class EditPaymentMethodScreen extends StatefulWidget {
  final PaymentMethod method;
  final List<Account> accounts;
  final List<CreditCard> creditCards;

  const EditPaymentMethodScreen({
    super.key,
    required this.method,
    required this.accounts,
    required this.creditCards,
  });

  @override
  State<EditPaymentMethodScreen> createState() =>
      _EditPaymentMethodScreenState();
}

class _EditPaymentMethodScreenState extends State<EditPaymentMethodScreen>
    with SaveOnce {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _upiCtrl;
  late TextEditingController _bankCtrl;
  late TextEditingController _last4Ctrl;
  late String _type;
  String? _linkedAccountId;
  String? _linkedCreditCardId;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.method.name);
    _upiCtrl = TextEditingController(text: widget.method.upiId ?? '');
    _bankCtrl = TextEditingController(text: widget.method.bankName ?? '');
    _last4Ctrl = TextEditingController(text: widget.method.last4Digits ?? '');
    _type = widget.method.type;
    // Unless what it was linked to has been deleted.
    _linkedAccountId = widget.accounts
        .where((a) => a.id == widget.method.linkedAccountId)
        .firstOrNull
        ?.id;
    _linkedCreditCardId = widget.creditCards
        .where((c) => c.id == widget.method.linkedCreditCardId)
        .firstOrNull
        ?.id;
  }

  @override
  Widget build(BuildContext context) {
    final showUpi = _type == 'upi';
    final showCard = _type == 'debit_card' || _type == 'credit_card';
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Edit Payment Method'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          CopyButton(
            onPressed: () => saveOnce(
              () => openCopy(
                context,
                AddPaymentMethodScreen(
                  accounts: widget.accounts,
                  creditCards: widget.creditCards,
                  copyFrom: widget.method,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () => saveOnce(_delete),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: Theme.of(
                    context,
                  ).colorScheme.outline.withValues(alpha: 0.2),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Payment Type',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'upi',
                          label: Text('UPI'),
                          icon: Icon(Icons.qr_code),
                        ),
                        ButtonSegment(
                          value: 'debit_card',
                          label: Text('Debit'),
                          icon: Icon(Icons.credit_card),
                        ),
                        ButtonSegment(
                          value: 'credit_card',
                          label: Text('Credit'),
                          icon: Icon(Icons.credit_score),
                        ),
                      ],
                      selected: {_type},
                      onSelectionChanged: (v) =>
                          setState(() => _type = v.first),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: 'e.g., BHIM, GPay, CRED, Cash',
                border: const OutlineInputBorder(),
                prefixIcon: BrandFieldIcon(
                  controller: _nameCtrl,
                  icon: Icons.label,
                ),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            if (showUpi)
              TextFormField(
                controller: _upiCtrl,
                decoration: InputDecoration(
                  labelText: 'UPI ID',
                  hintText: 'e.g., yourname@upi',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.alternate_email),
                  filled: true,
                  fillColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (v) =>
                    v?.isEmpty ?? true ? 'Required for UPI' : null,
              ),
            if (showUpi) const SizedBox(height: 16),
            if (showCard)
              TextFormField(
                controller: _last4Ctrl,
                decoration: InputDecoration(
                  labelText: 'Last 4 digits',
                  hintText: 'XXXX',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.numbers),
                  filled: true,
                  fillColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ),
                keyboardType: TextInputType.number,
                maxLength: 4,
                validator: (v) =>
                    v != null && v.length == 4 ? null : 'Enter 4 digits',
              ),
            if (showCard) const SizedBox(height: 16),
            BankField(
              controller: _bankCtrl,
              decoration: InputDecoration(
                labelText: 'Bank Name (Optional)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.account_balance),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _linkedAccountId,
              decoration: InputDecoration(
                labelText: 'Link to Account (Optional)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.account_balance_wallet),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: [
                const DropdownMenuItem(value: null, child: Text('None')),
                ...widget.accounts.map(
                  (a) => DropdownMenuItem(
                    value: a.id,
                    child: Row(
                      children: [
                        BrandLogo.small(
                          Brands.ofAccount(a),
                          icon: a.icon,
                          color: a.color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(a.name, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              onChanged: (v) => setState(() => _linkedAccountId = v),
            ),
            if (_type == 'credit_card' && widget.creditCards.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: _linkedCreditCardId,
                decoration: InputDecoration(
                  labelText: 'Link to Credit Card (Optional)',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.credit_card),
                  filled: true,
                  fillColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('None')),
                  ...widget.creditCards.map(
                    (c) => DropdownMenuItem(
                      value: c.id,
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
                              c.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _linkedCreditCardId = v),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => saveOnce(_save),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Update Payment Method',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final updated = PaymentMethod(
      id: widget.method.id,
      name: _nameCtrl.text,
      type: _type,
      upiId: _type == 'upi' ? _upiCtrl.text : null,
      last4Digits: _type == 'upi' ? null : _last4Ctrl.text,
      linkedAccountId: _linkedAccountId,
      linkedCreditCardId: _type == 'credit_card' ? _linkedCreditCardId : null,
      bankName: _bankCtrl.text.isEmpty ? null : _bankCtrl.text,
      profileId: widget.method.profileId,
      groupId: widget.method.groupId,
    );

    final methods = await DataManager.getPaymentMethods();
    final index = methods.indexWhere((m) => m.id == widget.method.id);
    if (index != -1) methods[index] = updated;
    await DataManager.savePaymentMethods(methods);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Payment Method'),
        content: const Text(
          'Are you sure you want to delete this payment method? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Delete',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DataManager.deletePaymentMethod(widget.method.id);
      if (mounted) Navigator.pop(context);
    }
  }
}
