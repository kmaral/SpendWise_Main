import 'dart:async';
import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../widgets/empty_state.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';

class CategoriesScreen extends StatefulWidget {
  final String currency;

  const CategoriesScreen({super.key, required this.currency});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen>
    with SingleTickerProviderStateMixin {
  List<Category> _categories = [];
  StreamSubscription<List<Category>>? _categoriesSubscription;
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) setState(() {});
    });
    _setupRealtimeListeners();
    // Fallback one-shot load only if streams aren't available (e.g. Firebase
    // disabled). When streams are wired, their first emission fills the list.
    if (DataManager.watchCategories() == null) _load();
  }

  @override
  void dispose() {
    _categoriesSubscription?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  void _setupRealtimeListeners() {
    final categoriesStream = DataManager.watchCategories();
    if (categoriesStream != null) {
      _categoriesSubscription = categoriesStream.listen((categories) {
        if (mounted) {
          setState(() {
            _categories = categories;
          });
        }
      });
    }
  }

  Future<void> _load() async {
    final cats = await DataManager.getCategories();
    if (!mounted) return;
    setState(() => _categories = cats);
  }

  @override
  Widget build(BuildContext context) {
    final expenseCats = _categories.where((c) => c.type == 'expense').toList();
    final incomeCats = _categories.where((c) => c.type == 'income').toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Categories'),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white.withValues(alpha: 0.65),
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          tabs: [
            Tab(
              icon: const Icon(Icons.arrow_upward),
              text: 'Expense (${expenseCats.length})',
            ),
            Tab(
              icon: const Icon(Icons.arrow_downward),
              text: 'Income (${incomeCats.length})',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildCategoryList(expenseCats, 'expense'),
          _buildCategoryList(incomeCats, 'income'),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final activeType = _tabController.index == 0 ? 'expense' : 'income';
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => AddCategoryScreen(
                currency: widget.currency,
                initialType: activeType,
              ),
            ),
          );
          if (mounted) _load();
        },
        icon: const Icon(Icons.add),
        label: Text(
          'Add ${_tabController.index == 0 ? 'Expense' : 'Income'}',
        ),
      ),
    );
  }

  Widget _buildCategoryList(List<Category> cats, String type) {
    if (cats.isEmpty) {
      return Center(
        child: EmptyState(
          icon: type == 'expense' ? Icons.arrow_upward : Icons.arrow_downward,
          title: 'No ${type == 'expense' ? 'expense' : 'income'} categories yet',
          subtitle: 'Tap + to add one',
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: cats.length,
      itemBuilder: (context, i) {
        final cat = cats[i];
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: cat.colorData,
              child: Icon(cat.iconData, color: Colors.white),
            ),
            title: Text(cat.name),
            subtitle: Text(
              cat.budgetLimit != null
                  ? 'Budget: ${formatMoney(cat.budgetLimit!, widget.currency, decimals: 0)}'
                  : 'No budget set',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => EditCategoryScreen(
                          category: cat,
                          currency: widget.currency,
                        ),
                      ),
                    );
                    if (mounted) _load();
                  },
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => _delete(cat),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _delete(Category cat) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Category'),
        content: Text('Delete "${cat.name}"? This cannot be undone.'),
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

    if (!mounted || confirm != true) return;

    await DataManager.deleteCategory(cat.id);
    if (!mounted) return;
    setState(() => _categories.removeWhere((c) => c.id == cat.id));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Category "${cat.name}" deleted')),
    );
  }
}

class AddCategoryScreen extends StatefulWidget {
  final String currency;
  final String initialType;

  const AddCategoryScreen({
    super.key,
    required this.currency,
    this.initialType = 'expense',
  });

  @override
  State<AddCategoryScreen> createState() => _AddCategoryScreenState();
}

