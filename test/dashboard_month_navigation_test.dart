import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/dashboard/dashboard_screen.dart';
import 'package:spendwise/widgets/floating_nav_bar.dart';

void main() {
  void useNarrowPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('dashboard totals follow the selected month', (tester) async {
    useNarrowPhone(tester);
    SharedPreferences.setMockInitialValues({
      'dashboard_widget_order':
          '[{"id":"monthly_summary"},{"id":"spending_by_category"}]',
    });
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    final previous = DateTime(now.year, now.month - 1);
    Transaction expense(String id, double amount, String cat, DateTime date) =>
        Transaction(
          id: id,
          description: id,
          amount: amount,
          category: cat,
          type: 'expense',
          date: date,
        );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardScreen(
            transactions: [
              expense('a', 111, 'Food', current),
              expense('b', 222, 'Travel', previous),
            ],
            categories: const [],
            paymentMethods: const [],
            creditCards: const [],
            loans: const [],
            accounts: const [],
            investments: const [],
            currency: r'$',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    String label(DateTime d) => DateFormat('MMMM yyyy').format(d);

    expect(find.text(label(current)), findsOneWidget);
    expect(find.text(r'$111'), findsWidgets);
    expect(find.text(r'$222'), findsNothing);

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text(label(previous)), findsOneWidget);
    expect(find.text(r'$222'), findsWidgets);
    expect(find.text(r'$111'), findsNothing);

    await tester.tap(find.byTooltip('Back to current month'));
    await tester.pumpAndSettle();
    expect(find.text(r'$111'), findsWidgets);

    Future<void> choose(String view) async {
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
    }

    await choose('Yearly');
    expect(find.text('${now.year}'), findsOneWidget);
    // The longest labels still fit, also beside the way back.
    await choose('Weekly');
    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await choose('Monthly');
    if (find.byTooltip('Back to current month').evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip('Back to current month'));
      await tester.pumpAndSettle();
    }
    expect(find.text(label(current)), findsOneWidget);
    await tester.tap(find.byTooltip('Select several months'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('five labelled nav items fit a narrow phone', (tester) async {
    useNarrowPhone(tester);
    var tapped = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: FloatingPillNavBar(
            selectedIndex: 1,
            onDestinationSelected: (i) => tapped = i,
            destinations: [
              for (final l in [
                'Dashboard',
                'Transactions',
                'Accounts',
                'Reports',
                'More',
              ])
                FloatingNavDestination(
                  icon: Icons.circle,
                  selectedIcon: Icons.circle,
                  label: l,
                ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('More'));
    expect(tapped, 4);
  });
}
