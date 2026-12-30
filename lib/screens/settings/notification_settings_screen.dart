import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../models/models.dart';
import '../../services/budget_warnings.dart';
import '../../services/notification_service.dart';
import '../../services/reminders.dart';
import '../../theme/app_colors.dart';
import '../../widgets/app_logo.dart';

// ── Screen ────────────────────────────────────────────────────────────────────

class NotificationSettingsScreen extends StatefulWidget {
  final List<Loan> loans;
  final List<CreditCard> creditCards;
  final String currency;

  const NotificationSettingsScreen({
    super.key,
    required this.loans,
    required this.creditCards,
    required this.currency,
  });

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  ReminderSettings? _settings;
  bool _budgetOn = true;
  int _budgetAt = 80;
  bool _allowed = true;
  bool _canExactAlarm = true;
  late final AppLifecycleListener _lifecycle;

  /// Changes are saved and planned one after another. One that is waiting
  /// takes along whatever is changed before its turn.
  Future<void> _queue = Future.value();
  final Set<Reminder> _waiting = {};

  @override
  void initState() {
    super.initState();
    // The permissions are given on another screen.
    _lifecycle = AppLifecycleListener(onResume: _checkPermissions);
    _load();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await ReminderSettings.load();
    final (:on, :at) = await BudgetWarnings.settings();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _budgetOn = on;
      _budgetAt = at;
    });
    await _checkPermissions();
  }

  Future<void> _checkPermissions() async {
    final allowed = await NotificationService.areAllowed();
    final canExact = await NotificationService.canScheduleExactAlarms();
    if (!mounted) return;
    setState(() {
      _allowed = allowed;
      _canExactAlarm = canExact;
    });
  }

  /// Saves and plans [r] after [change].
  void _change(Reminder r, VoidCallback change) {
    setState(change);
    if (!_waiting.add(r)) return;
    final settings = _settings!;
    _queue = _queue.then((_) async {
      _waiting.remove(r);
      try {
        await settings.save(r);
        await settings.plan(
          r,
          loans: widget.loans,
          cards: widget.creditCards,
          currency: widget.currency,
        );
      } catch (e) {
        debugPrint('Reminder not saved: $e');
        if (mounted) _say("Couldn't set this reminder. Please try again.");
      }
    });
  }

  Future<void> _changeBudget({bool? on, int? at}) async {
    if (on == true && !await _allow()) return;
    setState(() {
      _budgetOn = on ?? _budgetOn;
      _budgetAt = at ?? _budgetAt;
    });
    await BudgetWarnings.save(on: _budgetOn, at: _budgetAt);
  }

  Future<void> _toggle(Reminder r, bool on) async {
    if (!on) return _change(r, () => _settings!.on.remove(r));
    if (!await _allow()) return;
    _change(r, () => _settings!.on.add(r));
    final (title, body) = _describe(r);
    try {
      await NotificationService.showReminderOn(r.index, title, body);
    } catch (e) {
      debugPrint('Reminder not confirmed: $e');
    }
    _checkPermissions();
  }

  /// Asks for notifications, and says so if they are blocked.
  Future<bool> _allow() async {
    final allowed = await NotificationService.requestPermissions();
    if (!mounted) return false;
    setState(() => _allowed = allowed);
    if (!allowed) {
      _say(
        'Notifications are blocked for SpendWise',
        action: const SnackBarAction(
          label: 'Settings',
          onPressed: openAppSettings,
        ),
      );
    }
    return allowed;
  }

  /// What the notification says when [r] is switched on.
  (String, String) _describe(Reminder r) {
    final s = _settings!;
    final at = 'at ${s.times[r]!.format(context)}';
    String before(String what) =>
        '${s.before[r]} day${s.before[r] == 1 ? '' : 's'} before $what, $at';
    return switch (r) {
      Reminder.transactions => (
        'Transaction reminders are on',
        s.daily ? 'Every day $at' : 'On the days you chose, $at',
      ),
      Reminder.investments => (
        'Investment reminders are on',
        'On day ${s.dayOfMonth} of every month, $at',
      ),
      Reminder.loans => ('Loan reminders are on', before('each EMI is due')),
      Reminder.cards => (
        'Credit card reminders are on',
        before('each payment is due'),
      ),
    };
  }

  void _say(String text, {SnackBarAction? action}) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text), action: action));

  Widget _timeTile(Reminder r) => _TimeTile(
    label: 'Reminder time',
    time: _settings!.times[r]!,
    onChanged: (t) => _change(r, () => _settings!.times[r] = t),
  );

  Widget _beforeTile(Reminder r) => _StepperTile(
    label: 'Days before due date',
    value: _settings!.before[r]!,
    min: 1,
    max: 14,
    onChanged: (v) => _change(r, () => _settings!.before[r] = v),
  );

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Notification Settings'),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
        centerTitle: false,
      ),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                if (!_allowed && s.on.isNotEmpty)
                  _Warning(
                    icon: Icons.notifications_off_outlined,
                    title: 'Notifications Are Blocked',
                    text:
                        'Your reminders are on, but this phone is not letting '
                        'SpendWise show them.',
                    button: 'Open Settings',
                    onPressed: openAppSettings,
                  )
                else if (!_canExactAlarm)
                  const _Warning(
                    icon: Icons.alarm_off_rounded,
                    title: 'Exact Alarm Permission Needed',
                    text:
                        'Without the "Alarms & Reminders" permission, Android '
                        'may show reminders later than the time you set.',
                    button: 'Grant Permission',
                    onPressed: NotificationService.openExactAlarmSettings,
                  ),

                // ── Intro banner ────────────────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.primaryContainer.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.notifications_active,
                        color: Theme.of(context).colorScheme.primary,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Switch on the reminders you want. They come from the app on this phone, and are saved as you change them.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // ── Transactions ─────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.receipt_long,
                  color: const Color(0xFF3B82F6),
                  title: 'Transactions',
                  subtitle: 'Remind you to log daily expenses',
                  enabled: s.on.contains(Reminder.transactions),
                  onToggle: (v) => _toggle(Reminder.transactions, v),
                  children: [
                    _SwitchRow(
                      label: 'Remind every day',
                      value: s.daily,
                      onChanged: (v) =>
                          _change(Reminder.transactions, () => s.daily = v),
                    ),
                    if (!s.daily) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Text(
                          s.days.isEmpty
                              ? 'Choose at least one day'
                              : 'Select days',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: s.days.isEmpty
                                ? AppColors.expense(context)
                                : Colors.grey,
                          ),
                        ),
                      ),
                      _DaySelector(
                        selected: s.days,
                        onChanged: (days) => _change(
                          Reminder.transactions,
                          () => s.days = days,
                        ),
                      ),
                    ],
                    _timeTile(Reminder.transactions),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Investments ──────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.show_chart,
                  color: const Color(0xFF8B5CF6),
                  title: 'Investments',
                  subtitle: 'Monthly reminder to update portfolio values',
                  enabled: s.on.contains(Reminder.investments),
                  onToggle: (v) => _toggle(Reminder.investments, v),
                  children: [
                    _DayOfMonthTile(
                      label: 'Day of month',
                      value: s.dayOfMonth,
                      onChanged: (v) =>
                          _change(Reminder.investments, () => s.dayOfMonth = v),
                    ),
                    _timeTile(Reminder.investments),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Loans ────────────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.request_quote,
                  color: const Color(0xFFF59E0B),
                  title: 'Loans',
                  subtitle: 'Reminder before EMI due dates',
                  enabled: s.on.contains(Reminder.loans),
                  onToggle: (v) => _toggle(Reminder.loans, v),
                  badge:
                      '${widget.loans.where((l) => l.status == 'active').length} active',
                  children: [
                    _beforeTile(Reminder.loans),
                    _timeTile(Reminder.loans),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Credit Cards ─────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.credit_card,
                  color: const Color(0xFF9C27B0),
                  title: 'Credit Cards',
                  subtitle: 'Reminder before payment due dates',
                  enabled: s.on.contains(Reminder.cards),
                  onToggle: (v) => _toggle(Reminder.cards, v),
                  badge:
                      '${widget.creditCards.where((c) => c.isActive).length} active',
                  children: [
                    _beforeTile(Reminder.cards),
                    _timeTile(Reminder.cards),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Budget ───────────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.donut_large_outlined,
                  color: const Color(0xFF00A888),
                  title: 'Budget',
                  subtitle: 'Warn when one runs out, and before it does',
                  enabled: _budgetOn,
                  onToggle: (v) => _changeBudget(on: v),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Row(
                        children: [
                          const Expanded(child: Text('First warning at')),
                          const SizedBox(width: 12),
                          SegmentedButton<int>(
                            showSelectedIcon: false,
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                            ),
                            segments: [
                              for (final p in BudgetWarnings.choices)
                                ButtonSegment(value: p, label: Text('$p%')),
                            ],
                            selected: {_budgetAt},
                            onSelectionChanged: (v) =>
                                _changeBudget(at: v.first),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// Something on the phone that keeps reminders from arriving.
class _Warning extends StatelessWidget {
  final IconData icon;
  final String title, text, button;
  final VoidCallback onPressed;

  const _Warning({
    required this.icon,
    required this.title,
    required this.text,
    required this.button,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final color = AppColors.warning(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: color,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.65),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(onPressed: onPressed, child: Text(button)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Section card ──────────────────────────────────────────────────────────────

class _NotifSection extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final List<Widget> children;
  final String? badge;

  const _NotifSection({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onToggle,
    required this.children,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: enabled
              ? color.withValues(alpha: 0.4)
              : Colors.grey.withValues(alpha: 0.2),
          width: 1.5,
        ),
      ),
      child: Column(
        children: [
          // Header with toggle
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: enabled
                        ? color.withValues(alpha: 0.15)
                        : Colors.grey.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    color: enabled ? color : Colors.grey,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: enabled ? null : Colors.grey,
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                badge!,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: color,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: enabled ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6) : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                        ),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: enabled,
                  onChanged: onToggle,
                  activeThumbColor: color,
                  activeTrackColor: color.withValues(alpha: 0.4),
                ),
              ],
            ),
          ),
          // Settings — only shown when enabled
          if (enabled) ...[
            Divider(height: 1, color: color.withValues(alpha: 0.2)),
            ...children,
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

// ── Setting row widgets ───────────────────────────────────────────────────────

class _SwitchRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      dense: true,
      title: Text(label, style: const TextStyle(fontSize: 14)),
      value: value,
      onChanged: onChanged,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    );
  }
}

class _TimeTile extends StatelessWidget {
  final String label;
  final TimeOfDay time;
  final ValueChanged<TimeOfDay> onChanged;

  const _TimeTile({
    required this.label,
    required this.time,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label, style: const TextStyle(fontSize: 14)),
      trailing: TextButton(
        onPressed: () async {
          final picked = await showTimePicker(
            context: context,
            initialTime: time,
          );
          if (picked != null) onChanged(picked);
        },
        child: Text(
          time.format(context),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _DayOfMonthTile extends StatelessWidget {
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  const _DayOfMonthTile({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
        'Day $value of every month',
        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5)),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove_circle_outline, size: 20),
            onPressed: value > 1 ? () => onChanged(value - 1) : null,
          ),
          Text(
            '$value',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline, size: 20),
            onPressed: value < 28 ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }
}

class _StepperTile extends StatelessWidget {
  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  const _StepperTile({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label, style: const TextStyle(fontSize: 14)),
      subtitle: Text(
        '$value day${value != 1 ? 's' : ''} before',
        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5)),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove_circle_outline, size: 20),
            onPressed: value > min ? () => onChanged(value - 1) : null,
          ),
          Text(
            '$value',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline, size: 20),
            onPressed: value < max ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }
}

class _DaySelector extends StatelessWidget {
  final List<int> selected; // 1=Mon…7=Sun
  final ValueChanged<List<int>> onChanged;

  const _DaySelector({required this.selected, required this.onChanged});

  static const _labels = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _full = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(7, (i) {
          final day = i + 1;
          final on = selected.contains(day);
          return Tooltip(
            message: _full[i],
            child: GestureDetector(
              onTap: () {
                final next = List<int>.from(selected);
                on ? next.remove(day) : next.add(day);
                next.sort();
                onChanged(next);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: on
                      ? const Color(0xFF3B82F6)
                      : const Color(0xFF3B82F6).withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: on
                        ? const Color(0xFF3B82F6)
                        : Colors.grey.withValues(alpha: 0.3),
                  ),
                ),
                child: Center(
                  child: Text(
                    _labels[i],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: on ? Colors.white : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
