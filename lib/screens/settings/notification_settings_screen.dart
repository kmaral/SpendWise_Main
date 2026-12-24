import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/models.dart';
import '../../services/notification_service.dart';
import '../../theme/app_colors.dart';

// ── Prefs keys ────────────────────────────────────────────────────────────────

const _kTxnEnabled = 'notif_txn_enabled';
const _kTxnDaily = 'notif_txn_daily';
const _kTxnDays = 'notif_txn_days'; // "1,3,5"
const _kTxnHour = 'notif_txn_hour';
const _kTxnMin = 'notif_txn_min';

const _kInvEnabled = 'notif_inv_enabled';
const _kInvDay = 'notif_inv_day';
const _kInvHour = 'notif_inv_hour';
const _kInvMin = 'notif_inv_min';

const _kLoanEnabled = 'notif_loan_enabled';
const _kLoanBefore = 'notif_loan_before';
const _kLoanHour = 'notif_loan_hour';
const _kLoanMin = 'notif_loan_min';

const _kCardEnabled = 'notif_card_enabled';
const _kCardBefore = 'notif_card_before';
const _kCardHour = 'notif_card_hour';
const _kCardMin = 'notif_card_min';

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
  bool _loading = true;
  bool _saving = false;
  bool _canExactAlarm = true;

  // Transactions
  bool _txnEnabled = false;
  bool _txnDaily = true;
  List<int> _txnDays = []; // 1=Mon…7=Sun
  TimeOfDay _txnTime = const TimeOfDay(hour: 21, minute: 0);

  // Investments
  bool _invEnabled = false;
  int _invDay = 1;
  TimeOfDay _invTime = const TimeOfDay(hour: 10, minute: 0);

  // Loans
  bool _loanEnabled = false;
  int _loanBefore = 3;
  TimeOfDay _loanTime = const TimeOfDay(hour: 9, minute: 0);

  // Credit Cards
  bool _cardEnabled = false;
  int _cardBefore = 3;
  TimeOfDay _cardTime = const TimeOfDay(hour: 9, minute: 0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final canExact = await NotificationService.canScheduleExactAlarms();
    setState(() {
      _txnEnabled = p.getBool(_kTxnEnabled) ?? false;
      _txnDaily = p.getBool(_kTxnDaily) ?? true;
      final days = p.getString(_kTxnDays) ?? '';
      _txnDays = days.isEmpty ? [] : days.split(',').map(int.parse).toList();
      _txnTime = TimeOfDay(
        hour: p.getInt(_kTxnHour) ?? 21,
        minute: p.getInt(_kTxnMin) ?? 0,
      );

      _invEnabled = p.getBool(_kInvEnabled) ?? false;
      _invDay = p.getInt(_kInvDay) ?? 1;
      _invTime = TimeOfDay(
        hour: p.getInt(_kInvHour) ?? 10,
        minute: p.getInt(_kInvMin) ?? 0,
      );

      _loanEnabled = p.getBool(_kLoanEnabled) ?? false;
      _loanBefore = p.getInt(_kLoanBefore) ?? 3;
      _loanTime = TimeOfDay(
        hour: p.getInt(_kLoanHour) ?? 9,
        minute: p.getInt(_kLoanMin) ?? 0,
      );

      _cardEnabled = p.getBool(_kCardEnabled) ?? false;
      _cardBefore = p.getInt(_kCardBefore) ?? 3;
      _cardTime = TimeOfDay(
        hour: p.getInt(_kCardHour) ?? 9,
        minute: p.getInt(_kCardMin) ?? 0,
      );

      _canExactAlarm = canExact;
      _loading = false;
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);

    // Request permissions first if any category is enabled
    if (_txnEnabled || _invEnabled || _loanEnabled || _cardEnabled) {
      await NotificationService.requestPermissions();
    }

    final p = await SharedPreferences.getInstance();

    // Save prefs
    await p.setBool(_kTxnEnabled, _txnEnabled);
    await p.setBool(_kTxnDaily, _txnDaily);
    await p.setString(_kTxnDays, _txnDays.join(','));
    await p.setInt(_kTxnHour, _txnTime.hour);
    await p.setInt(_kTxnMin, _txnTime.minute);

    await p.setBool(_kInvEnabled, _invEnabled);
    await p.setInt(_kInvDay, _invDay);
    await p.setInt(_kInvHour, _invTime.hour);
    await p.setInt(_kInvMin, _invTime.minute);

    await p.setBool(_kLoanEnabled, _loanEnabled);
    await p.setInt(_kLoanBefore, _loanBefore);
    await p.setInt(_kLoanHour, _loanTime.hour);
    await p.setInt(_kLoanMin, _loanTime.minute);

    await p.setBool(_kCardEnabled, _cardEnabled);
    await p.setInt(_kCardBefore, _cardBefore);
    await p.setInt(_kCardHour, _cardTime.hour);
    await p.setInt(_kCardMin, _cardTime.minute);

    // Schedule / cancel
    if (_txnEnabled) {
      await NotificationService.scheduleTransactionReminder(
        daily: _txnDaily,
        daysOfWeek: _txnDays,
        hour: _txnTime.hour,
        minute: _txnTime.minute,
      );
    } else {
      await NotificationService.cancelTransactions();
    }

    if (_invEnabled) {
      await NotificationService.scheduleInvestmentReminder(
        dayOfMonth: _invDay,
        hour: _invTime.hour,
        minute: _invTime.minute,
      );
    } else {
      await NotificationService.cancelInvestments();
    }

    if (_loanEnabled) {
      await NotificationService.scheduleLoanReminders(
        loans: widget.loans,
        daysBefore: _loanBefore,
        hour: _loanTime.hour,
        minute: _loanTime.minute,
        currency: widget.currency,
      );
    } else {
      await NotificationService.cancelLoans();
    }

    if (_cardEnabled) {
      await NotificationService.scheduleCreditCardReminders(
        cards: widget.creditCards,
        daysBefore: _cardBefore,
        hour: _cardTime.hour,
        minute: _cardTime.minute,
        currency: widget.currency,
      );
    } else {
      await NotificationService.cancelCards();
    }

    if (mounted) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Notification settings saved'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notification Settings'),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
        centerTitle: false,
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Save',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                // ── Exact alarm permission warning (Android 12+) ────────────
                if (Platform.isAndroid && !_canExactAlarm) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.alarm_off_rounded,
                            color: Color(0xFFF59E0B),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Exact Alarm Permission Needed',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Color(0xFFF59E0B),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Android requires "Alarms & Reminders" permission for notifications to fire at the exact time you set. Tap Grant to enable it in system settings.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65),
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 32,
                                child: ElevatedButton(
                                  onPressed: () async {
                                    await NotificationService.openExactAlarmSettings();
                                    // Re-check after returning from settings
                                    final can =
                                        await NotificationService.canScheduleExactAlarms();
                                    if (mounted) {
                                      setState(() => _canExactAlarm = can);
                                    }
                                  },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF59E0B),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    textStyle: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  child: const Text('Grant Permission'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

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
                          'Configure reminders for each section. Changes take effect after saving.',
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
                  enabled: _txnEnabled,
                  onToggle: (v) => setState(() => _txnEnabled = v),
                  children: [
                    _SwitchRow(
                      label: 'Remind every day',
                      value: _txnDaily,
                      onChanged: (v) => setState(() => _txnDaily = v),
                    ),
                    if (!_txnDaily) ...[
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Text(
                          'Select days',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey,
                          ),
                        ),
                      ),
                      _DaySelector(
                        selected: _txnDays,
                        onChanged: (days) => setState(() => _txnDays = days),
                      ),
                    ],
                    _TimeTile(
                      label: 'Reminder time',
                      time: _txnTime,
                      onChanged: (t) => setState(() => _txnTime = t),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Investments ──────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.show_chart,
                  color: const Color(0xFF8B5CF6),
                  title: 'Investments',
                  subtitle: 'Monthly reminder to update portfolio values',
                  enabled: _invEnabled,
                  onToggle: (v) => setState(() => _invEnabled = v),
                  children: [
                    _DayOfMonthTile(
                      label: 'Day of month',
                      value: _invDay,
                      onChanged: (v) => setState(() => _invDay = v),
                    ),
                    _TimeTile(
                      label: 'Reminder time',
                      time: _invTime,
                      onChanged: (t) => setState(() => _invTime = t),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Loans ────────────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.request_quote,
                  color: const Color(0xFFF59E0B),
                  title: 'Loans',
                  subtitle: 'Reminder before EMI due dates',
                  enabled: _loanEnabled,
                  onToggle: (v) => setState(() => _loanEnabled = v),
                  badge:
                      '${widget.loans.where((l) => l.status == 'active').length} active',
                  children: [
                    _StepperTile(
                      label: 'Days before due date',
                      value: _loanBefore,
                      min: 1,
                      max: 14,
                      onChanged: (v) => setState(() => _loanBefore = v),
                    ),
                    _TimeTile(
                      label: 'Reminder time',
                      time: _loanTime,
                      onChanged: (t) => setState(() => _loanTime = t),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // ── Credit Cards ─────────────────────────────────────────────
                _NotifSection(
                  icon: Icons.credit_card,
                  color: const Color(0xFF9C27B0),
                  title: 'Credit Cards',
                  subtitle: 'Reminder before payment due dates',
                  enabled: _cardEnabled,
                  onToggle: (v) => setState(() => _cardEnabled = v),
                  badge:
                      '${widget.creditCards.where((c) => c.isActive).length} active',
                  children: [
                    _StepperTile(
                      label: 'Days before due date',
                      value: _cardBefore,
                      min: 1,
                      max: 14,
                      onChanged: (v) => setState(() => _cardBefore = v),
                    ),
                    _TimeTile(
                      label: 'Reminder time',
                      time: _cardTime,
                      onChanged: (t) => setState(() => _cardTime = t),
                    ),
                  ],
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
