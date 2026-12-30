import 'package:flutter/material.dart';

import '../data/brands.dart';
import '../data/indian_banks.dart';
import '../data/ready_categories.dart';
import '../data/stock_brokers.dart';
import 'brand_logo.dart';
import 'logo_image.dart';
import 'soft_panel.dart';

/// Logos to choose from: what each is called, by its path (see `Logos`).
typedef LogoGroup = ({String name, Map<String, String> logos});

/// Lets the user choose a logo, or leave it to go by the name.
class LogoPicker extends StatefulWidget {
  /// Null goes by the name.
  final String? selected;

  /// What it gets by its name.
  final String? automatic;
  final String name;
  final Color color;
  final ValueChanged<String?> onChanged;

  /// Puts the pictures for income first.
  final bool income;

  /// Starts with the stores.
  final bool stores;

  const LogoPicker({
    super.key,
    required this.selected,
    required this.automatic,
    required this.name,
    required this.color,
    required this.onChanged,
    this.income = false,
    this.stores = false,
  });

  static Map<String, String> _pictures(Map<String, String> names) => {
    for (final MapEntry(:key, :value) in names.entries) 'pictures/$key': value,
  };

  /// The pictures of the categories in the group called [name].
  static Map<String, String> _ready(String name) => {
    for (final g in readyCategories)
      if (g.name == name)
        for (final r in g.categories) r.logo: r.name,
  };

  static Map<String, String> _companies(Iterable<String> names) {
    final found = <String, String>{};
    for (final name in names) {
      final brand = Brands.named(name);
      if (brand != null) found.putIfAbsent('brands/$brand', () => name);
    }
    return found;
  }

  static final _banks = _companies(indianBanks.values.expand((b) => b));

  static final _income = _pictures(const {
    'salary': 'Salary',
    'business': 'Business',
    'freelance': 'Freelance',
    'bonus': 'Bonus',
    'refund': 'Refund',
    'rental_income': 'Rental',
    'gift': 'Gift',
    'cash': 'Cash',
    'farming': 'Farming',
  })..addAll(_ready('Income & Refunds'));

  static final _expense = _pictures(const {
    'groceries': 'Groceries',
    'food': 'Food',
    'restaurant': 'Eating out',
    'fast_food': 'Fast food',
    'tea': 'Tea',
    'coffee': 'Coffee',
    'fruit': 'Fruit',
    'milk': 'Milk',
    'shopping': 'Shopping',
    'clothes': 'Clothes',
    'bills': 'Bills',
    'electricity': 'Electricity',
    'water': 'Water',
    'gas': 'Gas',
    'internet': 'Internet',
    'mobile': 'Mobile',
    'tv': 'TV',
    'rent': 'Rent',
    'home': 'Home',
    'furniture': 'Furniture',
    'repairs': 'Repairs',
    'laundry': 'Laundry',
    'fuel': 'Fuel',
    'car': 'Car',
    'bike': 'Bike',
    'auto': 'Auto',
    'taxi': 'Taxi',
    'bus': 'Bus',
    'train': 'Train',
    'flight': 'Flight',
    'hotel': 'Hotel',
    'travel': 'Travel',
    'health': 'Health',
    'medicine': 'Medicine',
    'hospital': 'Hospital',
    'fitness': 'Fitness',
    'education': 'Education',
    'books': 'Books',
    'movies': 'Movies',
    'beauty': 'Beauty',
    'haircut': 'Haircut',
  })..addAll(_ready('Day-to-Day & Bills'));

  static final _stores = <String, String>{
    for (final MapEntry(key: name, value: id) in storeLogos.entries)
      'brands/$id': name,
    for (final MapEntry(key: name, value: id) in serviceLogos.entries)
      if (!_networks.contains(name)) 'brands/$id': name,
  };

  static const _networks = ['RuPay', 'Visa', 'Mastercard', 'American Express'];

