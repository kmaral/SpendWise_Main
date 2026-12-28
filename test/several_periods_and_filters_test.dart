import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/dashboard/dashboard_screen.dart';
import 'package:spendwise/screens/online/online_orders_screen.dart';
import 'package:spendwise/screens/reports/payment_method_report_screen.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';
import 'package:spendwise/screens/settings/message_import_settings_card.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/screens/upi/upi_reports_screen.dart';
import 'package:spendwise/services/message_import_service.dart';
import 'package:spendwise/theme/app_customization.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/period.dart';
import 'package:spendwise/utils/transaction_filter.dart';

final now = DateTime.now();
final thisMonth = Period.current(PeriodUnit.month);

Transaction txn(
  String title,
  double amount,
  DateTime date, {
  String category = 'Food',
  String type = 'expense',
  String? account = 'a',
}) => Transaction(
  id: title,
  description: title,
  amount: amount,
  category: category,
  type: type,
  date: date,
  accountId: account,
  paymentMethodId: 'u',
);

final transactions = [
  txn('Lunch', 100, now),
  txn('Bus', 20, now, category: 'Transport', account: 'card_c'),
  txn('Swiggy', 40, now, account: 'card_c'),
  txn('Dinner', 300, thisMonth.previous.start),
  txn('Old', 5000, thisMonth.previous.previous.start),
];

