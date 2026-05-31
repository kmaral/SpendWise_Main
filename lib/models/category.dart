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
    // Construct IconData directly from codePoint — works for any Material icon.
    // All Icons.xxx constants are just IconData(codePoint, fontFamily: 'MaterialIcons').
    if (iconCode != null) {
      return IconData(iconCode!, fontFamily: 'MaterialIcons');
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
