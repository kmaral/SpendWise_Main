import '../models/models.dart';

/// A category the app knows: one tap and the user has it.
class ReadyCategory {
  final String name;

  /// What belongs in it.
  final String hint;

  /// Its picture in assets/pictures.
  final String picture;
  final int color;

  /// The BudgetSection it is in, by name.
  final String section;
  final bool expense, income;

  /// Shorter names for the same thing: the ones bank messages are sorted
  /// under, and what the user may have called their own.
  final List<String> also;

  /// For money that stays the user's own, which a transfer doesn't count as
  /// spent.
  final bool ownMoney;

  const ReadyCategory(
    this.name,
    this.hint,
    this.picture,
    this.color, {
    this.section = 'needs',
    this.expense = true,
    this.income = false,
    this.also = const [],
    this.ownMoney = false,
  });

  String get logo => 'pictures/$picture';

  bool isFor(String type) => type == 'income' ? income : expense;

  /// Whether [word] is one of its shorter names.
  bool answersTo(String? word) =>
      word != null && also.any((a) => a.toLowerCase() == word.toLowerCase());

  bool has(String search) =>
      [name, hint, ...also].any((text) => text.toLowerCase().contains(search));

  /// One of the user's own that is for the same thing under another name.
  Category? alike(Iterable<Category> own, String type) =>
      own.where((c) => c.isFor(type) && answersTo(c.name.trim())).firstOrNull;

  /// The user's own category made from this. [id] has to be a new one.
  Category create(String type, {required String id}) => Category(
    id: id,
    name: name,
    icon: Category.iconOfLogo(logo),
    color: '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
    colorValue: color,
    type: type,
    section: type == 'income' ? null : section,
    createdAt: DateTime.now(),
  );

  static final _byName = {
    for (final g in readyCategories)
      for (final r in g.categories) r.name.toLowerCase(): r,
  };

  static ReadyCategory? named(String name) =>
      _byName[name.trim().toLowerCase()];

  /// The one for what a bank message seems to be about.
  static ReadyCategory? answering(String? word, String type) => [
    for (final g in readyCategories) ...g.categories,
  ].where((r) => r.isFor(type) && r.answersTo(word)).firstOrNull;

  /// Those not in [own] yet, in their groups.
  static List<ReadyGroup> missingIn(Iterable<Category> own, String type) {
    final names = {
      for (final c in own)
        if (c.isFor(type)) c.name.trim().toLowerCase(),
    };
    final groups = [
      for (final g in readyCategories)
        (
          name: g.name,
          categories: [
            for (final r in g.categories)
              if (r.isFor(type) && !names.contains(r.name.toLowerCase())) r,
          ],
        ),
    ].where((g) => g.categories.isNotEmpty);
    // What income is for comes before what can be either.
    return type == 'income'
        ? [
            ...groups.where((g) => g.name == _incomeGroup),
            ...groups.where((g) => g.name != _incomeGroup),
          ]
        : groups.toList();
  }
}

typedef ReadyGroup = ({String name, List<ReadyCategory> categories});

const _incomeGroup = 'Income & Refunds';

/// How the app says that something still has to be sorted. It is always there,
/// so it is none of [readyCategories].
const kUncategorizedLabel = 'Uncategorized / Split Pending';

