import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/app/spendwise_app.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/screens/auth/security_screens.dart';
import 'package:spendwise/screens/main_screen.dart';
import 'package:spendwise/screens/settings/customization_settings.dart';
import 'package:spendwise/theme/app_customization.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/widgets/floating_nav_bar.dart';

void main() {
  Future<void> openApp(WidgetTester tester, Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    DataManager.setFirebaseMode(false);
    AppCustomization.current.value = const AppCustomization();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity'),
      (_) async => ['wifi'],
    );
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
      (_) async => null,
    );
    await tester.pumpWidget(const SpendWiseApp());
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('saved choices apply when the app starts', (tester) async {
    await openApp(tester, {
      'customAccent': 'ocean',
      'customTextSize': 'large',
      'customStartPage': 'accounts',
    });
    final context = tester.element(find.byType(MainScreen));
    expect(Theme.of(context).colorScheme.primary, AppAccent.ocean.primaryLight);
    expect(MediaQuery.textScalerOf(context).scale(100), closeTo(115, 0.01));
    expect(
      tester
          .widget<FloatingPillNavBar>(find.byType(FloatingPillNavBar))
          .selectedIndex,
      AppStartPage.accounts.index,
    );
    await close(tester);
  });

  testWidgets('unknown saved values fall back to the defaults', (tester) async {
    SharedPreferences.setMockInitialValues({'customAccent': 'gone'});
    await AppCustomization.load();
    expect(AppCustomization.current.value.accent, AppAccent.violet);
  });

  testWidgets('choices made in settings are applied and stored', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    AppCustomization.current.value = const AppCustomization();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const Scaffold(
          body: SingleChildScrollView(child: CustomizationSettings()),
        ),
      ),
    );
    await tester.tap(find.text('Forest'));
    await tester.pump();
    await tester.tap(find.text('Large'));
    await tester.pump();
    await tester.tap(find.text('Reports'));
    await tester.pump();

    // Read back from storage, not from what is in memory.
    AppCustomization.current.value = const AppCustomization();
    await AppCustomization.load();
    final saved = AppCustomization.current.value;
    expect(
      (saved.accent, saved.textSize, saved.startPage),
      (AppAccent.forest, AppTextSize.large, AppStartPage.reports),
    );
  });

  testWidgets('locking covers pushed pages and back does not move them', (
    tester,
  ) async {
    await openApp(tester, {SecurityPreferences.enabledKey: true});
    expect(find.byType(AppLockScreen), findsOneWidget);

    // Unlock, open a page on top of home, then send the app to background.
    tester.widget<AppLockScreen>(find.byType(AppLockScreen)).onAuthenticated();
    await tester.pump();
    expect(find.byType(AppLockScreen), findsNothing);
    Navigator.of(tester.element(find.byType(MainScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('private page')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // Lifecycle events right after unlocking are ignored for two seconds of
    // real time (the biometric prompt causes some).
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2100)),
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(seconds: 1));
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.text('private page').hitTestable(), findsNothing);

    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    expect(calls, contains('SystemNavigator.pop'));
    expect(find.text('private page'), findsOneWidget);
    await close(tester);
  });
}
