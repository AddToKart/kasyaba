import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../shared/widgets/pill_button.dart';

/// Profile summary of income and payday.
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
    final now = DateTime.now();

    final next = computeNextPayday(
      now,
      frequency: profile.paydayFrequency,
      schedule: schedule,
    );
    final days = DateTime.utc(next.year, next.month, next.day)
        .difference(DateTime.utc(now.year, now.month, now.day))
        .inDays;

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
            // Pay exactly as entered, per payout: no hidden monthly figure.
            row(
              'Income',
              '${isAllowance ? 'Allowance' : incomeType == 'other' ? 'Income' : 'Salary'} · '
                  '${describePay(salary, profile.paydayFrequency, schedule)}',
            ),
            Divider(height: 1, color: colors.divider),
            row(
              isAllowance ? 'Next allowance' : 'Next payday',
              '${DateFormat('MMM d').format(next)} (in $days ${days == 1 ? 'day' : 'days'})',
            ),
          ],
        ],
      ),
    );
  }
}