const List<ReadyGroup> readyCategories = [
  (
    name: 'Day-to-Day & Bills',
    categories: [
      ReadyCategory(
        'Groceries & Kirana',
        'Vegetables, milk, household items',
        'kirana',
        0xFF22C55E,
        also: ['Groceries', 'Grocery', 'Kirana'],
      ),
      ReadyCategory(
        'Dining, Coffee & Delivery',
        'Restaurants, cafés, food orders',
        'dining',
        0xFFF97316,
        also: ['Food', 'Dining', 'Restaurant', 'Restaurants', 'Eating Out'],
      ),
      ReadyCategory(
        'Utilities',
        'Electricity, water, gas',
        'utilities',
        0xFF3B82F6,
        section: 'required',
        also: ['Electricity', 'Utility Bills'],
      ),
      ReadyCategory(
        'Mobile, Broadband & DTH',
        'Recharges, internet, TV',
        'mobile_dth',
        0xFF6366F1,
        section: 'required',
        also: ['Mobile', 'Recharge', 'Mobile Recharge', 'Internet'],
      ),
      ReadyCategory(
        'Rent & Society Maintenance',
        'House rent, society dues',
        'society',
        0xFFE11D48,
        section: 'required',
        also: ['Rent', 'Maintenance'],
      ),
      ReadyCategory(
        'Fuel, Metro & FASTag',
        'Petrol, tolls, metro, cabs',
        'fuel_fastag',
        0xFFF43F5E,
        also: ['Fuel', 'Petrol', 'Transport'],
      ),
    ],
  ),
  (
    name: 'Payments & Transfers',
    categories: [
      ReadyCategory(
        'UPI & QR Scan',
        'Paid by scanning or UPI ID',
        'upi_scan',
        0xFF8B5CF6,
        income: true,
        also: ['UPI'],
      ),
      ReadyCategory(
        'Contacts & P2P Transfers',
        'Friends, family, people you know',
        'p2p',
        0xFF06B6D4,
        income: true,
      ),
      ReadyCategory(
        'Bank Transfers',
        'IMPS, NEFT, RTGS',
        'bank_transfer',
        0xFF6366F1,
        income: true,
        also: ['Bank Transfer', 'Transfer'],
      ),
      ReadyCategory(
        'Self-Transfer',
        'Between your own accounts',
        'self_transfer',
        0xFF14B8A6,
        also: ['Self Transfer'],
        ownMoney: true,
      ),
      ReadyCategory(
        'Scheduled & AutoPay',
        'Mandates, standing instructions',
        'autopay',
        0xFF3B82F6,
        section: 'required',
        also: ['AutoPay'],
      ),
      ReadyCategory(
        'International Remittance',
        'Money sent to or from abroad',
        'remittance',
        0xFF06B6D4,
        income: true,
        also: ['Remittance'],
      ),
    ],
  ),
  (
    name: 'Cards',
    categories: [
      ReadyCategory(
        'Credit Card Spends',
        'Bought with a credit card',
        'card_spend',
        0xFF3B82F6,
        also: ['Credit Card'],
      ),
      ReadyCategory(
        'Debit Card & POS',
        'Swiped or tapped in a shop',
        'debit_pos',
        0xFF14B8A6,
        also: ['Debit Card'],
      ),
      ReadyCategory(
        'Credit Card Bill Payment',
        'Paying off what a card owes',
        'card_bill',
        0xFFA855F7,
        section: 'required',
        also: ['Credit Card Bill', 'Credit Card Payment', 'Card Payment'],
        ownMoney: true,
      ),
      ReadyCategory(
        'Forex & Travel Cards',
        'Card loads, spending abroad',
        'forex_card',
        0xFFF59E0B,
      ),
      ReadyCategory(
        'Subscriptions & Recurring',
        'OTT, music, apps, memberships',
        'subscription',
        0xFFEC4899,
        also: ['Subscription', 'Subscriptions'],
      ),
      ReadyCategory(
        'Card Fees & Interest',
        'Annual fees, late fees, interest',
        'card_fees',
        0xFFF97316,
        section: 'required',
        also: ['Card Fees', 'Bank Charges'],
      ),
    ],
  ),
  (
    name: 'Loans & EMIs',
    categories: [
      ReadyCategory(
        'Home Loan',
        'Housing loan EMIs',
        'home_loan_emi',
        0xFF8B5CF6,
        section: 'required',
        also: ['Housing Loan'],
      ),
      ReadyCategory(
        'Vehicle Loan',
        'Car and bike EMIs',
        'vehicle_loan',
        0xFFE11D48,
        section: 'required',
        also: ['Car Loan', 'Bike Loan'],
      ),
      ReadyCategory(
        'Personal & Education Loan',
        'EMIs for studies or personal needs',
        'personal_loan',
        0xFF6366F1,
        section: 'required',
        also: ['Personal Loan', 'Education Loan'],
      ),
      ReadyCategory(
        'No-Cost EMI & BNPL',
        'Bought now, paid in parts',
        'no_cost_emi',
        0xFFF59E0B,
        section: 'required',
        also: ['EMI', 'BNPL'],
      ),
      ReadyCategory(
        'Gold Loan',
        'EMIs and interest on gold',
        'gold_loan',
        0xFFEAB308,
        section: 'required',
      ),
      ReadyCategory(
        'Loan Prepayment & Foreclosure',
        'Paid extra or closed early',
        'prepayment',
        0xFF16A34A,
        section: 'required',
        also: ['Loan Prepayment'],
      ),
    ],
  ),
  (
    name: 'Investments & Savings',
    categories: [
      ReadyCategory(
        'Mutual Funds & SIPs',
        'Monthly SIPs, one-time buys',
        'mutual_fund',
        0xFF8B5CF6,
        section: 'investment',
        also: ['Mutual Fund', 'Mutual Funds', 'SIP', 'SIPs'],
      ),
      ReadyCategory(
        'Stocks & ETFs',
        'Shares and exchange-traded funds',
        'stocks',
        0xFF16A34A,
        section: 'investment',
        also: ['Stocks', 'Shares', 'ETF'],
      ),
      ReadyCategory(
        'Fixed & Recurring Deposits',
        'FD and RD',
        'deposit',
        0xFF3B82F6,
        section: 'investment',
        also: ['FD', 'RD', 'Fixed Deposit', 'Recurring Deposit'],
      ),
      ReadyCategory(
        'PPF, EPF & NPS',
        'Retirement and provident funds',
        'pension',
        0xFF14B8A6,
        section: 'investment',
        also: ['PPF', 'EPF', 'NPS'],
      ),
      ReadyCategory(
        'Digital Gold & Silver',
        'Gold and silver bought online',
        'digital_gold',
        0xFFEAB308,
        section: 'investment',
        also: ['Gold', 'Silver', 'Digital Gold'],
      ),
      ReadyCategory(
        'Emergency Fund',
        'Put aside for a rainy day',
        'emergency_fund',
        0xFFEC4899,
        section: 'investment',
        also: ['Savings'],
      ),
    ],
  ),
  (
    name: _incomeGroup,
    categories: [
      ReadyCategory(
        'Salary & Payroll',
        'Monthly pay, bonus, allowances',
        'payroll',
        0xFF16A34A,
        expense: false,
        income: true,
        also: ['Salary'],
      ),
      ReadyCategory(
        'Freelance & Business Payouts',
        'Clients, sales, invoices',
        'payout',
        0xFF3B82F6,
        expense: false,
        income: true,
        also: ['Freelance', 'Business'],
      ),
      ReadyCategory(
        'Dividends & Interest',
        'From shares, funds and deposits',
        'dividend',
        0xFF84CC16,
        expense: false,
        income: true,
        also: ['Dividend', 'Dividends', 'Interest', 'Investment'],
      ),
      ReadyCategory(
        'Cashback & Rewards',
        'Offers, scratch cards, points',
        'cashback',
        0xFF8B5CF6,
        expense: false,
        income: true,
        also: ['Cashback', 'Rewards'],
      ),
      ReadyCategory(
        'Merchant Refunds',
        'Returned orders, failed payments',
        'merchant_refund',
        0xFF14B8A6,
        expense: false,
        income: true,
        also: ['Refund', 'Refunds'],
      ),
    ],
  ),
  (
    name: 'Other & Adjustments',
    categories: [
      ReadyCategory(
        'ATM Cash Withdrawal',
        'Cash taken out',
        'atm',
        0xFF22C55E,
        also: ['Cash Withdrawal', 'ATM'],
      ),
      ReadyCategory(
        'Taxes & Government Fees',
        'GST, TDS, income tax, challans',
        'tax_fees',
        0xFF92400E,
        section: 'required',
        also: ['Tax', 'Taxes'],
      ),
      ReadyCategory(
        'Insurance Premiums',
        'Health, life, vehicle cover',
        'premium',
        0xFF3B82F6,
        section: 'required',
        also: ['Insurance'],
      ),
      ReadyCategory(
        'Donations & Charity',
        'NGOs, temples, helping others',
        'charity',
        0xFFE11D48,
        also: ['Donation', 'Donations', 'Charity'],
      ),
    ],
  ),
];
