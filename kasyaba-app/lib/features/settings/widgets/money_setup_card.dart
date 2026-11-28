import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/validated_input.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';

/// "15th and 30th", or a date-based schedule spelled out.
String describePaydaySchedule(String? frequency, String schedule) {
  final anchored = RegExp(r'^from (\d{4}-\d{2}-\d{2})$').firstMatch(schedule);
  final date = anchored == null
      ? null
      : DateTime.tryParse(anchored.group(1)!);
  if (date == null) return schedule.replaceAll('&', 'and');
  return switch (frequency) {
    'weekly' => 'Every ${DateFormat('EEEE').format(date)}',
    'bi-weekly' => 'Every other ${DateFormat('EEEE').format(date)}',
    _ => 'Monthly from ${DateFormat('MMM d').format(date)}',
  };
}

/// Profile summary of income, payday and the safety buffer.
class MoneySetupCard extends ConsumerWidget {
  final UserProfile profile;

  /// Opens the salary and payday settings.
  final VoidCallback onEdit;

  const MoneySetupCard({
    super.key,
    required this.profile,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final salary = profile.salaryAmount;
    final schedule = profile.paydaySchedule ?? '15th & 30th';
    final remembered = ref.watch(incomeTypeProvider).valueOrNull;
    final incomeType = profile.incomeType ?? remembered;
    final isAllowance = incomeType == 'allowance';
    final buffer = profile.minimumBalanceThreshold ?? 0;
    final dashboard = ref.watch(dashboardProvider).valueOrNull;
    final now = DateTime.now();
    final dailySpend = (dashboard?.expenses.toDouble() ?? 0) / now.day;

    final next = computeNextPayday(
      now,
      frequency: profile.paydayFrequency,
      schedule: schedule,
    );
    final days = next.difference(DateUtils.dateOnly(now)).inDays;

    final muted = GoogleFonts.dmSans(
      fontSize: 13,
      color: colors.textSecondary,
    );
    final strong = GoogleFonts.dmSans(
      fontSize: 15.5,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );

    Widget row(String label, String value, {VoidCallback? onTap}) => InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: muted),
                  const SizedBox(height: 2),
                  Text(value, style: strong),
                ],
              ),
            ),
            if (onTap != null)
              Icon(Icons.edit_outlined, size: 17, color: colors.textSecondary),
          ],
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(19, 12, 19, 8),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Your money setup',
                  style: strong.copyWith(fontSize: 17),
                ),
              ),
              if (salary != null)
                Tooltip(
                  message: isAllowance
                      ? 'Edit allowance settings'
                      : 'Edit salary & payday settings',
                  child: TextButton(
                    onPressed: onEdit,
                    child: Text('Edit', style: strong.copyWith(fontSize: 14)),
                  ),
                ),
            ],
          ),
          if (salary == null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                switch (incomeType) {
                  'other' =>
                    'No regular salary or allowance. Add one here if that changes.',
                  'allowance' =>
                    'Add your allowance to unlock safe-to-spend and forecast calculations.',
                  'salary' =>
                    'Add your net pay to unlock safe-to-spend, payday, and forecast calculations.',
                  _ =>
                    'Add your salary or allowance to unlock safe-to-spend and forecast calculations.',
                },
                style: muted.copyWith(height: 1.4),
              ),
            ),
            PillButton(
              label: switch (incomeType) {
                'other' => 'Add regular income',
                'allowance' => 'Set allowance',
                'salary' => 'Set salary',
                _ => 'Set income',
              },
              variant: PillButtonVariant.secondary,
              height: 48,
              onPressed: onEdit,
            ),
          ] else ...[
            row(
              'Income',
              '${isAllowance ? 'Allowance' : 'Salary'} · ${CurrencyFormatter.format(salary)} a month',
            ),
            Divider(height: 1, color: colors.divider),
            row(
              isAllowance ? 'Allowance day' : 'Payday',
              '${describePaydaySchedule(profile.paydayFrequency, schedule)} · next in $days ${days == 1 ? 'day' : 'days'}',
            ),
          ],
          Divider(height: 1, color: colors.divider),
          row(
            'Safety buffer',
            buffer <= 0
                ? 'Not set'
                : dailySpend > 0
                ? '${CurrencyFormatter.format(buffer)} · about ${(buffer / dailySpend).floor()} days of spending'
                : CurrencyFormatter.format(buffer),
            onTap: () => showSafetyBufferSheet(context, ref, buffer),
          ),
        ],
      ),
    );
  }
}

Future<void> showSafetyBufferSheet(
  BuildContext context,
  WidgetRef ref,
  double current,
) {
  if (!ref.read(isOnlineProvider)) {
    KasyabaToast.showInfo(
      context,
      'Changing the safety buffer needs an internet connection.',
    );
    return Future.value();
  }
  return showKasyabaSheet<void>(
    context: context,
    builder: (_) => _SafetyBufferSheet(current: current),
  );
}

class _SafetyBufferSheet extends ConsumerStatefulWidget {
  final double current;

  const _SafetyBufferSheet({required this.current});

  @override
  ConsumerState<_SafetyBufferSheet> createState() => _SafetyBufferSheetState();
}

class _SafetyBufferSheetState extends ConsumerState<_SafetyBufferSheet> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.current > 0 ? widget.current.toStringAsFixed(2) : '',
  );
  bool _isSaving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = double.tryParse(_amount.text.trim()) ?? 0;
    setState(() => _isSaving = true);
    try {
      await ref
          .read(transactionMutatorProvider)
          .updateProfile(minimumBalanceThreshold: value);
      ref.invalidate(userProfileProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(e, fallback: 'Could not save the safety buffer.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return AppSheet(
      color: colors.card,
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Safety buffer',
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Money you want to keep untouched. KasyaBa? warns you when a purchase would use it.',
            style: GoogleFonts.dmSans(
              fontSize: 13.5,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('safety-buffer'),
            controller: _amount,
            autofocus: true,
            inputFormatters: [currencyAmountInputFormatter],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: GoogleFonts.dmSans(color: colors.textPrimary, fontSize: 17),
            decoration: const InputDecoration(
              prefixText: '₱ ',
              labelText: 'Amount',
              hintText: '0',
            ),
          ),
          const SizedBox(height: 16),
          PillButton(
            label: 'Save buffer',
            isLoading: _isSaving,
            onPressed: _isSaving ? null : _save,
          ),
        ],
      ),
    );
  }
}
