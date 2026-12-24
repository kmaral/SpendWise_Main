import 'package:flutter/material.dart';

class Category {
  String id;
  String name;
  String icon; // Icon name as string (e.g., "UtensilsCrossed", "Briefcase")
  String color; // Hex color string (e.g., "#f97316")
  String type; // 'income' or 'expense'
  double? budgetLimit; // Optional budget limit (for local use)
  DateTime? createdAt;
  DateTime? updatedAt;
  String? profileId; // User who created this category
  String? groupId; // Group this category belongs to

  // Backward compatibility: store old format
  int? iconCode;
  int? colorValue;

  Category({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    this.type = 'expense',
    this.budgetLimit,
    this.createdAt,
    this.updatedAt,
    this.iconCode,
    this.colorValue,
    this.profileId,
    this.groupId,
  });

  // Getters for UI
  IconData get iconData {
    if (iconCode != null) {
      // Look up the icon in the explicit const map so tree-shaking still works.
      final known = _kCategoryIconMap[iconCode!];
      if (known != null) return known;
      // The built-in categories carry codes from an older icon font, so fall
      // through to the icon's name for those.
    }

    // Try to parse icon string to IconData
    final iconMap = {
      'ShoppingCart': Icons.shopping_cart,
      'ShoppingBag': Icons.shopping_bag,
      'Store': Icons.store,
      'Restaurant': Icons.restaurant,
      'UtensilsCrossed': Icons.restaurant,
      'FastFood': Icons.fastfood,
      'Cafe': Icons.local_cafe,
      'Pizza': Icons.local_pizza,
      'Lunch': Icons.lunch_dining,
      'Dinner': Icons.dinner_dining,
      'Home': Icons.home,
      'House': Icons.house,
      'Apartment': Icons.apartment,
      'Car': Icons.directions_car,
      'GasStation': Icons.local_gas_station,
      'Taxi': Icons.local_taxi,
      'Bus': Icons.directions_bus,
      'Subway': Icons.directions_subway,
      'Train': Icons.train,
      'Bike': Icons.two_wheeler,
      'Movie': Icons.movie,
      'Theater': Icons.theater_comedy,
      'Music': Icons.music_note,
      'Sports': Icons.sports_soccer,
      'Fitness': Icons.fitness_center,
      'MedicalServices': Icons.medical_services,
      'Hospital': Icons.local_hospital,
      'Medication': Icons.medication,
      'School': Icons.school,
      'Book': Icons.book,
      'Library': Icons.library_books,
      'Flight': Icons.flight,
      'Hotel': Icons.hotel,
      'Luggage': Icons.luggage,
      'Phone': Icons.phone,
      'Mobile': Icons.phone_android,
      'Internet': Icons.wifi,
      'TV': Icons.tv,
      'Computer': Icons.computer,
      'Electricity': Icons.electric_bolt,
      'Water': Icons.water_drop,
      'Laundry': Icons.local_laundry_service,
      'Pets': Icons.pets,
      'ChildCare': Icons.child_care,
      'Gifts': Icons.cake,
      'Clothing': Icons.checkroom,
      'Beauty': Icons.spa,
      'Haircut': Icons.content_cut,
      'Work': Icons.work,
      'Briefcase': Icons.work,
      'Business': Icons.business,
      'Bank': Icons.account_balance,
      'Savings': Icons.savings,
      'Money': Icons.attach_money,
      'Wallet': Icons.wallet,
      'CreditCard': Icons.credit_card,
      'Receipt': Icons.receipt,
      'Laptop': Icons.computer,
      'TrendingUp': Icons.trending_up,
      'Gift': Icons.card_giftcard,
      'Stars': Icons.stars,
      'Refund': Icons.currency_exchange,
      'CompareArrows': Icons.compare_arrows,
      'AttachMoney': Icons.attach_money,
      'Category': Icons.category,
    };

    return iconMap[icon] ?? Icons.category;
  }

  Color get colorData {
    // Parse hex color string
    if (colorValue != null) {
      return Color(colorValue!);
    }

    try {
      final hexColor = color.replaceAll('#', '');
      return Color(int.parse('FF$hexColor', radix: 16));
    } catch (e) {
      return Colors.blue;
    }
  }