class _AddCategoryScreenState extends State<AddCategoryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  int _selectedIconCode = 0xe59c;
  int _selectedColorValue = 0xFF4CAF50;
  late String _type;
  bool _hasBudget = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _selectedIconCode = _kIconSections.first.icons.first.icon.codePoint;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add Category'),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Expense')),
                ButtonSegment(value: 'income', label: Text('Income')),
              ],
              selected: {_type},
              onSelectionChanged: (v) => setState(() => _type = v.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Category Name',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v?.isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            const Text(
              'Select Icon',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            _IconPickerWidget(
              selectedCode: _selectedIconCode,
              onSelect: (c) => setState(() => _selectedIconCode = c),
            ),
            const SizedBox(height: 20),
            const Text(
              'Select Color',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            _buildColorPicker(
              context,
              _selectedColorValue,
              (v) => setState(() => _selectedColorValue = v),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              title: const Text('Set Budget Limit'),
              value: _hasBudget,
              onChanged: (v) => setState(() => _hasBudget = v),
            ),
            if (_hasBudget) ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _budgetCtrl,
                decoration: InputDecoration(
                  labelText: 'Budget Limit',
                  border: const OutlineInputBorder(),
                  prefixText: widget.currency,
                ),
                keyboardType: TextInputType.number,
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
              onPressed: _save,
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(16)),
              child: const Text('Add Category'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    // Convert iconCode to icon name
    final iconName = _iconNameFromCode(_selectedIconCode);
    final colorHex =
        '#${(_selectedColorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

    final category = Category(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text,
      icon: iconName,
      color: colorHex,
      type: _type,
      iconCode: _selectedIconCode,
      colorValue: _selectedColorValue,
      budgetLimit: _hasBudget ? double.tryParse(_budgetCtrl.text) : null,
      createdAt: DateTime.now(),
    );

    final categories = await DataManager.getCategories();
    categories.add(category);
    await DataManager.saveCategories(categories);

    if (mounted) Navigator.pop(context);
  }
}

class EditCategoryScreen extends StatefulWidget {
  final Category category;
  final String currency;

  const EditCategoryScreen({
    super.key,
    required this.category,
    required this.currency,
  });

  @override
  State<EditCategoryScreen> createState() => _EditCategoryScreenState();
}

class _EditCategoryScreenState extends State<EditCategoryScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _budgetCtrl;
  late int _selectedIconCode;
  late int _selectedColorValue;
  late String _type;
  late bool _hasBudget;

  // icon + color options are shared top-level constants

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.category.name);
    _budgetCtrl = TextEditingController(
      text: editableNumber(widget.category.budgetLimit),
    );
    _selectedIconCode = widget.category.iconCode ?? Icons.category.codePoint;
    _selectedColorValue = widget.category.colorValue ?? 0xFF2196F3;
    _type = widget.category.type;
    _hasBudget = widget.category.budgetLimit != null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Category'),
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Expense')),
                ButtonSegment(value: 'income', label: Text('Income')),
              ],
              selected: {_type},
              onSelectionChanged: (v) => setState(() => _type = v.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Category Name',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v?.isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            const Text(
              'Select Icon',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            _IconPickerWidget(
              selectedCode: _selectedIconCode,
              onSelect: (c) => setState(() => _selectedIconCode = c),
            ),
            const SizedBox(height: 20),
            const Text(
              'Select Color',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            _buildColorPicker(
              context,
              _selectedColorValue,
              (v) => setState(() => _selectedColorValue = v),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              title: const Text('Set Budget Limit'),
              value: _hasBudget,
              onChanged: (v) => setState(() => _hasBudget = v),
            ),
            if (_hasBudget) ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _budgetCtrl,
                decoration: InputDecoration(
                  labelText: 'Budget Limit',
                  border: const OutlineInputBorder(),
                  prefixText: widget.currency,
                ),
                keyboardType: TextInputType.number,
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
              onPressed: _update,
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.all(16)),
              child: const Text('Update Category'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _update() async {
    if (!_formKey.currentState!.validate()) return;

    // Convert iconCode to icon name
    final iconName = _iconNameFromCode(_selectedIconCode);
    final colorHex =
        '#${(_selectedColorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

    final updated = widget.category.copyWith(
      name: _nameCtrl.text,
      icon: iconName,
      color: colorHex,
      type: _type,
      iconCode: _selectedIconCode,
      colorValue: _selectedColorValue,
      budgetLimit: _hasBudget ? double.tryParse(_budgetCtrl.text) : null,
      clearBudget: !_hasBudget,
      updatedAt: DateTime.now(),
    );

    final categories = await DataManager.getCategories();
    final index = categories.indexWhere((c) => c.id == widget.category.id);
    categories[index] = updated;
    await DataManager.saveCategories(categories);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Category "${updated.name}" updated')),
      );
      Navigator.pop(context);
    }
  }
}

