import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/loans/loan_report_screen.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/theme/app_theme.dart';

/// 10,09,416 at 10.5% for 60 months, four EMIs paid.
Loan loan({double? principalPaid = 49880}) => Loan(
  id: 'l',
  name: 'Personal',
  principalAmount: 1009416,
  totalPaid: 86784,
  principalPaid: principalPaid,
  remainingAmount: 0,
  emiAmount: 21696,
  interestRate: 10.5,
  tenureMonths: 60,
  status: 'active',
  startDate: DateTime(2026, 8, 5),
  endDate: DateTime(2031, 8, 5),
  nextDueDate: DateTime(2027, 1, 5),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  test("matches the bank's figures", () {
    final l = loan();
    expect(l.principalLeft, 959536);
    expect(l.interestPaid, 36904);
    expect(l.progress, closeTo(0.0494, 0.0001));
    expect(l.plan()!.length, 56);
    // The bank says 2,55,444: its EMI has a few paise more.
    expect(l.plan()!.interest, closeTo(255444, 5));
    expect(l.nextEmiDate(DateTime(2026, 12, 28)), DateTime(2027, 1, 5));
  });

  test('works out the split when the bank figure is not entered', () {
    final l = loan(principalPaid: null);
    // Month by month at 0.875%.
    expect(l.interestPaid, closeTo(34650, 2));
    expect(l.principalRepaid + l.interestPaid, closeTo(86784, 0.01));
    expect(l.plan()!.length, 56);
  });

  test('loans saved by older versions get the right balance', () {
    final json = loan(principalPaid: null).toJson()
      ..remove('principalPaid')
      ..['remainingAmount'] = 922632;
    expect(Loan.fromJson(json).remainingAmount, closeTo(957282, 2));
    final kept = Loan.fromJson(loan().toJson());
    expect((kept.principalPaid, kept.remainingAmount), (49880, 959536));
  });

  test('payments pay interest first, extra ones only principal', () {
    for (final given in [49880.0, null]) {
      final l = loan(principalPaid: given);
      final before = l.principalLeft;
      l.applyPayment(21696);
      expect(l.principalLeft, closeTo(before * 1.00875 - 21696, 0.01));
      l.applyPayment(21696, undo: true);
      expect(l.principalLeft, closeTo(before, 0.01));
      expect(l.totalPaid, 86784);

      l.paymentHistory.add(
        LoanPayment(
          id: 'x',
          amount: 50000,
          date: DateTime(2027),
          isExtra: true,
        ),
      );
      l.applyPayment(50000, extra: true);
      expect(l.principalLeft, closeTo(before - 50000, 0.01));
    }
  });

  test('paying extra saves interest and time', () {
    final l = loan();
    final base = l.plan()!;
    final once = l.plan(once: 21696)!;
    final yearly = l.plan(yearly: 21696)!;
    final monthly = l.plan(monthly: 21696)!;
    expect(once.length, 55);
    expect(once.interest, lessThan(base.interest));
    expect(yearly.interest, lessThan(once.interest));
    expect(monthly.interest, lessThan(yearly.interest));
    // Everything paid is principal plus interest.
    for (final p in [base, once]) {
      final repaid = p.months.fold(0.0, (s, m) => s + m.principal);
      expect(repaid, closeTo(p == base ? 959536 : 937840, 1));
    }
    expect(l.plan(once: 2000000)!.length, 0);
  });

  test('odd loans do not break it', () {
    Loan odd({double emi = 21696, double? rate = 10.5, int tenure = 60}) =>
        loan(principalPaid: null)
          ..emiAmount = emi
          ..interestRate = rate
          ..tenureMonths = tenure;
    // An EMI below the interest never clears the loan.
    expect(odd(emi: 5000).plan(), isNull);
    expect(odd(rate: 0).interestPaid, 0);
    expect(odd(rate: 0).plan()!.interest, closeTo(0, 0.01));
    // No rate: found from the EMI and tenure.
    expect(odd(rate: null).monthlyRate * 1200, closeTo(10.5, 0.01));
    // No EMI: found from the rate and tenure.
    expect(odd(emi: 0).effectiveEmi, closeTo(21696, 1));
    expect(odd(emi: 0, tenure: 0).plan(), isNull);
  });

  testWidgets('the report and calculator show the figures', (tester) async {
    await show(tester, LoanReportScreen(loan: loan(), currency: '₹'));
    for (final text in ['₹86,784', '₹49,880', '₹36,904', '₹9,59,536']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.text('₹2,55,440'), findsWidgets);
    expect(find.text('₹9,595'), findsWidgets);

    await tester.tap(find.text('EMIs'));
    await tester.pumpAndSettle();
    expect(find.text('₹21,696'), findsWidgets);
    expect(find.text('and finish 1 mo sooner'), findsOneWidget);
    await tester.tap(find.text('Every year'));
    await tester.pumpAndSettle();
    expect(find.text('₹21,696 a year'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Enter more than 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the chart and months follow the calculator as it is typed in', (
    tester,
  ) async {
    await show(tester, LoanReportScreen(loan: loan(), currency: '₹'));
    List<LineChartBarData> lines() =>
        tester.widget<LineChart>(find.byType(LineChart)).data.lineBarsData;
    final field = find.byType(TextField);

    await tester.tap(find.text('Amount'));
    await tester.pumpAndSettle();
    await tester.enterText(field, '100000');
    await tester.pumpAndSettle();
    expect(find.text('Extra paid now'), findsOneWidget);
    expect(lines().map((l) => l.spots.first.y), [959536, 859536]);
    expect(lines().first.spots.length, 57);
    expect(lines().last.spots.length, lessThan(57));
    expect(lines().last.spots.last.y, closeTo(0, 0.5));
    final shorter = lines().last.spots.length;

    // Only the text changes: everything below follows.
    await tester.enterText(field, '300000');
    await tester.pumpAndSettle();
    expect(lines().last.spots.first.y, 659536);
    expect(lines().last.spots.length, lessThan(shorter));

    // Every month pays the EMI and the extra, and an opened year stays open.
    await tester.tap(find.text('Every month'));
    await tester.pumpAndSettle();
    await tester.enterText(field, '1000');
    await tester.pumpAndSettle();
    expect(find.text('₹22,696'), findsNWidgets(12));
    await tester.enterText(field, '2000');
    await tester.pumpAndSettle();
    expect(find.text('₹23,696'), findsNWidgets(12));

    // Nothing to add: the plan as it is now.
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    expect(lines().length, 1);
    expect(find.text('₹21,696'), findsNWidgets(12));
    expect(tester.takeException(), isNull);

    // More than is owed clears the loan at once.
    await tester.tap(find.text('Once, now'));
    await tester.enterText(field, '5000000');
    await tester.pumpAndSettle();
    expect(find.text('Extra paid now'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('touching the chart shows both balances', (tester) async {
    await show(tester, LoanReportScreen(loan: loan(), currency: '₹'));
    final chart = find.byType(LineChart);
    final touch = await tester.startGesture(tester.getCenter(chart));
    await tester.pump(const Duration(milliseconds: 600));
    await touch.moveBy(const Offset(8, 0));
    await tester.pump();
    await touch.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('principal paid can be entered, and follows a payment', (
    tester,
  ) async {
    await DataManager.saveLoans([loan(principalPaid: null)]);
    await show(
      tester,
      EditLoanScreen(loan: loan(principalPaid: null), currency: '₹'),
    );
    final field = find.widgetWithText(
      TextFormField,
      'Principal Paid (optional)',
    );
    await tester.enterText(field, '90000');
    await tester.tap(find.text('Update Loan Details'));
    await tester.pumpAndSettle();
    expect(find.text("Can't be more than the total paid"), findsOneWidget);

    await tester.enterText(field, '49880');
    await tester.pumpAndSettle();
    expect(find.text('₹36,904.00'), findsOneWidget);
    expect(find.text('₹9,59,536.00'), findsOneWidget);

    expect(find.text('Record Payment'), findsNothing);
    await tester.tap(find.text('Update Loan Details'));
    await tester.pumpAndSettle();
    final saved = (await DataManager.getLoans()).single;
    expect((saved.principalPaid, saved.totalPaid), (49880, 86784));
    expect(saved.nextDueDate, DateTime(2027, 1, 5));
  });

  testWidgets('each loan opens its report', (tester) async {
    await show(
      tester,
      LoansScreen(loans: [loan()], currency: '₹', onChanged: () {}),
    );
    await tester.tap(find.text(loan().name));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report & calculator'));
    await tester.pumpAndSettle();
    expect(find.text('Loan Report'), findsOneWidget);
  });
}
