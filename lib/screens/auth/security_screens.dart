import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../theme/app_colors.dart';
import '../../widgets/app_logo.dart';

enum SecurityAuthType {
  pin,
  biometric,
  both;

  static SecurityAuthType fromString(String? value) {
    return SecurityAuthType.values.firstWhere(
      (type) => type.name == value,
      orElse: () => SecurityAuthType.pin,
    );
  }
}

class SecurityPreferences {
  static const enabledKey = 'security_enabled';
  static const typeKey = 'security_type';
  static const pinHashKey = 'security_pin_hash';
  static const _pinSalt = 'spendwise_pin_v1';

  static String hashPin(String pin) {
    return sha256.convert(utf8.encode('$_pinSalt:$pin')).toString();
  }

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(enabledKey) ?? false;
  }

  static Future<SecurityAuthType> authType() async {
    final prefs = await SharedPreferences.getInstance();
    return SecurityAuthType.fromString(prefs.getString(typeKey));
  }

  static Future<bool> hasPin() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(pinHashKey) ?? '').isNotEmpty;
  }

  static Future<bool> verifyPin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(pinHashKey) == hashPin(pin);
  }

  static Future<void> savePin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(pinHashKey, hashPin(pin));
  }
}

class AppLockScreen extends StatefulWidget {
  final VoidCallback onAuthenticated;

