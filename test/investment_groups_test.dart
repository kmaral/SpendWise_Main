import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/investments/investment_filter.dart';
import 'package:spendwise/screens/investments/investment_groups.dart';
import 'package:spendwise/screens/investments/investments_screen.dart';
import 'package:spendwise/theme/app_theme.dart';

Investment holding(
  String id,
  String type,
  double value, {
  String? name,
  String? bank,
  String? fund,
  DateTime? start,
  DateTime? maturity,
}) => Investment(
  id: id,
  name: name ?? id,
  type: type,
  investedAmount: 1000,
  currentValue: value,
  startDate: start ?? DateTime(2025, 1, 5),
  maturityDate: maturity,
  heldWith: bank,
  fundName: fund,
);

final portfolio = [
  holding('FD one', 'fd', 1100, bank: 'HDFC Bank', maturity: DateTime(2020)),
  holding('FD two', 'fd', 1200, bank: 'hdfc bank ', maturity: DateTime(2090)),
  holding('FD three', 'fd', 5000, bank: 'Canara Bank'),
  holding('FD four', 'fd', 9000),
  holding('RD one', 'rd', 700, bank: 'HDFC Bank'),
  holding('t2', 'stocks', 300, name: 'TCS', start: DateTime(2026, 2, 1)),
  holding('t1', 'stocks', 300, name: 'TCS', start: DateTime(2025, 2, 1)),
  holding('i1', 'stocks', 400, name: 'Infosys', bank: 'Zerodha'),
  holding('mf', 'mutual_fund', 100, fund: 'Axis'),
];