  Category copyWith({
    String? id,
    String? name,
    String? icon,
    String? color,
    String? type,
    double? budgetLimit,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? iconCode,
    int? colorValue,
    String? profileId,
    String? groupId,
    bool clearBudget = false,
  }) {
    return Category(
      id: id ?? this.id,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      type: type ?? this.type,
      budgetLimit: clearBudget ? null : (budgetLimit ?? this.budgetLimit),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      iconCode: iconCode ?? this.iconCode,
      colorValue: colorValue ?? this.colorValue,
      profileId: profileId ?? this.profileId,
      groupId: groupId ?? this.groupId,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    'color': color,
    'type': type,
    if (budgetLimit != null) 'budgetLimit': budgetLimit,
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    if (profileId != null) 'profileId': profileId,
    if (groupId != null) 'groupId': groupId,
    // Include old format for backward compatibility
    if (iconCode != null) 'iconCode': iconCode,
    if (colorValue != null) 'colorValue': colorValue,
  };

  factory Category.fromJson(Map<String, dynamic> json) {
    // Always read every field that exists — no format detection.
    // toJson writes both icon/color AND iconCode/colorValue, so the old
    // hasNewFormat branch was silently dropping iconCode on every load.
    final iconCodeVal = json['iconCode'] as int?;
    final colorValueVal = json['colorValue'] as int?;

    // Derive icon string: prefer explicit field, fall back for legacy records
    // that only had iconCode with no icon string.
    final String iconStr;
    if (json.containsKey('icon') && json['icon'] != null) {
      iconStr = json['icon'] as String;
    } else {
      iconStr = 'Category';
    }

    // Derive color string: prefer explicit field, synthesise from colorValue
    // for records that pre-date the hex color field.
    final String colorStr;
    if (json.containsKey('color') && json['color'] != null) {
      colorStr = json['color'] as String;
    } else if (colorValueVal != null) {
      colorStr =
          '#${(colorValueVal & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    } else {
      colorStr = '#2196F3';
    }

    return Category(
      id: json['id'] as String,
      name: json['name'] as String,
      icon: iconStr,
      color: colorStr,
      type: json['type'] as String? ?? 'expense',
      budgetLimit: json['budgetLimit'] != null
          ? (json['budgetLimit'] as num).toDouble()
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : null,
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : null,
      iconCode: iconCodeVal,
      colorValue: colorValueVal,
      profileId: json['profileId'] as String?,
      groupId: json['groupId'] as String?,
    );
  }
}

// Explicit const map — every Icons.xxx reference here is visible to Flutter's
// tree-shaker at compile time, so only these icons are bundled in the font.
// Keep in sync with _kIconSections in categories_screens.dart.
final _kCategoryIconMap = <int, IconData>{
  // 🇮🇳 India
  Icons.electric_rickshaw.codePoint: Icons.electric_rickshaw,
  Icons.local_florist.codePoint: Icons.local_florist,
  Icons.flare.codePoint: Icons.flare,
  Icons.fireplace.codePoint: Icons.fireplace,
  Icons.diamond.codePoint: Icons.diamond,
  Icons.grain.codePoint: Icons.grain,
  Icons.emoji_food_beverage.codePoint: Icons.emoji_food_beverage,
  Icons.brightness_7.codePoint: Icons.brightness_7,
  Icons.auto_awesome.codePoint: Icons.auto_awesome,
  Icons.water.codePoint: Icons.water,
  Icons.wb_sunny.codePoint: Icons.wb_sunny,
  Icons.nightlight_round.codePoint: Icons.nightlight_round,
  Icons.local_activity.codePoint: Icons.local_activity,
  Icons.colorize.codePoint: Icons.colorize,
  // 🍽 Food & Dining
  Icons.restaurant.codePoint: Icons.restaurant,
  Icons.fastfood.codePoint: Icons.fastfood,
  Icons.local_cafe.codePoint: Icons.local_cafe,
  Icons.local_pizza.codePoint: Icons.local_pizza,
  Icons.lunch_dining.codePoint: Icons.lunch_dining,
  Icons.dinner_dining.codePoint: Icons.dinner_dining,
  Icons.ramen_dining.codePoint: Icons.ramen_dining,
  Icons.bakery_dining.codePoint: Icons.bakery_dining,
  Icons.local_bar.codePoint: Icons.local_bar,
  Icons.wine_bar.codePoint: Icons.wine_bar,
  Icons.icecream.codePoint: Icons.icecream,
  Icons.set_meal.codePoint: Icons.set_meal,
  Icons.kitchen.codePoint: Icons.kitchen,
  Icons.local_drink.codePoint: Icons.local_drink,
  // 🛍 Shopping
  Icons.shopping_cart.codePoint: Icons.shopping_cart,
  Icons.shopping_bag.codePoint: Icons.shopping_bag,
  Icons.store.codePoint: Icons.store,
  Icons.storefront.codePoint: Icons.storefront,
  Icons.local_grocery_store.codePoint: Icons.local_grocery_store,
  Icons.local_mall.codePoint: Icons.local_mall,
  Icons.sell.codePoint: Icons.sell,
  Icons.redeem.codePoint: Icons.redeem,
  Icons.discount.codePoint: Icons.discount,
  Icons.loyalty.codePoint: Icons.loyalty,
  Icons.card_giftcard.codePoint: Icons.card_giftcard,
  Icons.receipt_long.codePoint: Icons.receipt_long,
  // 🚗 Transport
  Icons.directions_car.codePoint: Icons.directions_car,
  Icons.local_gas_station.codePoint: Icons.local_gas_station,
  Icons.local_taxi.codePoint: Icons.local_taxi,
  Icons.directions_bus.codePoint: Icons.directions_bus,
  Icons.directions_subway.codePoint: Icons.directions_subway,
  Icons.train.codePoint: Icons.train,
  Icons.two_wheeler.codePoint: Icons.two_wheeler,
  Icons.directions_bike.codePoint: Icons.directions_bike,
  Icons.flight.codePoint: Icons.flight,
  Icons.electric_car.codePoint: Icons.electric_car,
  Icons.commute.codePoint: Icons.commute,
  Icons.toll.codePoint: Icons.toll,
  Icons.local_parking.codePoint: Icons.local_parking,
  Icons.airport_shuttle.codePoint: Icons.airport_shuttle,
  // 🏠 Housing
  Icons.home.codePoint: Icons.home,
  Icons.house.codePoint: Icons.house,
  Icons.apartment.codePoint: Icons.apartment,
  Icons.villa.codePoint: Icons.villa,
  Icons.chair.codePoint: Icons.chair,
  Icons.bed.codePoint: Icons.bed,
  Icons.bathroom.codePoint: Icons.bathroom,
  Icons.garage.codePoint: Icons.garage,
  Icons.construction.codePoint: Icons.construction,
  Icons.handyman.codePoint: Icons.handyman,
  Icons.plumbing.codePoint: Icons.plumbing,
  Icons.local_laundry_service.codePoint: Icons.local_laundry_service,
  Icons.countertops.codePoint: Icons.countertops,
  Icons.yard.codePoint: Icons.yard,
  // 🎭 Entertainment
  Icons.movie.codePoint: Icons.movie,
  Icons.theater_comedy.codePoint: Icons.theater_comedy,
  Icons.music_note.codePoint: Icons.music_note,
  Icons.headphones.codePoint: Icons.headphones,
  Icons.sports_soccer.codePoint: Icons.sports_soccer,
  Icons.sports_basketball.codePoint: Icons.sports_basketball,
  Icons.sports_cricket.codePoint: Icons.sports_cricket,
  Icons.fitness_center.codePoint: Icons.fitness_center,
  Icons.pool.codePoint: Icons.pool,
  Icons.videogame_asset.codePoint: Icons.videogame_asset,
  Icons.celebration.codePoint: Icons.celebration,
  Icons.nightlife.codePoint: Icons.nightlife,
  Icons.beach_access.codePoint: Icons.beach_access,
  Icons.attractions.codePoint: Icons.attractions,
  Icons.piano.codePoint: Icons.piano,
  Icons.palette.codePoint: Icons.palette,
  // 🏥 Health & Wellness
  Icons.medical_services.codePoint: Icons.medical_services,
  Icons.local_hospital.codePoint: Icons.local_hospital,
  Icons.medication.codePoint: Icons.medication,
  Icons.vaccines.codePoint: Icons.vaccines,
  Icons.spa.codePoint: Icons.spa,
  Icons.self_improvement.codePoint: Icons.self_improvement,
  Icons.psychology.codePoint: Icons.psychology,
  Icons.favorite.codePoint: Icons.favorite,
  Icons.monitor_heart.codePoint: Icons.monitor_heart,
  Icons.healing.codePoint: Icons.healing,
  Icons.visibility.codePoint: Icons.visibility,
  Icons.baby_changing_station.codePoint: Icons.baby_changing_station,
  // 📚 Education
  Icons.school.codePoint: Icons.school,
  Icons.book.codePoint: Icons.book,
  Icons.library_books.codePoint: Icons.library_books,
  Icons.science.codePoint: Icons.science,
  Icons.calculate.codePoint: Icons.calculate,
  Icons.auto_stories.codePoint: Icons.auto_stories,
  Icons.menu_book.codePoint: Icons.menu_book,
  Icons.biotech.codePoint: Icons.biotech,
  Icons.code.codePoint: Icons.code,
  Icons.architecture.codePoint: Icons.architecture,
  // 💰 Finance
  Icons.account_balance.codePoint: Icons.account_balance,
  Icons.savings.codePoint: Icons.savings,
  Icons.attach_money.codePoint: Icons.attach_money,
  Icons.wallet.codePoint: Icons.wallet,
  Icons.credit_card.codePoint: Icons.credit_card,
  Icons.receipt.codePoint: Icons.receipt,
  Icons.payments.codePoint: Icons.payments,
  Icons.currency_rupee.codePoint: Icons.currency_rupee,
  Icons.trending_up.codePoint: Icons.trending_up,
  Icons.percent.codePoint: Icons.percent,
  Icons.request_quote.codePoint: Icons.request_quote,
  Icons.price_check.codePoint: Icons.price_check,
  Icons.currency_exchange.codePoint: Icons.currency_exchange,
  Icons.account_balance_wallet.codePoint: Icons.account_balance_wallet,
  // 👤 Personal
  Icons.checkroom.codePoint: Icons.checkroom,
  Icons.content_cut.codePoint: Icons.content_cut,
  Icons.face_retouching_natural.codePoint: Icons.face_retouching_natural,
  Icons.person.codePoint: Icons.person,
  Icons.group.codePoint: Icons.group,
  Icons.child_care.codePoint: Icons.child_care,
  Icons.elderly.codePoint: Icons.elderly,
  Icons.pets.codePoint: Icons.pets,
  Icons.cake.codePoint: Icons.cake,
  Icons.volunteer_activism.codePoint: Icons.volunteer_activism,
  Icons.watch.codePoint: Icons.watch,
  // ⚡ Utilities & Bills
  Icons.electric_bolt.codePoint: Icons.electric_bolt,
  Icons.water_drop.codePoint: Icons.water_drop,
  Icons.gas_meter.codePoint: Icons.gas_meter,
  Icons.wifi.codePoint: Icons.wifi,
  Icons.phone_android.codePoint: Icons.phone_android,
  Icons.phone.codePoint: Icons.phone,
  Icons.tv.codePoint: Icons.tv,
  Icons.computer.codePoint: Icons.computer,
  Icons.router.codePoint: Icons.router,
  Icons.security.codePoint: Icons.security,
  Icons.print.codePoint: Icons.print,
  Icons.notifications.codePoint: Icons.notifications,
  // 💼 Work & Business
  Icons.work.codePoint: Icons.work,
  Icons.business.codePoint: Icons.business,
  Icons.business_center.codePoint: Icons.business_center,
  Icons.meeting_room.codePoint: Icons.meeting_room,
  Icons.handshake.codePoint: Icons.handshake,
  Icons.analytics.codePoint: Icons.analytics,
  Icons.campaign.codePoint: Icons.campaign,
  Icons.real_estate_agent.codePoint: Icons.real_estate_agent,
  Icons.corporate_fare.codePoint: Icons.corporate_fare,
  Icons.assignment.codePoint: Icons.assignment,
  Icons.timeline.codePoint: Icons.timeline,
  Icons.manage_accounts.codePoint: Icons.manage_accounts,
  // 📈 Income
  Icons.show_chart.codePoint: Icons.show_chart,
  Icons.stars.codePoint: Icons.stars,
  Icons.emoji_events.codePoint: Icons.emoji_events,
  Icons.workspace_premium.codePoint: Icons.workspace_premium,
  Icons.monetization_on.codePoint: Icons.monetization_on,
  Icons.agriculture.codePoint: Icons.agriculture,
  // ✈ Travel & Outdoors
  Icons.hotel.codePoint: Icons.hotel,
  Icons.luggage.codePoint: Icons.luggage,
  Icons.map.codePoint: Icons.map,
  Icons.explore.codePoint: Icons.explore,
  Icons.terrain.codePoint: Icons.terrain,
  Icons.directions_boat.codePoint: Icons.directions_boat,
  Icons.cabin.codePoint: Icons.cabin,
  Icons.nature.codePoint: Icons.nature,
  Icons.park.codePoint: Icons.park,
  Icons.photo_camera.codePoint: Icons.photo_camera,
  Icons.travel_explore.codePoint: Icons.travel_explore,
  Icons.language.codePoint: Icons.language,
  // 🏛 Social & Community
  Icons.church.codePoint: Icons.church,
  Icons.temple_hindu.codePoint: Icons.temple_hindu,
  Icons.mosque.codePoint: Icons.mosque,
  Icons.people.codePoint: Icons.people,
  Icons.family_restroom.codePoint: Icons.family_restroom,
  Icons.local_police.codePoint: Icons.local_police,
  Icons.accessibility.codePoint: Icons.accessibility,
  Icons.sports_kabaddi.codePoint: Icons.sports_kabaddi,
  Icons.flag.codePoint: Icons.flag,
  Icons.public.codePoint: Icons.public,
  Icons.category.codePoint: Icons.category,
};