Period month(int m, [int y = 2026]) => Period(PeriodUnit.month, DateTime(y, m));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    AppCustomization.current.value = const AppCustomization();
    for (final view in AppCustomization.activeViews.values) {
      view.value = PeriodUnit.month;
    }
  });

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  Widget list() => Scaffold(
    body: TransactionsListScreen(
      transactions: transactions,
      categories: const [],
      currency: '₹',
      onChanged: () {},
    ),
  );
  Widget dashboard() => Scaffold(
    body: DashboardScreen(
      transactions: transactions,
      categories: const [],
      paymentMethods: const [],
      creditCards: const [],
      loans: const [],
      accounts: const [],
      investments: const [],
      currency: '₹',
    ),
  );
  Widget reports() => Scaffold(
    body: ReportsScreen(
      transactions: transactions,
      categories: [
        Category(
          id: 'f',
          name: 'Food',
          icon: 'Food',
          color: '#ff0000',
          budgetLimit: 1000,
        ),
      ],
      currency: '₹',
    ),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('several periods', () {
    test('only contain what is in one of them', () {
      final p = Period.several([month(5), month(1), month(5)]);
      expect(p.parts, [month(1), month(5)]);
      expect(p.contains(DateTime(2026, 1, 31, 23)), isTrue);
      expect(p.contains(DateTime(2026, 3)), isFalse);
      expect(p.contains(DateTime(2026, 6)), isFalse);
      expect(p, Period.several([month(1), month(5)]));
      expect(p, isNot(Period.several([month(1), month(6)])));
      expect(p.budgetMonths, 2);
    });

    test('one is just that period; toggling never empties', () {
      expect(Period.several([month(3)]), month(3));
      expect(month(3).toggled(month(3)), month(3));
      final two = month(3).toggled(month(5));
      expect(two.toggled(month(3)), month(5));
      expect(two.withUnit(PeriodUnit.month), month(5));
      final three = two.toggled(month(4));
      expect(three.toggled(month(4)).withUnit(PeriodUnit.month), month(5));
    });

    test('labels', () {
      String label(List<Period> p) => Period.several(p).label;
      expect(label([month(1), month(2), month(3)]), 'Jan – Mar 2026');
      expect(label([month(12, 2025), month(1)]), 'Dec 2025 – Jan 2026');
      expect(label([month(1), month(3)]), 'Jan, Mar 2026');
      expect(label([month(1, 2025), month(3)]), 'Jan 25, Mar 26');
      expect(label([for (var m = 1; m < 12; m += 2) month(m)]), '6 months');
      final day = Period(PeriodUnit.day, DateTime(2026, 12, 30));
      expect(label([day, day.next, day.next.next]), '30 Dec – 1 Jan 2027');
      final year = Period(PeriodUnit.year, DateTime(2024));
      expect(label([year, year.next.next]), '2024, 2026');
    });

    test('slices cover every part once and stay few enough to chart', () {
      for (final unit in PeriodUnit.values) {
        for (final step in [1, 3]) {
          for (final count in [2, 7, 8, 30]) {
            var p = Period(unit, DateTime(2024, 11, 27));
            final parts = <Period>[];
            for (var i = 0; i < count * step; i++, p = p.next) {
              if (i % step == 0) parts.add(p);
            }
            final slices = Period.several(parts).slices;
            if (unit != PeriodUnit.year) {
              expect(slices.length, lessThanOrEqualTo(12));
            }
            for (final part in parts) {
              expect(slices.where((s) => s.contains(part.start)), hasLength(1));
            }
            expect({for (final s in slices) s.label}, hasLength(slices.length));
          }
        }
      }
    });
  });

  test('filter combines source and categories', () {
    List<String> titles(TransactionFilter f) => [
      for (final t in transactions.where(f.matches)) t.title,
    ];
    const cards = TransactionFilter(source: MoneySource.cards);
    expect(titles(cards), ['Bus', 'Swiggy']);
    expect(titles(cards.toggleCategory('Food')), ['Swiggy']);
    expect(titles(cards.toggleCategory('Food').toggleCategory('Transport')), [
      'Bus',
      'Swiggy',
    ]);
    expect(cards.toggleCategory('Food').toggleCategory('Food').count, 1);
    const unsorted = TransactionFilter(categories: {'Uncategorized'});
    expect(unsorted.matches(txn('x', 1, now, category: '')), isTrue);
    expect(
      unsorted.matches(txn('x', 1, now, category: '', type: 'transfer')),
      isFalse,
    );
  });

  for (final scale in [1.0, 1.4]) {
    testWidgets('transactions of several months, filtered, x$scale', (
      tester,
    ) async {
      await show(tester, list(), scale: scale);
      expect(find.text('Dinner'), findsNothing);

      await tap(tester, find.byTooltip('Select several months'));
      await tap(tester, find.text('Last 3 months'));
      await tap(tester, find.text('Show 3 months'));
      expect(find.text('₹5,460.00'), findsOneWidget);

      await tap(tester, find.byTooltip('Filter transactions'));
      await tap(tester, find.widgetWithText(ChoiceChip, 'Cards'));
      expect(find.text('Show 2 transactions'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'Food'));
      await tap(tester, find.widgetWithText(FilterChip, 'Food'));
      await tap(tester, find.text('Show 1 transaction'));
      expect(find.text('Swiggy'), findsOneWidget);
      expect(find.text('Bus'), findsNothing);

      await tap(tester, find.byTooltip('Show all sources'));
      expect(find.text('₹5,440.00'), findsOneWidget);
      await tap(tester, find.byTooltip('Back to one month'));
      expect(find.text('₹140.00'), findsOneWidget);
      expect(find.byTooltip('Next month'), findsOneWidget);
    });
  }

  testWidgets('holding in the sheet selects everything up to it', (
    tester,
  ) async {
    await show(tester, list());
    await tap(tester, find.byTooltip('Select several months'));
    await tap(tester, find.text('Clear'));
    expect(find.text('Select at least one'), findsOneWidget);
    await tap(tester, find.byTooltip('Earlier'));
    final sheet = find.byType(GridView);
    Finder tile(String m) => find.descendant(of: sheet, matching: find.text(m));
    await tap(tester, tile('Feb'));
    await tester.longPress(tile('Jun'));
    await tester.pumpAndSettle();
    await tap(tester, tile('Apr'));
    expect(find.text('Show 4 months'), findsOneWidget);
    await tap(tester, find.text('Show 4 months'));
    expect(find.text('4 months'), findsOneWidget);
    expect(find.text('No transactions in the 4 chosen months'), findsOneWidget);
  });

  testWidgets('every unit has a picker that fits', (tester) async {
    for (final unit in PeriodUnit.values) {
      AppCustomization.activeViews[PeriodArea.dashboard]!.value = unit;
      await show(tester, dashboard(), scale: 1.4);
      await tap(tester, find.byTooltip('Select several ${unit.name}s'));
      await tap(tester, find.byType(ActionChip).at(1));
      await tap(tester, find.byType(FilledButton));
      expect(find.byTooltip('Back to one ${unit.name}'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('reports add up several months, by overview and category', (
    tester,
  ) async {
    await show(tester, reports());
    await tap(tester, find.byTooltip('Select several months'));
    await tap(tester, find.text('Last 3 months'));
    await tap(tester, find.text('Show 3 months'));
    expect(find.text('Month by month'), findsOneWidget);
    expect(find.textContaining('5 transactions'), findsOneWidget);

    await tap(tester, find.text('Categories'));
    expect(find.text('Budget: ₹3,000'), findsOneWidget);
    await tap(tester, find.byTooltip('Filter transactions'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Cards'));
    await tap(tester, find.text('Show 2 transactions'));
    // In the total and in the heading above the categories.
    expect(find.text('₹60'), findsNWidgets(2));
    // One card's share of a category can't be held against its budget.
    expect(find.textContaining('Budget'), findsNothing);
  });

  testWidgets('reports show the expenses of several categories and tags', (
    tester,
  ) async {
    Transaction tagged(String title, double amount, String category, tags) =>
        txn(title, amount, now, category: category)
          ..additionalCategories = [...tags];
    await show(
      tester,
      Scaffold(
        body: ReportsScreen(
          transactions: [
            tagged('Thali', 100, 'Food', ['Goa', 'Family']),
            tagged('Cab', 40, 'Transport', ['Goa']),
            tagged('Shoes', 900, 'Shopping', ['Office']),
            tagged('Hotel', 2000, 'Stay', ['Goa']),
            tagged('Snack', 7, 'Food', []),
          ],
          categories: const [],
          currency: '₹',
        ),
      ),
      scale: 1.4,
    );
    await tap(tester, find.text('Categories'));
    await tap(tester, find.text('By tag'));
    await tap(tester, find.text('Choose several'));
    Finder chip(String name) => find.widgetWithText(FilterChip, name);
    Future<void> choose(String name) async {
      await tester.ensureVisible(chip(name));
      await tap(tester, chip(name));
    }

    await choose('Food');
    await choose('Transport');
    expect(find.text('Show 3 transactions'), findsOneWidget);
    await choose('Goa');
    await choose('Office');
    await tap(tester, find.text('Show 2 transactions'));
    // Only the chosen tags, though Thali has another one.
    expect(find.text('Goa'), findsWidgets);
    expect(find.text('Family'), findsNothing);
    expect(find.text('-₹140.00'), findsOneWidget);
    expect(find.text('₹140'), findsWidgets);

    // Without a tag to go by, By tag still adds up all of the categories.
    Future<void> remove(String tooltip) async {
      await tester.ensureVisible(find.byTooltip(tooltip));
      await tap(tester, find.byTooltip(tooltip));
    }

    await remove('Remove tag Office');
    await remove('Remove tag Goa');
    expect(find.text('₹147'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('No tag '),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await remove('Remove Transport');
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('₹107'), findsWidgets);
    expect(find.text('₹147'), findsNothing);

    // The sheet adds up while choosing.
    await tap(tester, find.text('Choose several'));
    expect(find.text('Spent ₹107'), findsOneWidget);
    await choose('Transport');
    expect(find.text('Spent ₹147'), findsOneWidget);
    await choose('Goa');
    expect(find.text('Spent ₹140'), findsOneWidget);
    await tap(tester, find.text('Show 2 transactions'));

    await tap(tester, find.text('Overview'));
    for (final text in ['Matching transactions (2)', 'Cab']) {
      await tester.scrollUntilVisible(
        find.text(text),
        100,
        scrollable: find.byType(Scrollable).last,
      );
    }
    expect(find.text('Shoes'), findsNothing);
    expect(find.text('Hotel'), findsNothing);
  });

  testWidgets('UPI, payment method and online pages filter too', (
    tester,
  ) async {
    await DataManager.saveTransactions(transactions);
    await DataManager.savePaymentMethods([
      PaymentMethod(id: 'u', name: 'GPay', type: 'upi'),
    ]);
    for (final (page, before, after) in [
      (
        UpiReportsScreen(transactions: transactions, currency: '₹'),
        '3 txns · 1 app',
        '2 txns · 1 app',
      ),
      (const PaymentMethodReportScreen(currency: '₹'), '3 txns', '2 txns'),
      (const OnlineOrdersScreen(currency: '₹'), '₹40.00', '₹40.00'),
    ]) {
      await show(tester, page);
      expect(find.text(before), findsWidgets);
      await tap(tester, find.byTooltip('Filter transactions'));
      await tap(tester, find.widgetWithText(FilterChip, 'Food'));
      await tap(tester, find.byType(FilledButton).last);
      expect(find.text(after), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
    'the SMS permission is saved and Settings follows it',
    (tester) async {
      var status = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async {
          if (call.method == 'checkPermissionStatus') return status;
          if (call.method != 'requestPermissions') return null;
          status = 1;
          return {for (final p in call.arguments as List) p: 1};
        },
      );
      bool on() =>
          tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

      await show(tester, const Scaffold(body: MessageImportSwitch()));
      expect(on(), isFalse);
      expect(await MessageImportSettings.smsEnabled(), isNull);

      // Allowed on another page while Settings is open.
      await MessageImportSettings.allowSms();
      await tester.pumpAndSettle();
      expect(on(), isTrue);
      expect(await MessageImportSettings.smsEnabled(), isTrue);

      // Switched off stays off, though the permission is still there.
      await tap(tester, find.byType(SwitchListTile));
      expect(on(), isFalse);
      await MessageImportSettings.refreshSms();
      expect(await MessageImportSettings.smsEnabled(), isFalse);
      await tap(tester, find.byType(SwitchListTile));
      expect(on(), isTrue);

      // Taken away in the phone settings.
      status = 0;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(on(), isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