void main() {
  List<String> named(Iterable<Investment> list, InvestmentGrouping by) => [
    for (final g in InvestmentGroup.of(list, by))
      '${g.title}: ${g.items.map((i) => i.id).join(', ')}',
  ];

  test('deposits go by bank, biggest first and without a bank last', () {
    expect(
      named(portfolio.where((i) => i.type == 'fd'), InvestmentGrouping.holder),
      ['Canara Bank: FD three', 'HDFC Bank: FD one, FD two', 'null: FD four'],
    );
  });

  test('stocks go by stock, oldest purchase first', () {
    expect(
      named(
        portfolio.where((i) => i.type == 'stocks'),
        InvestmentGrouping.name,
      ),
      ['TCS: t1, t2', 'Infosys: i1'],
    );
  });

  test('a section goes by bank or broker once there are several', () {
    InvestmentGrouping within(String type, List<String?> held) =>
        InvestmentGrouping.within([
          for (final h in held)
            type == 'sip'
                ? holding('x', type, 1, fund: h)
                : holding('x', type, 1, bank: h),
        ]);
    final (holder, name) = (InvestmentGrouping.holder, InvestmentGrouping.name);
    for (final type in [
      'fd',
      'rd',
      'gold',
      'bonds',
      'stocks',
      'crypto',
      'sip',
    ]) {
      expect(within(type, ['A', 'B']), holder, reason: type);
      expect(within(type, ['A', null]), holder, reason: type);
    }
    // With just one, stocks are better told apart by stock.
    expect(within('stocks', ['A', 'a ']), name);
    expect(within('sip', [null, null]), name);
    expect(within('fd', ['A', 'A']), holder);
    expect(within('fd', [null]), holder);
  });

  test('by holder, every kind held there is together', () {
    final groups = InvestmentGroup.of(portfolio, InvestmentGrouping.holder);
    expect(
      [for (final g in groups) (g.title, g.items.length)],
      [
        ('Canara Bank', 1),
        ('HDFC Bank', 3),
        ('Zerodha', 1),
        ('Axis', 1),
        (null, 3),
      ],
    );
    // Nothing is counted twice or left out.
    expect(
      groups.fold(0.0, (s, g) => s + g.value),
      portfolio.fold(0.0, (s, i) => s + i.currentValue),
    );
  });

  test('funds go by broker, or else by fund house', () {
    final funds = [
      holding('a', 'sip', 500, bank: 'Groww', fund: 'Axis'),
      holding('b', 'mutual_fund', 300, bank: 'Zerodha', fund: 'Axis'),
      holding('c', 'sip', 200, fund: 'Axis'),
      holding('d', 'sip', 100),
    ];
    expect(named(funds, InvestmentGrouping.holder), [
      'Groww: a',
      'Zerodha: b',
      'Axis: c',
      'null: d',
    ]);
    expect(InvestmentGrouping.within(funds), InvestmentGrouping.holder);
  });

  test('time left', () {
    final today = DateTime(2026, 12, 28, 15);
    expect(timeLeft(DateTime(2026, 12, 28), today), 'Matured');
    expect(timeLeft(DateTime(2026, 12, 29), today), '1 day left');
    expect(timeLeft(DateTime(2027, 1, 27), today), '30 days left');
    expect(timeLeft(DateTime(2027, 1, 28), today), '1 mo left');
    expect(timeLeft(DateTime(2027, 12, 28), today), '1 yr left');
    expect(timeLeft(DateTime(2029, 3, 27), today), '2 yr 2 mo left');
  });

  Future<void> open(WidgetTester tester, List<Investment> list) async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    for (final i in list) {
      await DataManager.saveInvestment(i);
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1500, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const InvestmentsScreen(currency: '₹'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  int rows(WidgetTester tester) =>
      tester.widgetList(find.byType(InvestmentRow)).length;

  testWidgets('a fund shows its broker and its fund house', (tester) async {
    await open(tester, [
      holding('Flexi', 'sip', 500, bank: 'Groww', fund: 'PPFAS'),
    ]);
    if (find.text('Flexi').evaluate().isEmpty) {
      await tap(tester, find.text('SIP'));
    }
    await tap(tester, find.text('Flexi'));
    expect(find.text('Groww'), findsWidgets);
    expect(find.text('Fund house'), findsOneWidget);
    expect(find.text('PPFAS'), findsOneWidget);
    await tap(tester, find.text('Edit'));
    expect(find.widgetWithText(TextFormField, 'Groww'), findsOneWidget);
    await tap(tester, find.text('Save'));
    expect((await DataManager.getInvestments()).single.heldWith, 'Groww');
  });

  testWidgets('groups fold, and stay as they were left', (tester) async {
    await open(tester, portfolio);
    expect(rows(tester), 0);
    expect(find.text('₹18,100'), findsOneWidget);

    await tap(tester, find.text('Fixed Deposit'));
    expect(rows(tester), 4);
    // Every bank has a heading, also with one deposit, and isn't repeated.
    for (final t in ['HDFC Bank (2)', 'Canara Bank (1)', 'No bank added (1)']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining('hdfc bank'), findsNothing);
    expect(find.textContaining('Canara Bank ·'), findsNothing);
    expect(find.text('Matured'), findsOneWidget);

    // Stocks go by broker, and then by stock.
    await tap(tester, find.text('Stocks'));
    for (final t in ['Zerodha (1)', 'No broker added (2)', 'TCS (2)']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Bought 01 Feb 2026'), findsOneWidget);
    await tap(tester, find.text('Stocks'));

    await tap(tester, find.text('By bank / broker'));
    expect(rows(tester), 0);
    await tap(tester, find.text('HDFC Bank'));
    expect(rows(tester), 3);
    expect(find.text('Fixed Deposit (2)'), findsOneWidget);
    expect(find.text('Recurring Deposit (1)'), findsNWidgets(2));

    await tap(tester, find.text('By type'));
    expect(rows(tester), 4);
    await tap(tester, find.byTooltip('Expand all'));
    expect(rows(tester), portfolio.length);
    await tap(tester, find.byTooltip('Collapse all'));
    expect(rows(tester), 0);
  });

  testWidgets('a tab shows one kind, and adds that kind', (tester) async {
    await open(tester, portfolio);
    await tap(tester, find.text('Stocks (3)'));
    expect(find.text('₹1,000'), findsWidgets);
    expect(find.text('By type'), findsNothing);
    expect(rows(tester), 0);
    await tap(tester, find.text('Zerodha'));
    expect(find.text('Infosys'), findsOneWidget);
    await tap(tester, find.text('No broker added'));
    expect(find.text('TCS (2)'), findsOneWidget);
    expect(find.text('Bought 01 Feb 2025'), findsOneWidget);
    await tap(tester, find.text('Bought 01 Feb 2026'));
    await tap(tester, find.text('Edit'));
    expect(
      tester
          .widget<InvestmentFormScreen>(find.byType(InvestmentFormScreen))
          .existing!
          .id,
      't2',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, find.text('Recurring Deposit (1)'));
    await tap(tester, find.byType(FloatingActionButton));
    expect(
      tester
          .widget<InvestmentFormScreen>(find.byType(InvestmentFormScreen))
          .type,
      'rd',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Deleting the last of a kind goes back to all.
    await tap(tester, find.text('RD one'));
    await tap(tester, find.text('Delete'));
    await tap(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect(find.textContaining('Recurring Deposit'), findsNothing);
    expect(find.text('PORTFOLIO VALUE'), findsOneWidget);
    expect(find.text('₹17,400'), findsOneWidget);
  });

  testWidgets('one broker or none: stocks go by stock', (tester) async {
    await open(tester, [
      holding('t2', 'stocks', 300, name: 'TCS', start: DateTime(2026, 2, 1)),
      holding('t1', 'stocks', 300, name: 'TCS', start: DateTime(2025, 2, 1)),
      holding('i1', 'stocks', 400, name: 'Infosys'),
      holding('g', 'gold', 50, name: 'Gold'),
    ]);
    await tap(tester, find.text('Stocks (3)'));
    // Only the stock bought twice folds.
    expect(rows(tester), 1);
    await tap(tester, find.text('TCS'));
    expect(find.text('Bought 01 Feb 2025'), findsOneWidget);
    // Named like its kind, but not one of several purchases.
    await tap(tester, find.text('All (4)'));
    await tap(tester, find.text('Gold'));
    expect(find.text('Gold'), findsNWidgets(2));
    expect(find.textContaining('Bought'), findsNothing);
  });

  test('maturity and returns', () {
    final now = DateTime(2026, 11, 30, 18);
    bool found(MaturityFilter m, DateTime? date) =>
        m.matches(holding('x', 'fd', 1, maturity: date), now);
    for (final (date, matured, soon, year) in [
      (null, false, false, false),
      (DateTime(2026, 11, 30), true, false, false),
      (DateTime(2026, 12, 1), false, true, true),
      // Three months after 30 November is the end of February.
      (DateTime(2027, 2, 28), false, true, true),
      (DateTime(2027, 3, 1), false, false, true),
      (DateTime(2027, 11, 30), false, false, true),
      (DateTime(2027, 12, 1), false, false, false),
    ]) {
      expect(
        [for (final m in MaturityFilter.values) found(m, date)],
        [matured, soon, year],
        reason: '$date',
      );
    }
    List<bool> returns(double value) => [
      for (final r in ReturnsFilter.values)
        r.matches(holding('x', 'fd', value)),
    ];
    expect(returns(1100), [true, false]);
    expect(returns(900), [false, true]);
    expect(returns(1000), [false, false]);
  });

  testWidgets('the filter takes several types and banks', (tester) async {
    await open(tester, portfolio);
    List<String> ids() => [
      for (final r in tester.widgetList<InvestmentRow>(
        find.byType(InvestmentRow),
      ))
        r.investment.id,
    ]..sort();
    Future<void> choose(List<String> labels) async {
      await tap(tester, find.byTooltip('Filter investments'));
      for (final l in labels) {
        await tap(tester, find.widgetWithText(FilterChip, l));
      }
      await tap(tester, find.byType(FilledButton).last);
    }

    await choose(['Fixed Deposit (4)', 'Recurring Deposit (1)']);
    // What was found is open right away.
    expect(ids(), ['FD four', 'FD one', 'FD three', 'FD two', 'RD one']);
    expect(find.text('₹17,000'), findsOneWidget);

    // The counts are of what the other choices leave.
    await choose(['HDFC Bank (3)']);
    expect(ids(), ['FD one', 'FD two', 'RD one']);
    await choose(['Matured (1)']);
    expect(ids(), ['FD one']);

    await tap(tester, find.byTooltip('Remove Matured'));
    expect(ids(), ['FD one', 'FD two', 'RD one']);
    // A tab takes the place of the types and keeps the bank.
    await tap(tester, find.widgetWithText(ChoiceChip, 'Fixed Deposit (4)'));
    expect(ids(), ['FD one', 'FD two']);
    await tap(tester, find.widgetWithText(ChoiceChip, 'Stocks (3)'));
    expect(find.text('Nothing matches this filter'), findsOneWidget);
    await tap(tester, find.text('Clear filter'));
    expect(find.text('PORTFOLIO VALUE'), findsOneWidget);
    expect(ids(), isEmpty);

    // Everything here cost 1,000.
    await choose(['In loss (5)']);
    expect(ids(), ['RD one', 'i1', 'mf', 't1', 't2']);
    await tap(tester, find.text('Clear all'));
    expect(find.text('PORTFOLIO VALUE'), findsOneWidget);
  });
}
