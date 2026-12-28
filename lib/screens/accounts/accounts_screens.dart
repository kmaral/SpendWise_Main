import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/bank_field.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';
import '../../theme/app_colors.dart';
import '../../utils/copy_item.dart';
import '../../utils/money_format.dart';
import '../../utils/save_once.dart';
import '../../utils/form_validators.dart';
import '../cards/card_details.dart';
import '../cards/cards_screens.dart';
import 'account_details.dart';

class AccountsScreen extends StatelessWidget {
  final List<Account> accounts;
  final String currency;
  final VoidCallback onChanged;
  final List<CreditCard> creditCards;

  const AccountsScreen({
    super.key,
    required this.accounts,
    required this.currency,
    required this.onChanged,
    required this.creditCards,
  });

  @override
  Widget build(BuildContext context) {
    final totalBalance = accounts.fold(0.0, (sum, acc) => sum + acc.balance);
    final activeCards = creditCards.where((c) => c.isActive);

    return accounts.isEmpty && creditCards.isEmpty
        ? Center(
            child: EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'No accounts yet',
              subtitle: 'Tap + to add your first account',
            ),
          )
        : ListView(
            // Room for the Add button below the last entry.
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              GlassCard(
                label: 'Total balance',
                count:
                    '${accounts.length} account${accounts.length == 1 ? '' : 's'}',
                amount: formatMoney(totalBalance, currency),
                // Credit isn't the user's own money, so it stays out of the
                // total.
                stats: [
                  if (creditCards.isNotEmpty) ...[
                    (
                      'Owed on cards',
                      formatMoney(
                        activeCards.fold(0.0, (s, c) => s + c.outstanding),
                        currency,
                        decimals: 0,
                      ),
                      null,
                    ),
                    (
                      'Card credit left',
                      formatMoney(
                        activeCards.fold(0.0, (s, c) => s + c.available),
                        currency,
                        decimals: 0,
                      ),
                      null,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              if (accounts.isNotEmpty) ...[
                const ListTitle('Accounts'),
                SoftPanel(
                  margin: const EdgeInsets.only(bottom: 20),
                  child: Column(
                    children: [
                      for (final a in accounts)
                        AccountRow(
                          account: a,
                          currency: currency,
                          onTap: () async {
                            if (await openAccount(
                              context,
                              a,
                              currency,
                              creditCards,
                            )) {
                              onChanged();
                            }
                          },
                        ),
                    ],
                  ),
                ),
              ],
              if (creditCards.isNotEmpty) ...[
                const ListTitle('Credit cards'),
                SoftPanel(
                  child: Column(
                    children: [
                      for (final c in creditCards)
                        CreditCardRow(
                          card: c,
                          currency: currency,
                          onTap: () async {
                            if (await openCreditCard(context, c, currency)) {
                              onChanged();
                            }
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
  }
}

class AddAccountScreen extends StatefulWidget {
  final String currency;
  final List<CreditCard> creditCards;

  /// Fills the form in from this one.
  final Account? copyFrom;

  const AddAccountScreen({
    super.key,
    required this.currency,
    required this.creditCards,
    this.copyFrom,
  });

  @override
  State<AddAccountScreen> createState() => _AddAccountScreenState();
}

class _AddAccountScreenState extends State<AddAccountScreen> with SaveOnce {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _balanceCtrl = TextEditingController(text: '0');
  final _accountHolderNameCtrl = TextEditingController();
  final _bankNameCtrl = TextEditingController();
  final _branchNameCtrl = TextEditingController();
  final _accountNumberCtrl = TextEditingController();
  final _ifscCodeCtrl = TextEditingController();
  final _debitCardNumberCtrl = TextEditingController();
  final _debitCardExpiryCtrl = TextEditingController();
  String _type = 'cash';
  bool _isDefault = false;

  @override
  void initState() {
    super.initState();
    final from = widget.copyFrom;
    if (from == null) return;
    // The balance stays 0: the same money isn't there twice.
    _type = from.type == 'bank' ? 'bank' : 'cash';
    _nameCtrl.text = from.name;
    _accountHolderNameCtrl.text = from.accountHolderName ?? '';
    _bankNameCtrl.text = from.bankName ?? '';
    _branchNameCtrl.text = from.branchName ?? '';
    _accountNumberCtrl.text = from.accountNumber ?? '';
    _ifscCodeCtrl.text = from.ifscCode ?? '';
    _debitCardNumberCtrl.text = from.debitCardNumber ?? '';
    _debitCardExpiryCtrl.text = from.debitCardExpiry ?? '';
  }

  /// Rebuilds the type field with [_type] after the card form was left.
  int _typeFieldVersion = 0;

  /// A card has a limit and an amount owed rather than a balance.
  Future<void> _addCard() async {
    final added = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AddCreditCardScreen(currency: widget.currency),
      ),
    );
    if (!mounted) return;
    if (added == true) {
      Navigator.pop(context);
    } else {
      setState(() => _typeFieldVersion++);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(
          widget.copyFrom == null ? 'Add Account' : 'Copy Account',
        ),
        elevation: 0,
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
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Account Name',
                border: OutlineInputBorder(),
                hintText: 'e.g., My Wallet, Savings',
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _accountHolderNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Account Holder Name',
                border: OutlineInputBorder(),
                hintText: 'e.g., Ketan Marali',
                prefixIcon: Icon(Icons.person),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey(_typeFieldVersion),
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Account Type',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'bank', child: Text('Bank Account')),
                DropdownMenuItem(
                  value: 'credit_card',
                  child: Text('Credit Card'),
                ),
              ],
              onChanged: (v) =>
                  v == 'credit_card' ? _addCard() : setState(() => _type = v!),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _balanceCtrl,
              decoration: InputDecoration(
                labelText: 'Initial Balance',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
              ),
              keyboardType: TextInputType.number,
              validator: validateNumber,
            ),
            if (_type == 'bank') ...[
              const SizedBox(height: 16),
              BankField(
                controller: _bankNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Bank Name',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.account_balance),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _accountNumberCtrl,
                decoration: const InputDecoration(
                  labelText: 'Account Number',
                  border: OutlineInputBorder(),
                  hintText: 'Your account number',
                  prefixIcon: Icon(Icons.numbers),
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _branchNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Branch Name',
                  border: OutlineInputBorder(),
                  hintText: 'e.g., Main Branch, Online',
                  prefixIcon: Icon(Icons.location_on),
                ),
              ),
            ],
            const SizedBox(height: 16),
            CheckboxListTile(
              title: const Text('Set as Default Account'),
              value: _isDefault,
              onChanged: (value) => setState(() => _isDefault = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            if (_type == 'bank') ...[
              const SizedBox(height: 16),
              TextFormField(
                controller: _ifscCodeCtrl,
                decoration: const InputDecoration(
                  labelText: 'IFSC Code',
                  border: OutlineInputBorder(),
                  hintText: 'e.g., HDFC0001234',
                  prefixIcon: Icon(Icons.qr_code_2),
                ),
                textCapitalization: TextCapitalization.characters,
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Debit Card Details (Optional)',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _debitCardNumberCtrl,
                decoration: const InputDecoration(
                  labelText: 'Debit Card Number',
                  border: OutlineInputBorder(),
                  hintText: 'Last 4 digits',
                  prefixIcon: Icon(Icons.credit_card),
                ),
                keyboardType: TextInputType.number,
                maxLength: 4,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _debitCardExpiryCtrl,
                decoration: const InputDecoration(
                  labelText: 'Card Expiry',
                  border: OutlineInputBorder(),
                  hintText: 'MM/YY',
                  prefixIcon: Icon(Icons.calendar_today),
                ),
                keyboardType: TextInputType.datetime,
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: SafeArea(
          child: ElevatedButton.icon(
            onPressed: () => saveOnce(_save),
            icon: const Icon(Icons.add),
            label: const Text('Add Account'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.all(16),
              elevation: 0,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    // Determine icon name based on type
    String iconName = 'account_balance_wallet';
    if (_type == 'bank') {
      iconName = 'Building2';
    } else if (_type == 'cash')
      iconName = 'money';
    else if (_type == 'credit_card')
      iconName = 'credit_card';

    // Generate color based on type
    String colorHex = '#607D8B';
    if (_type == 'cash') {
      colorHex = '#4CAF50';
    } else if (_type == 'bank')
      colorHex = '#2196F3';
    else if (_type == 'credit_card')
      colorHex = '#9C27B0';

    final account = Account(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text,
      type: _type,
      balance: double.parse(_balanceCtrl.text),
      accountHolderName: _accountHolderNameCtrl.text.isEmpty
          ? null
          : _accountHolderNameCtrl.text,
      accountNumber: _accountNumberCtrl.text.isEmpty
          ? null
          : _accountNumberCtrl.text,
      bankName: _bankNameCtrl.text.isEmpty ? null : _bankNameCtrl.text,
      branchName: _branchNameCtrl.text.isEmpty ? null : _branchNameCtrl.text,
      iconName: iconName,
      colorHex: colorHex,
      isDefault: _isDefault,
      ifscCode: _ifscCodeCtrl.text.isEmpty ? null : _ifscCodeCtrl.text,
      debitCardNumber: _debitCardNumberCtrl.text.isEmpty
          ? null
          : _debitCardNumberCtrl.text,
      debitCardExpiry: _debitCardExpiryCtrl.text.isEmpty
          ? null
          : _debitCardExpiryCtrl.text,
    );

    if (widget.copyFrom != null &&
        (await DataManager.getAccounts()).any(
          (o) => accountKey(o) == accountKey(account),
        )) {
      if (mounted)
        showSameItem(context, account.name, 'name, bank or account number');
      return;
    }

    await DataManager.saveAccount(account);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Account added')));
      Navigator.pop(context, true);
    }
  }
}

class EditAccountScreen extends StatefulWidget {
  final Account account;
  final String currency;
  final List<CreditCard> creditCards;

  const EditAccountScreen({
    super.key,
    required this.account,
    required this.currency,
    required this.creditCards,
  });

  @override
  State<EditAccountScreen> createState() => _EditAccountScreenState();
}

class _EditAccountScreenState extends State<EditAccountScreen> with SaveOnce {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _balanceCtrl;
  late TextEditingController _accountHolderNameCtrl;
  late TextEditingController _bankNameCtrl;
  late TextEditingController _branchNameCtrl;
  late TextEditingController _accountNumberCtrl;
  late TextEditingController _ifscCodeCtrl;
  late TextEditingController _debitCardNumberCtrl;
  late TextEditingController _debitCardExpiryCtrl;
  late String _type;
  late bool _isDefault;
  String? _linkedCardId;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.account.name);
    _balanceCtrl = TextEditingController(
      text: editableNumber(widget.account.balance),
    );
    _accountHolderNameCtrl = TextEditingController(
      text: widget.account.accountHolderName ?? '',
    );
    _bankNameCtrl = TextEditingController(text: widget.account.bankName ?? '');
    _branchNameCtrl = TextEditingController(
      text: widget.account.branchName ?? '',
    );
    _accountNumberCtrl = TextEditingController(
      text: widget.account.accountNumber ?? '',
    );
    _ifscCodeCtrl = TextEditingController(text: widget.account.ifscCode ?? '');
    _debitCardNumberCtrl = TextEditingController(
      text: widget.account.debitCardNumber ?? '',
    );
    _debitCardExpiryCtrl = TextEditingController(
      text: widget.account.debitCardExpiry ?? '',
    );
    _type = widget.account.type;
    _isDefault = widget.account.isDefault;
    _linkedCardId = widget.account.linkedCardId;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Edit Account'),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          CopyButton(
            onPressed: () => saveOnce(
              () => openCopy(
                context,
                AddAccountScreen(
                  currency: widget.currency,
                  creditCards: widget.creditCards,
                  copyFrom: widget.account,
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
          padding: const EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: 100,
          ),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Account Name',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _accountHolderNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Account Holder Name',
                border: OutlineInputBorder(),
                hintText: 'e.g., Ketan Marali',
                prefixIcon: Icon(Icons.person),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Account Type',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('Cash')),
                DropdownMenuItem(value: 'bank', child: Text('Bank Account')),
                // DropdownMenuItem(
                //   value: 'credit_card',
                //   child: Text('Credit Card'),
                // ),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _balanceCtrl,
              decoration: InputDecoration(
                labelText: 'Balance',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
              ),
              keyboardType: TextInputType.number,
              validator: validateNumber,
            ),
            if (_type == 'bank' || _type == 'credit_card') ...[
              const SizedBox(height: 16),
              BankField(
                controller: _bankNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Bank Name',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.account_balance),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _accountNumberCtrl,
                decoration: const InputDecoration(
                  labelText: 'Account Number',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.numbers),
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _branchNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Branch Name',
                  border: OutlineInputBorder(),
                  hintText: 'e.g., Main Branch, Online',
                  prefixIcon: Icon(Icons.location_on),
                ),
              ),
            ],
            const SizedBox(height: 16),
            CheckboxListTile(
              title: const Text('Set as Default Account'),
              value: _isDefault,
              onChanged: (value) => setState(() => _isDefault = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            if (_type == 'bank') ...[
              const SizedBox(height: 16),
              TextFormField(
                controller: _ifscCodeCtrl,
                decoration: const InputDecoration(
                  labelText: 'IFSC Code',
                  border: OutlineInputBorder(),
                  hintText: 'e.g., HDFC0001234',
                  prefixIcon: Icon(Icons.qr_code_2),
                ),
                textCapitalization: TextCapitalization.characters,
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),
              Text(
                'Debit Card Details (Optional)',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _debitCardNumberCtrl,
                decoration: const InputDecoration(
                  labelText: 'Debit Card Number',
                  border: OutlineInputBorder(),
                  hintText: 'Last 4 digits',
                  prefixIcon: Icon(Icons.credit_card),
                ),
                keyboardType: TextInputType.number,
                maxLength: 4,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _debitCardExpiryCtrl,
                decoration: const InputDecoration(
                  labelText: 'Card Expiry',
                  border: OutlineInputBorder(),
                  hintText: 'MM/YY',
                  prefixIcon: Icon(Icons.calendar_today),
                ),
                keyboardType: TextInputType.datetime,
              ),
            ],
            if (_type == 'credit_card' && widget.creditCards.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _linkedCardId,
                decoration: const InputDecoration(
                  labelText: 'Link to Credit Card',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('None')),
                  ...widget.creditCards.map(
                    (card) => DropdownMenuItem(
                      value: card.id,
                      child: Row(
                        children: [
                          BrandLogo.small(
                            Brands.ofCard(card),
                            icon: Icons.credit_card,
                            color: const Color(0xFF9C27B0),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              card.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _linkedCardId = v),
              ),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: SafeArea(
          child: ElevatedButton.icon(
            onPressed: () => saveOnce(_update),
            icon: const Icon(Icons.save),
            label: const Text('Update Account'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.all(16),
              elevation: 0,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _update() async {
    if (!_formKey.currentState!.validate()) return;

    final updated = widget.account.copyWith(
      name: _nameCtrl.text,
      type: _type,
      balance: double.parse(_balanceCtrl.text),
      isDefault: _isDefault,
    );
    // Set directly: copyWith treats null as "unchanged", so a cleared field
    // would silently come back.
    String? orNull(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    updated
      ..accountHolderName = orNull(_accountHolderNameCtrl)
      ..accountNumber = orNull(_accountNumberCtrl)
      ..bankName = orNull(_bankNameCtrl)
      ..branchName = orNull(_branchNameCtrl)
      ..ifscCode = orNull(_ifscCodeCtrl)
      ..debitCardNumber = orNull(_debitCardNumberCtrl)
      ..debitCardExpiry = orNull(_debitCardExpiryCtrl)
      ..linkedCardId = _linkedCardId;

    await DataManager.saveAccount(updated);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Account updated')));
      Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Account'),
        content: const Text('Are you sure?'),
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
      await DataManager.deleteAccount(widget.account.id);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Account deleted')));
        Navigator.pop(context);
      }
    }
  }
}
