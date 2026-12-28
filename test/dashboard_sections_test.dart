import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/screens/dashboard/dashboard_screen.dart';
import 'package:spendwise/theme/app_theme.dart';

const _shown = ['monthly_summary', 'online_orders', 'upi_breakdown'];
const _optional = [
  'spending_by_category',
  'account_balance',
  'assets_liabilities',
  'loans_cards',
  'investments',
];

/// Saved settings that put every section on the dashboard.
final Map<String, Object> everySection = {
  'dashboard_widget_order': jsonEncode([
    for (final id in [..._shown, ..._optional]) {'id': id, 'visible': true},
  ]),
};

void main() {
  Future<void> open(WidgetTester tester, Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 2000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const Scaffold(
          body: DashboardScreen(
            transactions: [],
            categories: [],
            paymentMethods: [],
            creditCards: [],
            loans: [],
            accounts: [],
            investments: [],
            currency: '₹',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<List<(String, bool)>> saved() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final w
          in jsonDecode(prefs.getString('dashboard_widget_order')!) as List)
        (w['id'] as String, w['visible'] as bool),
    ];
  }

  final standard = [
    for (final id in _shown) (id, true),
    for (final id in _optional) (id, false),
  ];

  testWidgets('a new dashboard shows its three sections in order', (
    tester,
  ) async {
    await open(tester, {});
    final tops = [
      for (final text in ['Income', 'Online Orders', 'UPI'])
        tester.getTopLeft(find.text(text)).dy,
    ];
    expect(tops, [...tops]..sort());
    for (final text in [
      'Spending & Budget',
      'Account Balance',
      'Total Assets',
      'Active Loans',
      'Investments',
    ]) {
      expect(find.text(text), findsNothing);
    }
  });

  testWidgets('a section is added on request', (tester) async {
    await open(tester, {});
    await tap(tester, find.byTooltip('Customize dashboard'));
    expect(find.byTooltip('Remove'), findsNWidgets(3));
    expect(find.byTooltip('Add'), findsNWidgets(5));
    await tap(
      tester,
      find.descendant(
        of: find.widgetWithText(ListTile, 'Spending & Budget'),
        matching: find.byTooltip('Add'),
      ),
    );
    await tap(tester, find.text('Save'));
    expect(find.text('Spending & Budget'), findsOneWidget);
    expect((await saved())[3], ('spending_by_category', true));
  });

  testWidgets('a saved layout stays until it is reset, and can come back', (
    tester,
  ) async {
    await open(tester, everySection);
    expect(find.text('Investments'), findsOneWidget);
    await tap(tester, find.byTooltip('Customize dashboard'));
    expect(find.byTooltip('Remove'), findsNWidgets(8));
    await tap(tester, find.text('Reset to default'));
    expect(find.byTooltip('Remove'), findsNWidgets(3));
    expect(await saved(), standard);
    await tap(tester, find.text('Undo'));
    expect(find.byTooltip('Remove'), findsNWidgets(8));
    await tap(tester, find.text('Reset to default'));
    await tap(tester, find.text('Save'));
    expect(find.text('Investments'), findsNothing);
    expect(await saved(), standard);
  });

  testWidgets('layouts saved with sections since merged still work', (
    tester,
  ) async {
    await open(tester, {
      'dashboard_widget_order': jsonEncode([
        {'id': 'upi_summary', 'visible': true},
        {'id': 'budget_overview', 'visible': false},
        {'id': 'monthly_summary', 'visible': true},
        {'id': 'upi_breakdown', 'visible': false},
        {'id': 'spending_by_category', 'visible': true},
        {'id': 'something_else', 'visible': true},
      ]),
    });
    expect(find.text('UPI'), findsOneWidget);
    expect(find.text('Spending & Budget'), findsOneWidget);
    // Not in the saved layout, so as on a new dashboard.
    expect(find.text('Online Orders'), findsOneWidget);
    expect(find.text('Account Balance'), findsNothing);
    await tap(tester, find.byTooltip('Customize dashboard'));
    expect(find.byType(ListTile), findsNWidgets(8));
    expect(find.text('something_else'), findsNothing);
  });
}
