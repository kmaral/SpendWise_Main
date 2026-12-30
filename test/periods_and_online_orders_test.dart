import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/dashboard/dashboard_screen.dart';
import 'package:spendwise/screens/online/online_orders_screen.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';
import 'package:spendwise/screens/settings/customization_settings.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/theme/app_customization.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/online_orders.dart';
import 'package:spendwise/utils/period.dart';

Transaction txn(
  String title,
  double amount,
  DateTime date, {
  String type = 'expense',
  String category = 'Food',
  String? upiId,
  String? notes,
}) => Transaction(
  id: '$title$amount$date',
  description: title,
  amount: amount,
  category: category,
  type: type,
  date: date,
  upiId: upiId,
  notes: notes,
);

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final thisWeek = Period.current(PeriodUnit.week);
  final lastWeek = thisWeek.previous;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    AppCustomization.current.value = const AppCustomization();
    for (final view in AppCustomization.activeViews.values) {
      view.value = PeriodUnit.month;
    }
    OnlineStores.custom = [];
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  group('Period', () {
    test('weeks run Monday to Sunday, across month and year ends', () {
      final week = Period(PeriodUnit.week, DateTime(2027, 1, 2, 23));
      expect(week.start, DateTime(2026, 12, 28));
      expect(week.end, DateTime(2027, 1, 4));
      expect(week.label, '28 Dec – 3 Jan 2027');
      expect(week.contains(DateTime(2027, 1, 3, 23, 59)), isTrue);
      expect(week.contains(DateTime(2027, 1, 4)), isFalse);
      expect(week.next.previous, week);
    });

    test('previous and next step by one', () {
      final march = Period(PeriodUnit.month, DateTime(2026, 3, 31));
      expect(march.previous.label, 'February 2026');
      expect(march.next.label, 'April 2026');
      expect(
        Period(PeriodUnit.day, DateTime(2026)).previous.label,
        'Wed, 31 Dec 2025',
      );
      expect(Period(PeriodUnit.year, DateTime(2026, 6)).next.label, '2027');
    });

    test('slices cover the period without gaps or overlaps', () {
      for (final unit in PeriodUnit.values.skip(1)) {
        for (var m = 1; m <= 24; m++) {
          final p = Period(unit, DateTime(2027, m, 1));
          final slices = p.slices;
          expect(slices.first.start, p.start);
          expect(slices.last.end, p.end);
          for (var i = 1; i < slices.length; i++) {
            expect(slices[i].start, slices[i - 1].end);
          }
        }
      }
      expect(
        Period(PeriodUnit.month, DateTime(2026, 12)).slices.map((s) => s.label),
        ['1–6', '7–13', '14–20', '21–27', '28–31'],
      );
    });

    test('switching view and back returns to the same month', () {
      final p = Period(PeriodUnit.month, DateTime(2025, 11));
      expect(p.withUnit(PeriodUnit.week).withUnit(PeriodUnit.month), p);
    });
  });

  group('OnlineStores', () {
    String? store(Transaction t) => OnlineStores.of(t)?.name;

    test('recognises stores from title, UPI ID and notes', () {
      expect(store(txn('ZOMATO LTD', 1, now)), 'Zomato');
      expect(store(txn('Eternal Limited', 1, now)), 'Zomato');
      expect(store(txn('Lunch', 1, now, upiId: 'swiggy.rzp@axb')), 'Swiggy');
      expect(store(txn('Dinner', 1, now, notes: 'from blinkit')), 'Blinkit');
      expect(store(txn('Swiggy Instamart', 1, now)), 'Instamart');
      expect(store(txn('AMAZON PAY INDIA', 1, now)), 'Amazon');
    });

    test('leaves other payments alone', () {
      expect(store(txn('Amazon Prime', 1, now)), isNull);
      expect(store(txn('Rent', 1, now)), isNull);
      expect(store(txn('Zomato', 1, now, type: 'transfer')), isNull);
    });

    test('a store added by the user is remembered and matched', () async {
      await OnlineStores.add('Ola');
      OnlineStores.custom = [];
      await OnlineStores.load();
      expect(store(txn('Ola foods', 1, now)), 'Ola');
      expect(store(txn('Chocolate', 1, now)), isNull);
      expect((await OnlineStores.add('zomato')).name, 'Zomato');
      expect(OnlineStores.custom, hasLength(1));
      await OnlineStores.remove(OnlineStores.custom.single);
      expect(store(txn('Ola foods', 1, now)), isNull);
    });
  });

  testWidgets('online orders page totals by week, month and store', (
    tester,
  ) async {
    await DataManager.saveTransactions([
      txn('Zomato', 300, today),
      txn('Swiggy', 200, today),
      txn('Swiggy refund', 50, today, type: 'income'),
      txn('Rent', 500, today, category: 'Rent'),
      txn('Blinkit', 77, lastWeek.start),
    ]);
    AppCustomization.activeViews[PeriodArea.dashboard]!.value = PeriodUnit.week;
    await show(tester, const OnlineOrdersScreen(currency: '₹'));

    expect(find.text('₹500.00'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget); // of ₹1,000 spent in all
    expect(find.textContaining('₹50 came back'), findsOneWidget);
    expect(find.text('Blinkit'), findsNothing);

    // Tapping a store lists only its orders.
    expect(find.text('-₹300.00'), findsOneWidget);
    await tester.tap(find.text('Swiggy').first);
    await tester.pumpAndSettle();
    expect(find.text('-₹300.00'), findsNothing);
    expect(find.text('-₹200.00'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(find.text('₹77.00'), findsOneWidget);
    expect(find.text('Blinkit'), findsWidgets);
  });

  testWidgets('adding an order starts with the store filled in', (
    tester,
  ) async {
    await show(tester, const OnlineOrdersScreen(currency: '₹'));
    await tester.tap(find.text('Add order'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blinkit'));
    await tester.pumpAndSettle();
    expect(find.byType(AddTransactionScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Blinkit'), findsOneWidget);
  });

  testWidgets('online orders show at once with what is already loaded', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OnlineOrdersScreen(
          currency: '₹',
          transactions: [txn('Zomato', 111, today)],
        ),
      ),
    );
    // The very first frame.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('₹111.00'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  test('a store added later is found in text seen before', () async {
    final order = txn('Corner Shop', 50, today);
    expect(OnlineStores.of(order), isNull);
    final store = await OnlineStores.add('Corner Shop');
    expect(OnlineStores.of(order), store);
    await OnlineStores.remove(store);
    expect(OnlineStores.of(order), isNull);
  });

  testWidgets('dashboard switches view and other pages follow', (tester) async {
    SharedPreferences.setMockInitialValues({
      'dashboard_widget_order':
          '[{"id":"monthly_summary"},{"id":"online_orders"},'
          '{"id":"budget_overview"}]',
    });
    final transactions = [
      txn('Zomato', 111, today),
      txn('Zomato', 222, lastWeek.start),
    ];
    final categories = [
      Category(
        id: 'f',
        name: 'Food',
        icon: 'Food',
        color: '#ff0000',
        budgetLimit: 1000,
      ),
    ];
    await show(
      tester,
      Scaffold(
        body: DashboardScreen(
          transactions: transactions,
          categories: categories,
          paymentMethods: const [],
          creditCards: const [],
          loans: const [],
          accounts: const [],
          investments: const [],
          currency: '₹',
        ),
      ),
    );
    final monthTotal = transactions
        .where((t) => Period.current(PeriodUnit.month).contains(t.date))
        .fold(0.0, (s, t) => s + t.amount)
        .toInt();
    expect(find.text('₹$monthTotal / ₹1,000'), findsOneWidget);

    await tester.tap(find.text('Daily'));
    await tester.pumpAndSettle();
    expect(find.text('Spent'), findsOneWidget);
    expect(find.text('1 expense'), findsOneWidget);
    expect(find.text('Balance'), findsNothing);
    // The budget is monthly, so it still counts the whole month.
    expect(find.textContaining('₹$monthTotal of ₹1,000 in '), findsOneWidget);

    await show(
      tester,
      Scaffold(
        body: TransactionsListScreen(
          transactions: transactions,
          categories: categories,
          currency: '₹',
          onChanged: () {},
        ),
      ),
    );
    // The dashboard's choice is its own; the same buttons are here too.
    expect(find.byTooltip('Previous month'), findsOneWidget);
    for (final view in ['Daily', 'Weekly', 'Monthly', 'Yearly']) {
      expect(find.text(view), findsOneWidget, reason: view);
    }
    await tester.tap(find.text('Yearly'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Previous year'), findsOneWidget);
    await tester.tap(find.text('Daily'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Previous day'), findsOneWidget);
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    expect(find.text('Zomato'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back to current week'), findsOneWidget);
  });

  testWidgets('reports break a week down by day', (tester) async {
    AppCustomization.activeViews[PeriodArea.reports]!.value = PeriodUnit.week;
    await show(
      tester,
      Scaffold(
        body: ReportsScreen(
          transactions: [
            txn('Zomato', 300, thisWeek.start),
            txn('Zomato', 40, lastWeek.start),
          ],
          categories: const [],
          currency: '₹',
        ),
      ),
    );
    expect(find.text('Day by day'), findsOneWidget);
    expect(find.text('SPENT'), findsOneWidget);
    expect(find.text('₹300.00'), findsOneWidget);
    await tester.tap(find.text('Yearly'));
    await tester.pumpAndSettle();
    expect(find.text('Day by day'), findsNothing);
    await tester.tap(find.text('Daily'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Previous day'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each page has its own usual view, saved and applied', (
    tester,
  ) async {
    PeriodUnit active(PeriodArea area) =>
        AppCustomization.activeViews[area]!.value;
    List<PeriodUnit> all() => PeriodArea.values.map(active).toList();
    const day = PeriodUnit.day, week = PeriodUnit.week;
    const month = PeriodUnit.month, year = PeriodUnit.year;

    await show(tester, const Scaffold(body: CustomizationSettings()));
    for (final view in ['Daily', 'Weekly', 'Monthly', 'Yearly']) {
      expect(find.text(view), findsNWidgets(3), reason: view);
    }
    // Dashboard, transactions and reports, from top to bottom.
    await tester.tap(find.text('Daily').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yearly').last);
    await tester.pumpAndSettle();
    expect(all(), [day, week, year]);

    // Another choice must not undo a view picked on a page meanwhile.
    AppCustomization.activeViews[PeriodArea.reports]!.value = month;
    await tester.tap(find.text('Forest'));
    await tester.pumpAndSettle();
    expect(all(), [day, week, month]);
    await AppCustomization.load();
    expect(all(), [day, week, year]);
  });

  test('the one view saved before is kept on every page', () async {
    for (final unit in PeriodUnit.values) {
      SharedPreferences.setMockInitialValues({'customPeriod': unit.name});
      await AppCustomization.load();
      expect(PeriodArea.values.map(AppCustomization.current.value.viewOf), [
        unit,
        unit,
        unit,
      ]);
    }
  });

  testWidgets('online orders open on the day the dashboard shows', (
    tester,
  ) async {
    AppCustomization.activeViews[PeriodArea.dashboard]!.value = PeriodUnit.day;
    await show(
      tester,
      Scaffold(
        body: DashboardScreen(
          transactions: [txn('Zomato', 111, today)],
          categories: const [],
          paymentMethods: const [],
          creditCards: const [],
          loans: const [],
          accounts: const [],
          investments: const [],
          currency: '₹',
        ),
      ),
    );
    await tester.tap(find.text('Online Orders'));
    await tester.pumpAndSettle();
    expect(find.byType(OnlineOrdersScreen), findsOneWidget);
    expect(find.byTooltip('Previous day'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    // Only for this visit; reports keep their own view.
    expect(
      AppCustomization.activeViews[PeriodArea.reports]!.value,
      PeriodUnit.month,
    );
  });
}