// ── Shared icon/color data ───────────────────────────────────────────────────

class _IconDef {
  final IconData icon;
  final String label;
  const _IconDef(this.icon, this.label);
}

class _IconSection {
  final String label;
  final List<_IconDef> icons;
  const _IconSection(this.label, this.icons);
}

const _kIconSections = <_IconSection>[
  _IconSection('🇮🇳 India', [
    _IconDef(Icons.electric_rickshaw, 'Auto Rickshaw'),
    _IconDef(Icons.local_florist, 'Puja / Flowers'),
    _IconDef(Icons.flare, 'Diwali / Deepam'),
    _IconDef(Icons.fireplace, 'Havan / Holi'),
    _IconDef(Icons.diamond, 'Jewellery / Gold'),
    _IconDef(Icons.grain, 'Ration / Grains'),
    _IconDef(Icons.emoji_food_beverage, 'Chai'),
    _IconDef(Icons.brightness_7, 'Festival Lights'),
    _IconDef(Icons.auto_awesome, 'Auspicious / Puja'),
    _IconDef(Icons.water, 'Water Supply'),
    _IconDef(Icons.wb_sunny, 'Pongal / Surya'),
    _IconDef(Icons.nightlight_round, 'Eid / Moon'),
    _IconDef(Icons.local_activity, 'Tickets / Events'),
    _IconDef(Icons.colorize, 'Holi / Colours'),
  ]),
  _IconSection('🍽 Food & Dining', [
    _IconDef(Icons.restaurant, 'Restaurant'),
    _IconDef(Icons.fastfood, 'Fast Food'),
    _IconDef(Icons.local_cafe, 'Cafe'),
    _IconDef(Icons.local_pizza, 'Pizza'),
    _IconDef(Icons.lunch_dining, 'Lunch'),
    _IconDef(Icons.dinner_dining, 'Dinner'),
    _IconDef(Icons.ramen_dining, 'Ramen'),
    _IconDef(Icons.bakery_dining, 'Bakery'),
    _IconDef(Icons.local_bar, 'Bar'),
    _IconDef(Icons.wine_bar, 'Wine'),
    _IconDef(Icons.icecream, 'Ice Cream'),
    _IconDef(Icons.set_meal, 'Meal'),
    _IconDef(Icons.kitchen, 'Kitchen'),
    _IconDef(Icons.local_drink, 'Drinks'),
  ]),
  _IconSection('🛍 Shopping', [
    _IconDef(Icons.shopping_cart, 'Shopping Cart'),
    _IconDef(Icons.shopping_bag, 'Shopping Bag'),
    _IconDef(Icons.store, 'Store'),
    _IconDef(Icons.storefront, 'Storefront'),
    _IconDef(Icons.local_grocery_store, 'Grocery'),
    _IconDef(Icons.local_mall, 'Mall'),
    _IconDef(Icons.sell, 'Sell'),
    _IconDef(Icons.redeem, 'Redeem'),
    _IconDef(Icons.discount, 'Discount'),
    _IconDef(Icons.loyalty, 'Loyalty'),
    _IconDef(Icons.card_giftcard, 'Gift Card'),
    _IconDef(Icons.receipt_long, 'Receipt'),
  ]),
  _IconSection('🚗 Transport', [
    _IconDef(Icons.directions_car, 'Car'),
    _IconDef(Icons.local_gas_station, 'Gas Station'),
    _IconDef(Icons.local_taxi, 'Taxi'),
    _IconDef(Icons.directions_bus, 'Bus'),
    _IconDef(Icons.directions_subway, 'Metro'),
    _IconDef(Icons.train, 'Train'),
    _IconDef(Icons.two_wheeler, 'Motorbike'),
    _IconDef(Icons.directions_bike, 'Cycle'),
    _IconDef(Icons.flight, 'Flight'),
    _IconDef(Icons.electric_car, 'EV'),
    _IconDef(Icons.commute, 'Commute'),
    _IconDef(Icons.toll, 'Toll'),
    _IconDef(Icons.local_parking, 'Parking'),
    _IconDef(Icons.airport_shuttle, 'Shuttle'),
  ]),
  _IconSection('🏠 Housing', [
    _IconDef(Icons.home, 'Home'),
    _IconDef(Icons.house, 'House'),
    _IconDef(Icons.apartment, 'Apartment'),
    _IconDef(Icons.villa, 'Villa'),
    _IconDef(Icons.chair, 'Furniture'),
    _IconDef(Icons.bed, 'Bedroom'),
    _IconDef(Icons.bathroom, 'Bathroom'),
    _IconDef(Icons.garage, 'Garage'),
    _IconDef(Icons.construction, 'Construction'),
    _IconDef(Icons.handyman, 'Repairs'),
    _IconDef(Icons.plumbing, 'Plumbing'),
    _IconDef(Icons.local_laundry_service, 'Laundry'),
    _IconDef(Icons.countertops, 'Countertop'),
    _IconDef(Icons.yard, 'Garden'),
  ]),
  _IconSection('🎭 Entertainment', [
    _IconDef(Icons.movie, 'Movie'),
    _IconDef(Icons.theater_comedy, 'Theater'),
    _IconDef(Icons.music_note, 'Music'),
    _IconDef(Icons.headphones, 'Headphones'),
    _IconDef(Icons.sports_soccer, 'Football'),
    _IconDef(Icons.sports_basketball, 'Basketball'),
    _IconDef(Icons.sports_cricket, 'Cricket'),
    _IconDef(Icons.fitness_center, 'Gym'),
    _IconDef(Icons.pool, 'Swimming'),
    _IconDef(Icons.videogame_asset, 'Gaming'),
    _IconDef(Icons.celebration, 'Party'),
    _IconDef(Icons.nightlife, 'Nightlife'),
    _IconDef(Icons.beach_access, 'Beach'),
    _IconDef(Icons.attractions, 'Attractions'),
    _IconDef(Icons.piano, 'Music Class'),
    _IconDef(Icons.palette, 'Art'),
  ]),
  _IconSection('🏥 Health & Wellness', [
    _IconDef(Icons.medical_services, 'Medical'),
    _IconDef(Icons.local_hospital, 'Hospital'),
    _IconDef(Icons.medication, 'Medicine'),
    _IconDef(Icons.vaccines, 'Vaccine'),
    _IconDef(Icons.spa, 'Spa'),
    _IconDef(Icons.self_improvement, 'Meditation'),
    _IconDef(Icons.psychology, 'Mental Health'),
    _IconDef(Icons.favorite, 'Health'),
    _IconDef(Icons.monitor_heart, 'Heart'),
    _IconDef(Icons.healing, 'Dental'),
    _IconDef(Icons.visibility, 'Vision'),
    _IconDef(Icons.baby_changing_station, 'Baby'),
  ]),
  _IconSection('📚 Education', [
    _IconDef(Icons.school, 'School'),
    _IconDef(Icons.book, 'Book'),
    _IconDef(Icons.library_books, 'Library'),
    _IconDef(Icons.science, 'Science'),
    _IconDef(Icons.calculate, 'Math'),
    _IconDef(Icons.auto_stories, 'Stories'),
    _IconDef(Icons.menu_book, 'Textbook'),
    _IconDef(Icons.biotech, 'Research'),
    _IconDef(Icons.code, 'Coding'),
    _IconDef(Icons.architecture, 'Design'),
  ]),
  _IconSection('💰 Finance', [
    _IconDef(Icons.account_balance, 'Bank'),
    _IconDef(Icons.savings, 'Savings'),
    _IconDef(Icons.attach_money, 'Money'),
    _IconDef(Icons.wallet, 'Wallet'),
    _IconDef(Icons.credit_card, 'Credit Card'),
    _IconDef(Icons.receipt, 'Receipt'),
    _IconDef(Icons.payments, 'Payments'),
    _IconDef(Icons.currency_rupee, 'Rupee'),
    _IconDef(Icons.trending_up, 'Investment'),
    _IconDef(Icons.percent, 'Interest'),
    _IconDef(Icons.request_quote, 'Quote'),
    _IconDef(Icons.price_check, 'Price'),
    _IconDef(Icons.currency_exchange, 'Exchange'),
    _IconDef(Icons.account_balance_wallet, 'Wallet'),
  ]),
  _IconSection('👤 Personal', [
    _IconDef(Icons.checkroom, 'Clothing'),
    _IconDef(Icons.content_cut, 'Haircut'),
    _IconDef(Icons.face_retouching_natural, 'Beauty'),
    _IconDef(Icons.person, 'Personal'),
    _IconDef(Icons.group, 'Friends'),
    _IconDef(Icons.child_care, 'Child Care'),
    _IconDef(Icons.elderly, 'Elderly'),
    _IconDef(Icons.pets, 'Pets'),
    _IconDef(Icons.cake, 'Birthday'),
    _IconDef(Icons.volunteer_activism, 'Donation'),
    _IconDef(Icons.card_giftcard, 'Gift'),
    _IconDef(Icons.watch, 'Watch'),
  ]),
  _IconSection('⚡ Utilities & Bills', [
    _IconDef(Icons.electric_bolt, 'Electricity'),
    _IconDef(Icons.water_drop, 'Water'),
    _IconDef(Icons.gas_meter, 'Gas'),
    _IconDef(Icons.wifi, 'Internet'),
    _IconDef(Icons.phone_android, 'Mobile'),
    _IconDef(Icons.phone, 'Landline'),
    _IconDef(Icons.tv, 'TV'),
    _IconDef(Icons.computer, 'Computer'),
    _IconDef(Icons.router, 'Router'),
    _IconDef(Icons.security, 'Security'),
    _IconDef(Icons.print, 'Print'),
    _IconDef(Icons.notifications, 'Subscriptions'),
  ]),
  _IconSection('💼 Work & Business', [
    _IconDef(Icons.work, 'Work'),
    _IconDef(Icons.business, 'Business'),
    _IconDef(Icons.business_center, 'Briefcase'),
    _IconDef(Icons.meeting_room, 'Meeting'),
    _IconDef(Icons.handshake, 'Partnership'),
    _IconDef(Icons.analytics, 'Analytics'),
    _IconDef(Icons.campaign, 'Marketing'),
    _IconDef(Icons.real_estate_agent, 'Real Estate'),
    _IconDef(Icons.corporate_fare, 'Corporate'),
    _IconDef(Icons.assignment, 'Assignment'),
    _IconDef(Icons.timeline, 'Timeline'),
    _IconDef(Icons.manage_accounts, 'Accounts'),
  ]),
  _IconSection('📈 Income', [
    _IconDef(Icons.trending_up, 'Salary'),
    _IconDef(Icons.currency_rupee, 'Income'),
    _IconDef(Icons.show_chart, 'Returns'),
    _IconDef(Icons.account_balance_wallet, 'Earnings'),
    _IconDef(Icons.payments, 'Received'),
    _IconDef(Icons.stars, 'Bonus'),
    _IconDef(Icons.emoji_events, 'Award'),
    _IconDef(Icons.workspace_premium, 'Premium'),
    _IconDef(Icons.monetization_on, 'Revenue'),
    _IconDef(Icons.sell, 'Sales'),
    _IconDef(Icons.agriculture, 'Agriculture'),
  ]),
  _IconSection('✈ Travel & Outdoors', [
    _IconDef(Icons.hotel, 'Hotel'),
    _IconDef(Icons.luggage, 'Luggage'),
    _IconDef(Icons.map, 'Map'),
    _IconDef(Icons.explore, 'Explore'),
    _IconDef(Icons.terrain, 'Hiking'),
    _IconDef(Icons.directions_boat, 'Boat'),
    _IconDef(Icons.cabin, 'Cabin'),
    _IconDef(Icons.nature, 'Nature'),
    _IconDef(Icons.park, 'Park'),
    _IconDef(Icons.photo_camera, 'Photography'),
    _IconDef(Icons.travel_explore, 'Travel'),
    _IconDef(Icons.language, 'International'),
  ]),
  _IconSection('🏛 Social & Community', [
    _IconDef(Icons.church, 'Church'),
    _IconDef(Icons.temple_hindu, 'Temple'),
    _IconDef(Icons.mosque, 'Mosque'),
    _IconDef(Icons.people, 'Community'),
    _IconDef(Icons.family_restroom, 'Family'),
    _IconDef(Icons.local_police, 'Safety'),
    _IconDef(Icons.accessibility, 'Accessibility'),
    _IconDef(Icons.sports_kabaddi, 'Kabaddi'),
    _IconDef(Icons.flag, 'National'),
    _IconDef(Icons.public, 'Social'),
    _IconDef(Icons.category, 'Other'),
  ]),
];

