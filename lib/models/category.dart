import 'package:flutter/material.dart';

class Category {
  String id;
  String name;
  String icon; // Its logo (see [logo]), or the name of an icon from before
  String color; // Hex color string (e.g., "#f97316")
  String type; // 'income' or 'expense'
  double? budgetLimit; // For a month, also when it is set by the year

  /// Whether the budget is for a whole year, to spend in any of its months.
  bool budgetYearly;

  /// The part of the budget it was put in; see BudgetSection.
  String? section;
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
    this.budgetYearly = false,
    this.section,
    this.createdAt,
    this.updatedAt,
    this.iconCode,
    this.colorValue,
    this.profileId,
    this.groupId,
  });

  /// Its budget the way it was set: for a year or a month.
  double? get budgetAmount =>
      budgetYearly && budgetLimit != null ? budgetLimit! * 12 : budgetLimit;

  /// Everything that isn't income is spending, also one saved without a
  /// proper type.
  bool get isIncome => type.trim().toLowerCase() == 'income';

  /// Whether transactions of [type] can have it.
  bool isFor(String type) => isIncome == (type == 'income');

  static const _logo = 'logo:';

  /// What to save as [icon] for the logo at [path].
  static String iconOfLogo(String path) => '$_logo$path';

  /// The logo chosen for it, such as "brands/amazon". See Logos for the one
  /// it has without choosing.
  String? get logo =>
      icon.startsWith(_logo) ? icon.substring(_logo.length) : null;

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
    bool? budgetYearly,
    String? section,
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
      budgetYearly: !clearBudget && (budgetYearly ?? this.budgetYearly),
      section: section ?? this.section,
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
    if (budgetYearly) 'budgetYearly': true,
    if (section != null) 'section': section,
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
      budgetYearly: json['budgetYearly'] as bool? ?? false,
      section: json['section'] as String?,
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
