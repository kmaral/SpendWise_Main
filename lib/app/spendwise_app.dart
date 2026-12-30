import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../screens/auth/security_screens.dart';
import '../screens/main_screen.dart';
import '../screens/splash_screen.dart';
import '../theme/app_customization.dart';
import '../utils/budget.dart';
import '../utils/online_orders.dart';
import '../utils/repeats.dart';
import '../theme/app_theme.dart';

class SpendWiseApp extends StatefulWidget {
  const SpendWiseApp({super.key});

  @override
  State<SpendWiseApp> createState() => _SpendWiseAppState();
}

class _SpendWiseAppState extends State<SpendWiseApp>
    with WidgetsBindingObserver {
  ThemeMode _themeMode = ThemeMode.system;
  String _currency = '₹';
  bool _showSplash = true;
  bool _securityEnabled = false;
  bool _authenticated = false;
  DateTime? _ignoreLifecycleUntil;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitial();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    final ignoreUntil = _ignoreLifecycleUntil;
    final ignoringLifecycle =
        ignoreUntil != null && DateTime.now().isBefore(ignoreUntil);

    if (ignoringLifecycle) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      _lockIfStillInactive();
      return;
    }

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _lockIfSecurityEnabled();
    }
  }

  Future<void> _loadInitial() async {
    final prefsLoad = SharedPreferences.getInstance();
    await Future.wait([
      prefsLoad,
      AppCustomization.load(),
      OnlineStores.load(),
      BudgetPlans.load(),
      Repeats.load(),
      Future.delayed(const Duration(milliseconds: 2000)),
    ]);
    final prefs = await prefsLoad;
    final securityEnabled =
        prefs.getBool(SecurityPreferences.enabledKey) ?? false;
    final savedThemeIndex = prefs.getInt('themeMode') ?? ThemeMode.system.index;
    if (mounted) {
      setState(() {
        _themeMode = _themeModeFromIndex(savedThemeIndex);
        _currency = prefs.getString('currency') ?? '₹';
        _securityEnabled = securityEnabled;
        _authenticated = !securityEnabled;
        _showSplash = false;
      });
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final securityEnabled =
        prefs.getBool(SecurityPreferences.enabledKey) ?? false;
    final savedThemeIndex = prefs.getInt('themeMode') ?? ThemeMode.system.index;
    if (mounted) {
      setState(() {
        _themeMode = _themeModeFromIndex(savedThemeIndex);
        _currency = prefs.getString('currency') ?? '₹';
        _securityEnabled = securityEnabled;
      });
    }
  }

  void _handleAuthenticated() {
    _ignoreLifecycleUntil = DateTime.now().add(const Duration(seconds: 2));
    setState(() => _authenticated = true);
  }

  Future<void> _lockIfSecurityEnabled() async {
    final enabled = await SecurityPreferences.isEnabled();
    if (!mounted) return;
    if (_showSplash || !_authenticated) {
      setState(() => _securityEnabled = enabled);
      return;
    }
    setState(() {
      _securityEnabled = enabled;
      if (enabled) {
        _authenticated = false;
      }
    });
  }

  Future<void> _lockIfStillInactive() async {
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted || _lifecycleState != AppLifecycleState.inactive) return;

    final ignoreUntil = _ignoreLifecycleUntil;
    if (ignoreUntil != null && DateTime.now().isBefore(ignoreUntil)) return;

    await _lockIfSecurityEnabled();
  }

  ThemeMode _themeModeFromIndex(int index) {
    return ThemeMode.values[index.clamp(0, ThemeMode.values.length - 1)];
  }

  bool get _locked => !_showSplash && _securityEnabled && !_authenticated;

  /// Back must not move through the pages hidden behind the lock screen.
  /// This observer registers before the navigator's, so it is asked first.
  @override
  Future<bool> didPopRoute() async {
    if (!_locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: AppCustomization.current,
      builder: (context, custom, _) => MaterialApp(
        title: 'SpendWise',
        themeMode: _themeMode,
        theme: buildAppTheme(Brightness.light, custom.accent),
        darkTheme: buildAppTheme(Brightness.dark, custom.accent),
        debugShowCheckedModeBanner: false,
        builder: (context, child) => _buildOverlay(context, child!, custom),
        home: AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          layoutBuilder: (currentChild, previousChildren) {
            return Stack(
              fit: StackFit.expand,
              children: [
                for (final child in previousChildren)
                  Positioned.fill(child: child),
                if (currentChild != null) Positioned.fill(child: currentChild),
              ],
            );
          },
          child: _showSplash
              ? const SplashScreen(key: ValueKey('splash'))
              : MainScreen(
                  key: const ValueKey('main'),
                  currency: _currency,
                  onSettingsChanged: _loadSettings,
                ),
        ),
      ),
    );
  }

  /// Applies the text size and, when locked, covers every open page and
  /// dialog. The lock can't be a page itself: anything opened on top of the
  /// home page would stay visible.
  Widget _buildOverlay(
    BuildContext context,
    Widget pages,
    AppCustomization custom,
  ) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        textScaler: _CombinedTextScaler(
          media.textScaler,
          custom.textSize.scale,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: _locked,
            child: ExcludeSemantics(excluding: _locked, child: pages),
          ),
          if (_locked)
            // Tooltips need an overlay, and this sits above the navigator's.
            // Hero animations belong to that one, so they are off here.
            HeroControllerScope.none(
              child: Navigator(
                onGenerateRoute: (_) => PageRouteBuilder<void>(
                  pageBuilder: (_, _, _) =>
                      AppLockScreen(onAuthenticated: _handleAuthenticated),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The phone's own text size setting multiplied by the in-app choice.
class _CombinedTextScaler extends TextScaler {
  final TextScaler system;
  final double factor;
  const _CombinedTextScaler(this.system, this.factor);

  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is _CombinedTextScaler &&
      other.system == system &&
      other.factor == factor;

  @override
  int get hashCode => Object.hash(system, factor);
}