// Expanded color palette — 20 colors covering warm, cool, neutral tones
const _kColorOptions = <Color>[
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

// ── Icon name lookup (used by both Add and Edit screens) ────────────────────

String _iconNameFromCode(int code) {
  for (final section in _kIconSections) {
    for (final def in section.icons) {
      if (def.icon.codePoint == code) return def.label.replaceAll(' ', '');
    }
  }
  return 'Category';
}

// ── Icon picker widget (collapsible sections) ────────────────────────────────

class _IconPickerWidget extends StatefulWidget {
  final int selectedCode;
  final void Function(int) onSelect;

  const _IconPickerWidget({
    required this.selectedCode,
    required this.onSelect,
  });

  @override
  State<_IconPickerWidget> createState() => _IconPickerWidgetState();
}

class _IconPickerWidgetState extends State<_IconPickerWidget> {
  late final List<bool> _expanded;

  @override
  void initState() {
    super.initState();
    // All collapsed except the section that already contains the selected icon
    _expanded = List.generate(_kIconSections.length, (i) {
      return _kIconSections[i].icons
          .any((d) => d.icon.codePoint == widget.selectedCode);
    });
    // If no section matched (new form, default icon), collapse all
    if (!_expanded.contains(true)) {
      for (int i = 0; i < _expanded.length; i++) {
        _expanded[i] = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(_kIconSections.length, (i) {
        final section = _kIconSections[i];
        final isOpen = _expanded[i];
        // Check if this section has the selected icon
        final hasSelected = section.icons
            .any((d) => d.icon.codePoint == widget.selectedCode);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Section header ──────────────────────────────────────────
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() => _expanded[i] = !_expanded[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        section.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: hasSelected
                              ? cs.primary
                              : cs.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ),
                    if (hasSelected && !isOpen)
                      Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Selected',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: cs.primary,
                          ),
                        ),
                      ),
                    Icon(
                      isOpen
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 20,
                      color: cs.onSurface.withValues(alpha: 0.5),
                    ),
                  ],
                ),
              ),
            ),
            // ── Icons grid (shown only when expanded) ───────────────────
            if (isOpen)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 10,
                  children: section.icons.map((def) {
                    final selected =
                        widget.selectedCode == def.icon.codePoint;
                    return GestureDetector(
                      onTap: () => widget.onSelect(def.icon.codePoint),
                      child: SizedBox(
                        width: 52,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: selected
                                    ? cs.primary
                                    : cs.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(10),
                                border: selected
                                    ? Border.all(
                                        color: cs.primary
                                            .withValues(alpha: 0.4),
                                        width: 2,
                                      )
                                    : Border.all(color: cs.outlineVariant),
                                boxShadow: selected
                                    ? [
                                        BoxShadow(
                                          color: cs.primary
                                              .withValues(alpha: 0.3),
                                          blurRadius: 6,
                                          offset: const Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Icon(
                                def.icon,
                                size: 22,
                                color: selected
                                    ? Colors.white
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              def.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                                color: selected
                                    ? cs.primary
                                    : cs.onSurface.withValues(alpha: 0.55),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.5)),
          ],
        );
      }),
    );
  }
}

// ── Shared color picker widget ───────────────────────────────────────────────

Widget _buildColorPicker(
  BuildContext context,
  int selectedColorValue,
  void Function(int) onSelect,
) {
  return Wrap(
    spacing: 10,
    runSpacing: 10,
    children: _kColorOptions.map((color) {
      final selected = selectedColorValue == color.toARGB32();
      return GestureDetector(
        onTap: () => onSelect(color.toARGB32()),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.onSurface
                  : Colors.transparent,
              width: 2.5,
            ),
            boxShadow: selected
                ? [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6)]
                : null,
          ),
          child: selected
              ? const Icon(Icons.check, color: Colors.white, size: 18)
              : null,
        ),
      );
    }).toList(),
  );
}