  const AppLockScreen({super.key, required this.onAuthenticated});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen>
    with SingleTickerProviderStateMixin {
  final LocalAuthentication _localAuth = LocalAuthentication();

  SecurityAuthType _authType = SecurityAuthType.pin;
  String _pin = '';
  bool _loading = true;
  bool _showPin = false;
  bool _authInProgress = false;
  String? _message;

  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _shakeAnimation =
        TweenSequence<double>([
          TweenSequenceItem(tween: Tween(begin: 0, end: 14), weight: 1),
          TweenSequenceItem(tween: Tween(begin: 14, end: -14), weight: 2),
          TweenSequenceItem(tween: Tween(begin: -14, end: 9), weight: 2),
          TweenSequenceItem(tween: Tween(begin: 9, end: -5), weight: 1),
          TweenSequenceItem(tween: Tween(begin: -5, end: 0), weight: 1),
        ]).animate(
          CurvedAnimation(parent: _shakeController, curve: Curves.easeInOut),
        );
    _load();
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final type = await SecurityPreferences.authType();
    if (!mounted) return;

    setState(() {
      _authType = type;
      _showPin = type == SecurityAuthType.pin || type == SecurityAuthType.both;
      _loading = false;
    });

    if (type == SecurityAuthType.biometric || type == SecurityAuthType.both) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (mounted) {
          await _authenticateWithBiometrics(autoStarted: true);
        }
      });
    }
  }

  Future<void> _authenticateWithBiometrics({bool autoStarted = false}) async {
    if (_authInProgress) return;

    setState(() {
      _authInProgress = true;
      _message = null;
    });

    try {
      // Without a PIN of the app's own, the phone's screen lock is the way in
      // when a fingerprint doesn't work.
      final hasPin = _authType == SecurityAuthType.both;
      final available = hasPin
          ? await _localAuth.canCheckBiometrics &&
                (await _localAuth.getAvailableBiometrics()).isNotEmpty
          : await _localAuth.isDeviceSupported();

      if (!available) {
        if (mounted) {
          setState(() {
            _message = hasPin
                ? 'Biometric authentication is unavailable.'
                : "Set a screen lock in your phone's settings, then try "
                      'again.';
            _showPin = _authType == SecurityAuthType.both;
          });
        }
        return;
      }

      final authenticated = await _localAuth.authenticate(
        localizedReason: 'Authenticate to open SpendWise',
        options: AuthenticationOptions(
          biometricOnly: hasPin,
          stickyAuth: true,
        ),
      );

      if (authenticated && mounted) {
        widget.onAuthenticated();
      } else if (mounted) {
        setState(() {
          _message = 'Authentication cancelled.';
          _showPin = _authType == SecurityAuthType.both;
        });
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _message = _biometricErrorMessage(error, autoStarted: autoStarted);
          _showPin = _authType == SecurityAuthType.both;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _authInProgress = false);
      }
    }
  }

  String _biometricErrorMessage(
    PlatformException error, {
    required bool autoStarted,
  }) {
    switch (error.code) {
      case 'NotAvailable':
      case 'not_available':
        return 'Biometric authentication is not available on this device.';
      case 'NotEnrolled':
      case 'not_enrolled':
        return 'No fingerprint or face unlock is enrolled on this device.';
      case 'LockedOut':
      case 'locked_out':
      case 'PermanentlyLockedOut':
      case 'permanently_locked_out':
        return _authType == SecurityAuthType.both
            ? 'Biometric authentication is locked. Use your PIN.'
            : "Too many tries. Unlock the phone with its own PIN or pattern, "
                  'then try again.';
      case 'PasscodeNotSet':
      case 'passcode_not_set':
        return 'Set a device screen lock before using biometrics.';
      case 'no_fragment_activity':
        return 'Rebuild and reinstall the app to enable biometrics.';
      default:
        return autoStarted
            ? 'Biometric prompt was not ready. Tap the fingerprint icon to try again.'
            : error.message ?? 'Could not start biometric authentication.';
    }
  }

  void _enterDigit(String digit) {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += digit;
      _message = null;
    });
    if (_pin.length == 4) {
      _verifyPin();
    }
  }

  void _deleteDigit() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _verifyPin() async {
    final valid = await SecurityPreferences.verifyPin(_pin);
    if (valid) {
      widget.onAuthenticated();
      return;
    }

    _shakeController.forward(from: 0);
    await Future.delayed(const Duration(milliseconds: 450));
    if (!mounted) return;
    setState(() {
      _pin = '';
      _message = 'Incorrect PIN. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: _SecurityBackground(
        child: SafeArea(
          // Scrolls when the PIN pad is taller than the screen (landscape,
          // large text).
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _SecurityLogo(),
                  const SizedBox(height: 8),
                  Text(
                    _authType == SecurityAuthType.both
                        ? 'Use biometric or enter your PIN'
                        : _showPin
                        ? 'Enter your PIN'
                        : 'Authenticate to continue',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 42),
                  if (_showPin) ...[
                    AnimatedBuilder(
                      animation: _shakeAnimation,
                      builder: (context, child) {
                        return Transform.translate(
                          offset: Offset(_shakeAnimation.value, 0),
                          child: child,
                        );
                      },
                      child: _PinDots(length: _pin.length),
                    ),
                    _MessageText(message: _message),
                    const SizedBox(height: 34),
                    _PinPad(
                      onDigit: _enterDigit,
                      onDelete: _deleteDigit,
                      leadingButton: _authType == SecurityAuthType.both
                          ? _PinPadIconButton(
                              icon: Icons.fingerprint,
                              tooltip: 'Use biometric authentication',
                              onTap: _authenticateWithBiometrics,
                            )
                          : null,
                    ),
                  ] else ...[
                    _BiometricButton(
                      loading: _authInProgress,
                      onTap: _authenticateWithBiometrics,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _authInProgress
                          ? 'Waiting for authentication'
                          : 'Tap to retry',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 14,
                      ),
                    ),
                    _MessageText(message: _message),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SetPinScreen extends StatefulWidget {
  const SetPinScreen({super.key});

  @override
  State<SetPinScreen> createState() => _SetPinScreenState();
}

class _SetPinScreenState extends State<SetPinScreen> {
  String _pin = '';
  String _confirmation = '';
  bool _confirming = false;
  String? _message;

  String get _activePin => _confirming ? _confirmation : _pin;

  void _enterDigit(String digit) {
    setState(() => _message = null);

    if (_confirming) {
      if (_confirmation.length >= 4) return;
      setState(() => _confirmation += digit);
      if (_confirmation.length == 4) {
        _finish();
      }
      return;
    }

    if (_pin.length >= 4) return;
    setState(() => _pin += digit);
    if (_pin.length == 4) {
      Future.delayed(const Duration(milliseconds: 160), () {
        if (mounted) setState(() => _confirming = true);
      });
    }
  }

  void _deleteDigit() {
    setState(() {
      _message = null;
      if (_confirming && _confirmation.isNotEmpty) {
        _confirmation = _confirmation.substring(0, _confirmation.length - 1);
      } else if (!_confirming && _pin.isNotEmpty) {
        _pin = _pin.substring(0, _pin.length - 1);
      }
    });
  }

  Future<void> _finish() async {
    if (_pin == _confirmation) {
      await SecurityPreferences.savePin(_pin);
      if (mounted) Navigator.pop(context, true);
      return;
    }

    setState(() {
      _message = "PINs don't match. Try again.";
      _pin = '';
      _confirmation = '';
      _confirming = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: _SecurityBackground(
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.topLeft,
                child: IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              // Shrinks to fit small phones and large text.
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      children: [
                        const _SecurityLogo(),
                        const SizedBox(height: 18),
                        Text(
                          _confirming ? 'Confirm your PIN' : 'Set a new PIN',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _confirming
                              ? 'Re-enter the PIN to confirm'
                              : 'Choose 4 digits',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 38),
                        _PinDots(length: _activePin.length),
                        _MessageText(message: _message),
                        const SizedBox(height: 34),
                        _PinPad(onDigit: _enterDigit, onDelete: _deleteDigit),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  final LocalAuthentication _localAuth = LocalAuthentication();

  bool _loading = true;
  bool _enabled = false;
  bool _hasPin = false;
  bool _biometricAvailable = false;
  SecurityAuthType _authType = SecurityAuthType.pin;
  List<BiometricType> _availableBiometrics = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    var biometricAvailable = false;
    var availableBiometrics = <BiometricType>[];

    try {
      availableBiometrics = await _localAuth.getAvailableBiometrics();
      biometricAvailable =
          await _localAuth.canCheckBiometrics && availableBiometrics.isNotEmpty;
    } catch (_) {
      biometricAvailable = false;
    }

    if (!mounted) return;
    setState(() {
      _enabled = prefs.getBool(SecurityPreferences.enabledKey) ?? false;
      _authType = SecurityAuthType.fromString(
        prefs.getString(SecurityPreferences.typeKey),
      );
      _hasPin =
          (prefs.getString(SecurityPreferences.pinHashKey) ?? '').isNotEmpty;
      _biometricAvailable = biometricAvailable;
      _availableBiometrics = availableBiometrics;
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_enabled) {
      final needsPin =
          _authType == SecurityAuthType.pin ||
          _authType == SecurityAuthType.both;
      final needsBiometric =
          _authType == SecurityAuthType.biometric ||
          _authType == SecurityAuthType.both;

      if (needsPin && !_hasPin) {
        _showSnackBar('Set a PIN before enabling this lock method.');
        return;
      }

      if (needsBiometric && !_biometricAvailable) {
        _showSnackBar(
          'Biometric authentication is not available on this device.',
        );
        return;
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(SecurityPreferences.enabledKey, _enabled);
    await prefs.setString(SecurityPreferences.typeKey, _authType.name);

    if (mounted) {
      _showSnackBar('Security settings saved.');
      Navigator.pop(context, true);
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _openSetPin() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const SetPinScreen()),
    );
    if (saved == true && mounted) {
      setState(() => _hasPin = true);
    }
  }

  String get _biometricLabel {
    if (_availableBiometrics.contains(BiometricType.face)) {
      return 'Face authentication';
    }
    if (_availableBiometrics.contains(BiometricType.fingerprint)) {
      return 'Fingerprint';
    }
    return 'Biometric authentication';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('App Security'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          TextButton(
            onPressed: _loading ? null : _save,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Save'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: SwitchListTile.adaptive(
                    secondary: Icon(
                      _enabled ? Icons.lock_outline : Icons.lock_open_outlined,
                      color: colorScheme.primary,
                    ),
                    title: const Text('App Lock'),
                    subtitle: const Text(
                      'Ask for authentication when SpendWise opens',
                    ),
                    value: _enabled,
                    onChanged: (value) => setState(() => _enabled = value),
                  ),
                ),
                if (_enabled) ...[
                  const SizedBox(height: 16),
                  _SectionLabel(label: 'Authentication Method'),
                  const SizedBox(height: 8),
                  if (_biometricAvailable) ...[
                    _AuthTypeTile(
                      icon: Icons.fingerprint,
                      title: _biometricLabel,
                      subtitle: 'Use fingerprint or face unlock',
                      value: SecurityAuthType.biometric,
                      groupValue: _authType,
                      onChanged: (value) => setState(() => _authType = value),
                    ),
                    const SizedBox(height: 8),
                  ],
                  _AuthTypeTile(
                    icon: Icons.pin_outlined,
                    title: 'PIN',
                    subtitle: 'Use a 4-digit app PIN',
                    value: SecurityAuthType.pin,
                    groupValue: _authType,
                    onChanged: (value) => setState(() => _authType = value),
                  ),
                  if (_biometricAvailable) ...[
                    const SizedBox(height: 8),
                    _AuthTypeTile(
                      icon: Icons.security,
                      title: 'Biometric or PIN',
                      subtitle: 'Unlock with either method',
                      value: SecurityAuthType.both,
                      groupValue: _authType,
                      onChanged: (value) => setState(() => _authType = value),
                    ),
                  ],
                  if (_authType == SecurityAuthType.pin ||
                      _authType == SecurityAuthType.both) ...[
                    const SizedBox(height: 16),
                    _SectionLabel(label: 'PIN'),
                    const SizedBox(height: 8),
                    Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.password_outlined,
                          color: colorScheme.primary,
                        ),
                        title: Text(_hasPin ? 'Change PIN' : 'Set PIN'),
                        subtitle: Text(
                          _hasPin
                              ? 'Update your 4-digit app PIN'
                              : 'Required before saving this lock method',
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: _openSetPin,
                          child: Text(_hasPin ? 'Change' : 'Set'),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer.withValues(
                        alpha: 0.5,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, color: colorScheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'App lock starts the next time you open SpendWise.',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _SecurityBackground extends StatelessWidget {
  final Widget child;

  const _SecurityBackground({required this.child});

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        child: child,
      ),
    );
  }
}

class _SecurityLogo extends StatelessWidget {
  const _SecurityLogo();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The artwork has a white background; the circle makes it a badge.
        ClipOval(
          child: Image.asset(
            'assets/icon/spendwise_rupee_spin_upright.gif',
            width: 96,
            height: 96,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'SpendWise',
          style: TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
          ),
        ),
      ],
    );
  }
}

class _PinDots extends StatelessWidget {
  final int length;

  const _PinDots({required this.length});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        4,
        (index) => Container(
          width: 16,
          height: 16,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: index < length
                ? Colors.white
                : Colors.white.withValues(alpha: 0.24),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.62),
              width: 2,
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageText extends StatelessWidget {
  final String? message;

  const _MessageText({required this.message});

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: message == null
          ? const SizedBox(height: 36)
          : Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                message!,
                key: ValueKey(message),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFCDD2),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
    );
  }
}

class _BiometricButton extends StatelessWidget {
  final bool loading;
  final VoidCallback onTap;

  const _BiometricButton({required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      onTap: loading ? null : onTap,
      radius: 62,
      child: Container(
        width: 118,
        height: 118,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.38),
            width: 2,
          ),
        ),
        child: Center(
          child: loading
              ? const CircularProgressIndicator(color: Colors.white)
              : const Icon(Icons.fingerprint, size: 64, color: Colors.white),
        ),
      ),
    );
  }
}

class _PinPadIconButton {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _PinPadIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
}

class _PinPad extends StatelessWidget {
  final void Function(String digit) onDigit;
  final VoidCallback onDelete;
  final _PinPadIconButton? leadingButton;

  const _PinPad({
    required this.onDigit,
    required this.onDelete,
    this.leadingButton,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          children: [
            _buildRow(['1', '2', '3']),
            const SizedBox(height: 16),
            _buildRow(['4', '5', '6']),
            const SizedBox(height: 16),
            _buildRow(['7', '8', '9']),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                leadingButton == null
                    ? const SizedBox(width: 72, height: 72)
                    : _button(
                        tooltip: leadingButton!.tooltip,
                        onTap: leadingButton!.onTap,
                        child: Icon(
                          leadingButton!.icon,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                _digitButton('0'),
                _button(
                  tooltip: 'Delete',
                  onTap: onDelete,
                  child: const Icon(
                    Icons.backspace_outlined,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: digits.map(_digitButton).toList(),
    );
  }

  Widget _digitButton(String digit) {
    return _button(
      tooltip: digit,
      onTap: () => onDigit(digit),
      child: Text(
        digit,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 28,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _button({
    required String tooltip,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 38,
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.15),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.25),
              width: 1.5,
            ),
          ),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String label;

  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _AuthTypeTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final SecurityAuthType value;
  final SecurityAuthType groupValue;
  final ValueChanged<SecurityAuthType> onChanged;

  const _AuthTypeTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.groupValue,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final selected = value == groupValue;

    return Card(
      child: ListTile(
        leading: Icon(
          icon,
          color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: Icon(
          selected ? Icons.check_circle : Icons.radio_button_unchecked,
          color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
        selected: selected,
        onTap: () => onChanged(value),
      ),
    );
  }
}