  static final _other = <LogoGroup>[
    (
      name: 'Assets',
      logos: {
        ..._pictures(const {
          'bank': 'Bank',
          'savings': 'Savings',
          'cash': 'Cash',
          'coins': 'Coins',
          'investment': 'Investment',
          'interest': 'Interest',
          'gold': 'Gold',
          'property': 'Property',
          'retirement': 'Retirement',
          'insurance': 'Insurance',
        }),
        ..._ready('Investments & Savings'),
        ..._companies(stockBrokers.values.first),
        ..._companies(['Kuvera', 'smallcase', 'ET Money', 'Scripbox']),
        ..._banks,
      },
    ),
    (
      name: 'Credit Cards',
      logos: {
        ..._pictures(const {'credit_card': 'Credit card'}),
        ..._ready('Cards'),
        for (final name in _networks) 'brands/${serviceLogos[name]}': name,
        ..._companies([
          'HDFC Bank',
          'SBI Card',
          'ICICI Bank',
          'Axis Bank',
          'Kotak Mahindra Bank',
          'IndusInd Bank',
          'IDFC FIRST Bank',
          'RBL Bank',
          'Yes Bank',
          'AU Bank',
          'Federal Bank',
          'BOBCARD',
          'HSBC',
          'Standard Chartered',
          'Citibank',
          'CRED',
          'Kiwi',
        ]),
      },
    ),
    (
      name: 'Loans & Liabilities',
      logos: {
        ..._pictures(const {
          'loan': 'Loan',
          'home_loan': 'Home loan',
          'emi': 'EMI',
          'tax': 'Tax',
        }),
        ..._ready('Loans & EMIs'),
        ..._companies([
          'Bajaj Finserv',
          'Tata Capital',
          'Muthoot Finance',
          'Mahindra Finance',
          'L&T Finance',
          'Poonawalla Fincorp',
          'Piramal Finance',
          'Shriram Finance',
          'Cholamandalam',
          'IIFL Finance',
          'HDB Financial Services',
          'KreditBee',
          'Moneyview',
          'Aditya Birla Capital',
        ]),
        ..._banks,
      },
    ),
    (
      name: 'UPI',
      logos: {
        ..._pictures(const {'upi': 'UPI', 'transfer': 'Transfer'}),
        ..._ready('Payments & Transfers'),
        ..._companies([
          'BHIM',
          'Google Pay',
          'PhonePe',
          'Paytm',
          'Amazon Pay',
          'WhatsApp',
          'CRED',
          'Navi',
          'super.money',
          'MobiKwik',
          'Freecharge',
          'Tata Neu',
          'Kiwi',
          'POP UPI',
          'FamPay',
          'Jupiter',
          'Fi Money',
          'Niyo',
          'Samsung Pay',
          'Slice',
        ]),
      },
    ),
    (
      name: 'Other',
      logos: {
        ..._ready('Other & Adjustments'),
        ..._pictures(const {
          'family': 'Family',
          'baby': 'Baby',
          'pets': 'Pets',
          'gift': 'Gift',
          'party': 'Party',
          'festival': 'Festival',
          'worship': 'Worship',
          'donation': 'Donation',
          'flowers': 'Flowers',
          'music': 'Music',
          'games': 'Games',
          'sports': 'Sports',
          'other': 'Other',
          'uncategorized': 'Not sorted',
        }),
      },
    ),
  ];

  /// Every logo there is to choose, in its groups.
  static List<LogoGroup> groups({bool income = false}) => [
    (
      name: 'Transactions',
      logos: {if (income) ..._income, ..._expense, ..._income},
    ),
    (name: 'Stores & Services', logos: _stores),
    ..._other,
  ];

  @override
  State<LogoPicker> createState() => _LogoPickerState();
}

class _LogoPickerState extends State<LogoPicker> {
  static const _few = 23;
  late int _group = widget.stores ? 1 : 0;
  String _search = '';
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final groups = LogoPicker.groups(income: widget.income);
    final search = _search.trim().toLowerCase();
    final found = search.isEmpty
        ? groups[_group].logos
        : {
            for (final g in groups)
              for (final MapEntry(:key, :value) in g.logos.entries)
                if (value.toLowerCase().contains(search)) key: value,
          };
    final shown = _all ? found.entries : found.entries.take(_few);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          onChanged: (v) => setState(() => _search = v),
          decoration: const InputDecoration(
            hintText: 'Search logos',
            prefixIcon: Icon(Icons.search),
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        if (search.isEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final (i, g) in groups.indexed)
                ChoiceChip(
                  label: Text(g.name),
                  selected: i == _group,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() {
                    _group = i;
                    _all = false;
                  }),
                ),
            ],
          ),
        const SizedBox(height: 10),
        if (found.isEmpty)
          Text('No logo called "${_search.trim()}"', style: fadedText(context)),
        Wrap(
          spacing: 4,
          runSpacing: 10,
          children: [
            if (search.isEmpty) _tile(null, widget.automatic, 'By name'),
            for (final MapEntry(:key, :value) in shown) _tile(key, key, value),
          ],
        ),
        if (shown.length < found.length)
          TextButton(
            onPressed: () => setState(() => _all = true),
            child: Text('Show all ${found.length}'),
          ),
      ],
    );
  }

  Widget _tile(String? value, String? path, String label) {
    final cs = Theme.of(context).colorScheme;
    final selected = value == widget.selected;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => widget.onChanged(value),
        child: Container(
          width: 66,
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: selected ? cs.primary.withValues(alpha: 0.12) : null,
            border: Border.all(
              color: selected ? cs.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              LogoImage(path, name: widget.name, color: widget.color, size: 42),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Which colour something has in charts and bars.
class ColorChoice extends StatelessWidget {
  final Color selected;
  final ValueChanged<Color> onChanged;

  const ColorChoice({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  static const colors = <Color>[
    Color(0xFFE11D48), // Red
    Color(0xFFF97316), // Orange
    Color(0xFFF59E0B), // Amber
    Color(0xFFEAB308), // Yellow
    Color(0xFF84CC16), // Lime
    Color(0xFF22C55E), // Green
    Color(0xFF16A34A), // Emerald
    Color(0xFF14B8A6), // Teal
    Color(0xFF06B6D4), // Cyan
    Color(0xFF3B82F6), // Blue
    Color(0xFF6366F1), // Indigo
    Color(0xFF8B5CF6), // Violet
    Color(0xFFA855F7), // Purple
    Color(0xFFEC4899), // Pink
    Color(0xFFF43F5E), // Rose
    Color(0xFF78716C), // Warm Gray
    Color(0xFF6B7280), // Cool Gray
    Color(0xFF0F172A), // Slate Dark
    Color(0xFF92400E), // Brown
    Color(0xFF065F46), // Dark Green
  ];

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final color in colors)
        GestureDetector(
          onTap: () => onChanged(color),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: color == selected
                    ? Theme.of(context).colorScheme.onSurface
                    : Colors.transparent,
                width: 2.5,
              ),
            ),
            child: color == selected
                ? const Icon(Icons.check, color: Colors.white, size: 16)
                : null,
          ),
        ),
    ],
  );
}
