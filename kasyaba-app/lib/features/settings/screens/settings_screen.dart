import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../auth/widgets/auth_widgets.dart';
import '../widgets/money_setup_card.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../tour/tour.dart';
import '../../transactions/widgets/category_picker_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../app/theme/kasyaba_tokens.dart';
import '../../../core/app_info.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../core/utils/password_rules.dart';
import '../../../core/utils/ph_salary_calculator.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../core/utils/validated_input.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _salaryController = TextEditingController();
  final _grossSalaryController = TextEditingController();
  final _allowancesController = TextEditingController();

  @override
  void dispose() {
    _salaryController.dispose();
    _grossSalaryController.dispose();
    _allowancesController.dispose();
    super.dispose();
  }

  void _showSalarySheet(UserProfile profile) {
    _salaryController.clear();
    _grossSalaryController.clear();
    _allowancesController.clear();
    final isOnline = ref.read(isOnlineProvider);

    _salaryController.text = profile.salaryAmount == null
        ? ''
        : '${CurrencyFormatter.toPesos(profile.salaryAmount!)}';
    final formKey = GlobalKey<FormState>();
    var isSubmitting = false;
    var isCalculatorMode = false;
    PhSalaryBreakdown? liveBreakdown;

    // The saved schedule, read back into the same answers as setup asks.
    final savedFrequency =
        PayFrequency.parse(profile.paydayFrequency) ?? PayFrequency.twiceAMonth;
    final savedSchedule = profile.paydaySchedule ?? '15th & 30th';
    var paySchedule = PaySchedule.of(savedFrequency);
    // Twice a month is always two fixed dates.
    const twiceKind = PayFrequency.twiceAMonth;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final anchor = DateTime.tryParse(
      RegExp(r'^from (\d{4}-\d{2}-\d{2})$')
              .firstMatch(savedSchedule.trim())
              ?.group(1) ??
          '',
    );
    final savedDays = [
      for (final m in RegExp(r'\d{1,2}').allMatches(savedSchedule))
        if (anchor == null) int.parse(m.group(0)!),
      if (anchor == null && savedSchedule.toLowerCase().contains('end')) 30,
    ];
    var firstDay = savedDays.isNotEmpty ? savedDays.first : 15;
    var secondDay = savedDays.length > 1 ? savedDays[1] : 30;
    var weekday = anchor?.weekday ?? DateTime.saturday;
    var lastPaid =
        lastPayday(
          today,
          frequency: profile.paydayFrequency,
          schedule: savedSchedule,
        ) ??
        anchor ??
        today;
    const workdays = kDailyWorkdays;
    final dailyRateController = TextEditingController(
      text: profile.dailyRate == null
          ? ''
          : '${CurrencyFormatter.toPesos(profile.dailyRate!)}',
    );

    PayFrequency frequencyNow() => switch (paySchedule) {
      PaySchedule.daily => PayFrequency.daily,
      PaySchedule.weekly => PayFrequency.weekly,
      PaySchedule.twiceAMonth => twiceKind,
      PaySchedule.monthly => PayFrequency.monthly,
    };

    String scheduleNow() {
      final frequency = frequencyNow();
      return buildPaydaySchedule(
        frequency: frequency,
        firstDay: firstDay,
        secondDay: secondDay,
        nextDate: frequency == PayFrequency.every2Weeks
            ? lastPaid
            : nextWeekday(
                today,
                frequency == PayFrequency.daily ? kDailyPayoutWeekday : weekday,
              ),
      );
    }
    final savedIncomeType =
        profile.incomeType ?? ref.read(incomeTypeProvider).valueOrNull;
    var isAllowance = savedIncomeType == 'allowance';
    var isOther = savedIncomeType == 'other';

    void recomputeBreakdown() {
      final gross = double.tryParse(_grossSalaryController.text.trim()) ?? 0.0;
      final allow = double.tryParse(_allowancesController.text.trim()) ?? 0.0;
      liveBreakdown = PhSalaryCalculator.calculate(
        grossBasicSalary: gross,
        nonTaxableAllowances: allow,
      );
    }

    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;

          return AppSheet(
            color: context.kColors.canvas,
            padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + bottomInset),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAllowance
                        ? 'Allowance Settings'
                        : 'Salary & Payday Settings',
                    style: GoogleFonts.bricolageGrotesque(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: context.kColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isAllowance
                        ? 'Set your allowance and when it arrives so KasyaBa? can work out your safe-to-spend and forecast your money.'
                        : 'Set your pay and payout schedule so KasyaBa? can work out your safe-to-spend and forecast your money.',
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      color: context.kColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SlidingSegmentedPill(
                    key: const ValueKey('income-type'),
                    items: const ['Employee', 'Student', 'Prefer not to say'],
                    selectedIndex: isOther
                        ? 2
                        : isAllowance
                        ? 1
                        : 0,
                    height: 52,
                    borderRadius: 26,
                    pillRadius: 22,
                    backgroundColor: context.kColors.card,
                    activeColor: context.kColors.primaryButton,
                    activeTextColor: context.kColors.onPrimaryButton,
                    inactiveTextColor: context.kColors.textSecondary,
                    fontSize: 13,
                    onChanged: (index) {
                      AppHaptics.selectionClick();
                      setModalState(() {
                        isAllowance = index == 1;
                        isOther = index == 2;
                        // Payslip deductions only apply to a salary.
                        if (isAllowance) isCalculatorMode = false;
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  if (!isAllowance) SlidingSegmentedPill(
                    items: const ['Direct Net Pay', 'PH Statutory Calc'],
                    selectedIndex: isCalculatorMode ? 1 : 0,
                    height: 52,
                    borderRadius: 26,
                    pillRadius: 22,
                    backgroundColor: context.kColors.card,
                    activeColor: context.kColors.primaryButton,
                    activeTextColor: context.kColors.onPrimaryButton,
                    inactiveTextColor: context.kColors.textSecondary,
                    fontSize: 13,
                    onChanged: (index) {
                      AppHaptics.selectionClick();
                      setModalState(() {
                        isCalculatorMode = index == 1;
                        if (isCalculatorMode) {
                          recomputeBreakdown();
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      isAllowance || !isCalculatorMode
                          ? 'The amount that lands in your account each payday.'
                          : 'Enter your monthly basic salary before deductions. KasyaBa? estimates SSS, PhilHealth, Pag-IBIG and tax, then splits it over your paydays.',
                      key: ValueKey('$isAllowance-$isCalculatorMode'),
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        color: context.kColors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: paySchedule == PaySchedule.daily
                          ? KeyedSubtree(
                              key: const ValueKey('daily_mode'),
                              child: _sheetInputField(
                                label: isAllowance
                                    ? 'Daily allowance'
                                    : 'Daily rate',
                                controller: dailyRateController,
                                hint: '0.00',
                                onChanged: (_) => setModalState(() {}),
                              ),
                            )
                          : !isCalculatorMode
                          ? KeyedSubtree(
                              key: const ValueKey('direct_mode'),
                              child: _sheetInputField(
                                label: isAllowance
                                    ? 'Allowance per payout'
                                    : 'Take-home pay per payout',
                                controller: _salaryController,
                                hint: '0.00',
                              ),
                            )
                          : KeyedSubtree(
                              key: const ValueKey('calculator_mode'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _sheetInputField(
                                    label: 'Monthly Gross Basic Salary',
                                    controller: _grossSalaryController,
                                    hint: '0.00',
                                    onChanged: (_) =>
                                        setModalState(recomputeBreakdown),
                                  ),
                                  const SizedBox(height: 14),
                                  _sheetInputField(
                                    label: 'Non-Taxable Allowances',
                                    controller: _allowancesController,
                                    hint: '0.00',
                                    onChanged: (_) =>
                                        setModalState(recomputeBreakdown),
                                  ),
                                  if (liveBreakdown != null) ...[
                                    const SizedBox(height: 14),
                                    Container(
                                      padding: const EdgeInsets.all(19),
                                      decoration: BoxDecoration(
                                        color: context.kColors.cardHero,
                                        borderRadius: BorderRadius.circular(
                                          KasyabaTokens.radiusCard,
                                        ),
                                        border: Border.all(
                                          color: context.kColors.cardBorderStrong,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'ESTIMATED NET PAY (PH)',
                                            style: GoogleFonts.dmSans(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: context.kColors.textSecondary,
                                              letterSpacing: 0.8,
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment
                                                    .spaceBetween,
                                            children: [
                                              Text(
                                                'Computed Net Pay:',
                                                style: GoogleFonts.dmSans(
                                                  fontSize: 14,
                                                  color: context.kColors.textSecondary,
                                                ),
                                              ),
                                              Text(
                                                CurrencyFormatter.format(
                                                  liveBreakdown!.netMonthlyPay,
                                                ),
                                                style: GoogleFonts
                                                    .bricolageGrotesque(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      context.kColors.success,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          _buildBreakdownItem(
                                            'Gross Basic',
                                            liveBreakdown!.grossBasicSalary,
                                          ),
                                          _buildBreakdownItem(
                                            'SSS Contribution',
                                            -liveBreakdown!.sssContribution,
                                          ),
                                          _buildBreakdownItem(
                                            'PhilHealth',
                                            -liveBreakdown!
                                                .philHealthContribution,
                                          ),
                                          _buildBreakdownItem(
                                            'Pag-IBIG',
                                            -liveBreakdown!
                                                .pagIbigContribution,
                                          ),
                                          _buildBreakdownItem(
                                            'Withholding Tax',
                                            -liveBreakdown!.withholdingTax,
                                          ),
                                          if (liveBreakdown!
                                                  .nonTaxableAllowances >
                                              0)
                                            _buildBreakdownItem(
                                              'Allowances',
                                              liveBreakdown!
                                                  .nonTaxableAllowances,
                                            ),
                                          const SizedBox(height: 8),
                                          Text(
                                            'Per payout: ${CurrencyFormatter.format((liveBreakdown!.netMonthlyPay / math.max(1, paydaysInMonth(today, frequency: frequencyNow().value, schedule: scheduleNow()).length)).roundToDouble())} (net pay ÷ paydays this month)',
                                            style: GoogleFonts.dmSans(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              color: context.kColors.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Estimate only. Your payslip may differ.',
                                            style: GoogleFonts.dmSans(
                                              fontSize: 12,
                                              color:
                                                  context.kColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _sheetDropdown(
                    label: 'Payout Frequency',
                    value: paySchedule.name,
                    items: [
                      for (final option in PaySchedule.values)
                        DropdownMenuItem(
                          value: option.name,
                          child: Text(option.label),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setModalState(() {
                        paySchedule = PaySchedule.values.byName(value);
                        // Payslip deductions are for a monthly salary.
                        if (paySchedule == PaySchedule.daily) {
                          isCalculatorMode = false;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  ...switch (frequencyNow()) {
                    // Daily pay has nothing else to pick.
                    PayFrequency.daily => const <Widget>[],
                    PayFrequency.weekly => [
                      _sheetDropdown(
                        label: 'Payout day',
                        value: '$weekday',
                        items: [
                          for (var d = 1; d <= 7; d++)
                            DropdownMenuItem(
                              value: '$d',
                              child: Text('Every ${weekdayNames[d - 1]}'),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setModalState(() => weekday = int.parse(value));
                          }
                        },
                      ),
                    ],
                    PayFrequency.every2Weeks => [
                      _sheetDropdown(
                        label: 'Last payday',
                        value: 'last',
                        items: [
                          DropdownMenuItem(
                            value: 'last',
                            child: Text(DateFormat('EEE, MMM d').format(lastPaid)),
                          ),
                          const DropdownMenuItem(
                            value: 'pick',
                            child: Text('Choose another date'),
                          ),
                        ],
                        onChanged: (value) async {
                          if (value != 'pick') return;
                          final picked = await showDatePicker(
                            context: ctx,
                            helpText: 'Last payday',
                            initialDate: lastPaid,
                            firstDate: today.subtract(const Duration(days: 60)),
                            lastDate: today,
                            builder: (pickerContext, child) => Theme(
                              data: kasyabaDatePickerTheme(pickerContext),
                              child: child ?? const SizedBox.shrink(),
                            ),
                          );
                          if (picked != null) {
                            setModalState(() => lastPaid = picked);
                          }
                        },
                      ),
                    ],
                    PayFrequency.twiceAMonth || PayFrequency.monthly => [
                      Row(
                        children: [
                          Expanded(
                            child: _sheetDropdown(
                              label: frequencyNow() == PayFrequency.monthly
                                  ? 'Payday'
                                  : 'First payday',
                              value: '$firstDay',
                              items: [
                                for (var d = 1; d <= 31; d++)
                                  DropdownMenuItem(
                                    value: '$d',
                                    child: Text(ordinalDay(d)),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value != null) {
                                  setModalState(
                                    () => firstDay = int.parse(value),
                                  );
                                }
                              },
                            ),
                          ),
                          if (frequencyNow() == PayFrequency.twiceAMonth) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: _sheetDropdown(
                                label: 'Second payday',
                                value: '$secondDay',
                                items: [
                                  for (var d = 1; d <= 31; d++)
                                    DropdownMenuItem(
                                      value: '$d',
                                      child: Text(ordinalDay(d)),
                                    ),
                                ],
                                onChanged: (value) {
                                  if (value != null) {
                                    setModalState(
                                      () => secondDay = int.parse(value),
                                    );
                                  }
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  },
                  const SizedBox(height: 10),
                  Text(
                    paySchedule == PaySchedule.daily
                        ? 'Counted as $workdays days a week, paid every Saturday: ${CurrencyFormatter.format(dailyPayPerPayout(double.tryParse(dailyRateController.text.trim()) ?? 0, workdays))} a week.'
                        : 'A day past the end of a month becomes its last day.',
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      color: context.kColors.textSecondary,
                    ),
                  ),
                    const SizedBox(height: 20),
                    if (!isOnline) ...[
                      const NeedsInternetNotice(
                        message:
                            'Saving these settings needs an internet connection.',
                      ),
                      const SizedBox(height: 12),
                    ],
                     PillButton(
                      label: 'Save settings',
                      isLoading: isSubmitting,
                      onPressed: isSubmitting || !isOnline
                          ? null
                          : () async {
                              final double? finalSalary;
                              final frequency = frequencyNow();
                              final schedule = scheduleNow();
                              if (frequency == PayFrequency.twiceAMonth &&
                                  firstDay == secondDay) {
                                KasyabaToast.showError(
                                  sheetContext,
                                  'Choose two different paydays.',
                                );
                                return;
                              }
                              final dailyRate = double.tryParse(
                                dailyRateController.text.trim(),
                              );
                              if (frequency == PayFrequency.daily) {
                                if (dailyRate == null || dailyRate <= 0) {
                                  KasyabaToast.showError(
                                    sheetContext,
                                    'Enter your daily rate.',
                                  );
                                  return;
                                }
                                finalSalary =
                                    dailyPayPerPayout(dailyRate, workdays);
                              } else if (isCalculatorMode) {
                                final gross = double.tryParse(
                                  _grossSalaryController.text.trim(),
                                );
                                if (gross == null || gross <= 0) {
                                  KasyabaToast.showError(
                                    sheetContext,
                                    'Enter a monthly gross basic salary greater than zero.',
                                  );
                                  return;
                                }
                                recomputeBreakdown();
                                // Net monthly pay ÷ the paydays in the month.
                                final paydays = paydaysInMonth(
                                  today,
                                  frequency: frequency.value,
                                  schedule: schedule,
                                ).length;
                                finalSalary =
                                    (liveBreakdown!.netMonthlyPay /
                                            math.max(1, paydays))
                                        .roundToDouble();
                              } else {
                                finalSalary = double.tryParse(
                                  _salaryController.text.trim(),
                                );
                                if (finalSalary == null || finalSalary <= 0) {
                                  KasyabaToast.showError(
                                    sheetContext,
                                    isAllowance
                                        ? 'Enter your allowance per payout.'
                                        : 'Enter your take-home pay per payout.',
                                  );
                                  return;
                                }
                              }

                              setModalState(() => isSubmitting = true);
                              try {
                                await ref
                                    .read(transactionMutatorProvider)
                                    .updateProfile(
                                      incomeType: isAllowance
                                          ? 'allowance'
                                          : isOther
                                          ? 'other'
                                          : 'salary',
                                      salaryAmount:
                                          (finalSalary * 100).round() / 100,
                                      paydayFrequency: frequency.value,
                                      paydaySchedule: schedule,
                                      dailyRate:
                                          frequency == PayFrequency.daily
                                          ? dailyRate
                                          : null,
                                      workdaysPerWeek:
                                          frequency == PayFrequency.daily
                                          ? workdays
                                          : null,
                                      clearDailyPay:
                                          frequency != PayFrequency.daily,
                                    );
                                final userId = ref.read(authProvider).userId;
                                if (userId != null) {
                                  await ref
                                      .read(onboardingProvider.notifier)
                                      .saveIncomeType(
                                        userId,
                                        isAllowance
                                            ? 'allowance'
                                            : isOther
                                            ? 'other'
                                            : 'salary',
                                      );
                                  ref.invalidate(incomeTypeProvider);
                                }
                                if (sheetContext.mounted) {
                                  Navigator.of(sheetContext).pop();
                                }
                                if (mounted) {
                                  KasyabaToast.showSuccess(
                                    context,
                                    isAllowance
                                        ? 'Allowance settings updated.'
                                        : 'Salary settings updated.',
                                  );
                                }
                              } catch (error) {
                                if (sheetContext.mounted) {
                                  KasyabaToast.showError(
                                    sheetContext,
                                    friendlyErrorMessage(
                                      error,
                                      fallback:
                                          'Could not save these settings. Please try again.',
                                    ),
                                  );
                                }
                              } finally {
                                if (sheetContext.mounted) {
                                  setModalState(() => isSubmitting = false);
                                }
                              }
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

  Widget _sheetTextInputField({
    required String label,
    required TextEditingController controller,
    required String hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: context.kColors.textSecondary,
            ),
          ),
        ),
        TextField(
          controller: controller,
          style: GoogleFonts.dmSans(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: context.kColors.textPrimary,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: GoogleFonts.dmSans(
              fontSize: 15,
              color: context.kColors.icon.withValues(alpha: 0.4),
            ),
            filled: true,
            fillColor: context.kColors.inputFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 22,
              vertical: 17,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(
                color: context.kColors.cardBorder,
                width: 1.0,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(
                color: context.kColors.icon,
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sheetPasswordInputField({
    required String label,
    required TextEditingController controller,
    required String hint,
    required bool obscure,
    required VoidCallback onToggleObscure,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: context.kColors.textSecondary,
            ),
          ),
        ),
        TextField(
          controller: controller,
          obscureText: obscure,
          style: GoogleFonts.dmSans(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: context.kColors.textPrimary,
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: GoogleFonts.dmSans(
              fontSize: 15,
              color: context.kColors.icon.withValues(alpha: 0.4),
            ),
            filled: true,
            fillColor: context.kColors.inputFill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 22,
              vertical: 17,
            ),
            suffixIcon: GestureDetector(
              onTap: onToggleObscure,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(right: 18, left: 10),
                child: Icon(
                  obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  color: context.kColors.icon,
                  size: 20,
                ),
              ),
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 44,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(
                color: context.kColors.cardBorder,
                width: 1.0,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(
                color: context.kColors.icon,
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showEditProfileSheet(String currentName) {
    AppHaptics.selectionClick();
    final nameController = TextEditingController(text: currentName);
    final isOnline = ref.read(isOnlineProvider);
    var isSubmitting = false;
    String? sheetError;

    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;

          return AppSheet(
            color: context.kColors.canvas,
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Edit Profile',
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: context.kColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Update the display name that KasyaBa? shows.',
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    color: context.kColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                if (sheetError != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: context.kColors.dangerTint,
                      border: Border.all(
                        color: context.kColors.danger.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: context.kColors.danger,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            sheetError!,
                            style: GoogleFonts.dmSans(
                              color: context.kColors.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                _sheetTextInputField(
                  label: 'FULL NAME',
                  controller: nameController,
                  hint: 'e.g. Juan Dela Cruz',
                ),
                const SizedBox(height: 24),
                if (!isOnline) ...[
                  const NeedsInternetNotice(
                    message:
                        'Updating your profile needs an internet connection.',
                  ),
                  const SizedBox(height: 12),
                ],
                PillButton(
                  label: isSubmitting ? 'Saving...' : 'Save Changes',
                  onPressed: (isSubmitting || !isOnline)
                      ? null
                      : () async {
                          final trimmed = nameController.text.trim();
                          if (trimmed.isEmpty) {
                            setModalState(
                              () => sheetError = 'Name cannot be empty.',
                            );
                            return;
                          }
                          setModalState(() {
                            isSubmitting = true;
                            sheetError = null;
                          });
                          try {
                            await ref
                                .read(transactionMutatorProvider)
                                .updateProfile(displayName: trimmed);
                            ref
                                .read(authProvider.notifier)
                                .setDisplayName(trimmed);
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                            if (mounted) {
                              KasyabaToast.showSuccess(
                                context,
                                'Profile updated successfully.',
                              );
                            }
                          } catch (error) {
                            if (sheetContext.mounted) {
                              setModalState(
                                () => sheetError = friendlyErrorMessage(
                                  error,
                                  fallback: 'Could not update profile.',
                                ),
                              );
                            }
                          } finally {
                            if (sheetContext.mounted) {
                              setModalState(() => isSubmitting = false);
                            }
                          }
                        },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showChangePasswordSheet() {
    AppHaptics.selectionClick();
    final currentPasswordController = TextEditingController();
    final newPasswordController = TextEditingController();
    final confirmPasswordController = TextEditingController();
    var isSubmitting = false;
    var obscureCurrent = true;
    var obscureNew = true;
    var obscureConfirm = true;
    String? sheetError;

    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;

          return AppSheet(
            color: context.kColors.canvas,
            padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Change Password',
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: context.kColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Use at least 8 characters, including a number.',
                  style: GoogleFonts.dmSans(
                    fontSize: 14,
                    color: context.kColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                if (sheetError != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: context.kColors.dangerTint,
                      border: Border.all(
                        color: context.kColors.danger.withValues(alpha: 0.35),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: context.kColors.danger,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            sheetError!,
                            style: GoogleFonts.dmSans(
                              color: context.kColors.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                _sheetPasswordInputField(
                  label: 'CURRENT PASSWORD',
                  controller: currentPasswordController,
                  hint: 'Enter your current password',
                  obscure: obscureCurrent,
                  onToggleObscure: () =>
                      setModalState(() => obscureCurrent = !obscureCurrent),
                ),
                const SizedBox(height: 14),
                _sheetPasswordInputField(
                  label: 'NEW PASSWORD',
                  controller: newPasswordController,
                  hint: 'At least 8 characters',
                  obscure: obscureNew,
                  onToggleObscure: () =>
                      setModalState(() => obscureNew = !obscureNew),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: newPasswordController,
                  builder: (_, value, _) =>
                      PasswordStrengthBar(
                        password: value.text,
                        name: ref.read(userProfileProvider).valueOrNull?.displayName,
                        email: ref.read(userProfileProvider).valueOrNull?.email,
                      ),
                ),
                const SizedBox(height: 14),
                _sheetPasswordInputField(
                  label: 'CONFIRM NEW PASSWORD',
                  controller: confirmPasswordController,
                  hint: 'Re-enter your new password',
                  obscure: obscureConfirm,
                  onToggleObscure: () =>
                      setModalState(() => obscureConfirm = !obscureConfirm),
                ),
                const SizedBox(height: 24),
                PillButton(
                  label: isSubmitting ? 'Updating...' : 'Update Password',
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final currentPass = currentPasswordController.text;
                          final newPass = newPasswordController.text;
                          final confirmPass = confirmPasswordController.text;

                          if (currentPass.isEmpty) {
                            setModalState(
                              () => sheetError =
                                  'Please enter your current password.',
                            );
                            return;
                          }
                          final profile = ref
                              .read(userProfileProvider)
                              .valueOrNull;
                          if (!passwordPassesAll(
                            newPass,
                            name: profile?.displayName,
                            email: profile?.email,
                          )) {
                            setModalState(
                              () => sheetError =
                                  'The new password must meet every rule shown.',
                            );
                            return;
                          }
                          if (newPass != confirmPass) {
                            setModalState(
                              () => sheetError =
                                  'New passwords do not match.',
                            );
                            return;
                          }
                          if (currentPass == newPass) {
                            setModalState(
                              () => sheetError =
                                  'New password must be different from your current password.',
                            );
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            sheetError = null;
                          });
                          try {
                            await ref
                                .read(authProvider.notifier)
                                .changePassword(
                                  currentPassword: currentPass,
                                  newPassword: newPass,
                                );
                            if (sheetContext.mounted) {
                              Navigator.of(sheetContext).pop();
                            }
                            if (mounted) {
                              KasyabaToast.showSuccess(
                                context,
                                'Password updated successfully.',
                              );
                            }
                          } catch (error) {
                            if (sheetContext.mounted) {
                              setModalState(
                                () => sheetError = friendlyErrorMessage(
                                  error,
                                  fallback: 'Failed to update password.',
                                ),
                              );
                            }
                          } finally {
                            if (sheetContext.mounted) {
                              setModalState(() => isSubmitting = false);
                            }
                          }
                        },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sheetInputField({
    required String label,
    required TextEditingController controller,
    required String hint,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.kColors.textSecondary,
            ),
          ),
        ),
        Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 21),
          decoration: BoxDecoration(
            color: context.kColors.inputFill,
            borderRadius: BorderRadius.circular(KasyabaTokens.radiusCard),
            border: Border.all(color: context.kColors.cardBorder, width: 1),
          ),
          child: Row(
            children: [
              Text(
                '₱ ',
                style: GoogleFonts.dmSans(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: context.kColors.textPrimary,
                ),
              ),
              Expanded(
                child: TextFormField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [currencyAmountInputFormatter],
                  onChanged: onChanged,
                  style: GoogleFonts.dmSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: context.kColors.textPrimary,
                  ),
                  cursorColor: context.kColors.textPrimary,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: GoogleFonts.dmSans(
                      fontSize: 16,
                      color: context.kColors.icon.withValues(alpha: 0.4),
                    ),
                    filled: false,
                    fillColor: Colors.transparent,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBreakdownItem(String label, double amount) {
    final isDeduction = amount < 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 13,
              color: context.kColors.textSecondary,
            ),
          ),
          Text(
            '${isDeduction ? '-' : ''}${CurrencyFormatter.format(amount.abs())}',
            style: GoogleFonts.dmSans(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDeduction ? context.kColors.danger : context.kColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetDropdown({
    required String label,
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 8),
          child: Text(
            label,
            style: GoogleFonts.dmSans(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: context.kColors.textSecondary,
            ),
          ),
        ),
        Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 21),
          decoration: BoxDecoration(
            color: context.kColors.inputFill,
            borderRadius: BorderRadius.circular(KasyabaTokens.radiusCard),
            border: Border.all(color: context.kColors.cardBorder, width: 1),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              borderRadius: BorderRadius.circular(20),
              dropdownColor: context.kColors.card,
              elevation: 12,
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                color: context.kColors.textPrimary,
                size: 24,
              ),
              style: GoogleFonts.dmSans(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: context.kColors.textPrimary,
              ),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }



  String _themeModeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'Light';
      case ThemeMode.system:
        return 'System (follow device)';
      case ThemeMode.dark:
        return 'Dark';
    }
  }

  void _showAppearanceSheet() {
    AppHaptics.selectionClick();
    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) {
        final current = ref.read(themeModeProvider);

        void select(ThemeMode mode) {
          AppHaptics.selectionClick();
          ref.read(themeModeProvider.notifier).setThemeMode(mode);
          Navigator.of(sheetContext).pop();
        }

        Widget option({
          required String label,
          required IconData icon,
          required ThemeMode mode,
        }) {
          final selected = current == mode;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PillButton(
              label: label,
              icon: icon,
              height: 50,
              variant: selected
                  ? PillButtonVariant.primary
                  : PillButtonVariant.secondary,
              onPressed: () => select(mode),
            ),
          );
        }

        return AppSheet(
          color: context.kColors.canvas,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Appearance',
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: context.kColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose how KasyaBa? looks on this device.',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  color: context.kColors.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              option(
                label: 'Dark',
                icon: Icons.dark_mode_rounded,
                mode: ThemeMode.dark,
              ),
              option(
                label: 'Light',
                icon: Icons.light_mode_rounded,
                mode: ThemeMode.light,
              ),
              option(
                label: 'System',
                icon: Icons.brightness_auto_rounded,
                mode: ThemeMode.system,
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final profileAsync = ref.watch(userProfileProvider);
    final themeMode = ref.watch(themeModeProvider);

    final displayName = authState.displayName ?? 'User';
    final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    return Scaffold(
      backgroundColor: context.kColors.canvas,
      body: Container(
        decoration: BoxDecoration(gradient: context.kColors.backgroundGradient),
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              20,
              16,
              20,
              KasyabaTokens.dockClearance,
            ),
            children: [
              FadeSlideEntrance.staggered(
                index: 0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Profile',
                    style: GoogleFonts.bricolageGrotesque(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: context.kColors.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeSlideEntrance.staggered(
                index: 1,
                child: Container(
                  padding: const EdgeInsets.all(19),
                  decoration: BoxDecoration(
                    color: context.kColors.cardHero,
                    borderRadius: BorderRadius.circular(
                      KasyabaTokens.radiusCard,
                    ),
                    border: Border.all(
                      color: context.kColors.cardBorderStrong,
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: context.kColors.primaryButton,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            initial,
                            style: GoogleFonts.bricolageGrotesque(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: context.kColors.onPrimaryButton,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: GoogleFonts.bricolageGrotesque(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: context.kColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              authState.email ?? 'No email set',
                              style: GoogleFonts.dmSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w400,
                                color: context.kColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: 'Edit profile name',
                        child: SpringTouch(
                          onTap: () => _showEditProfileSheet(displayName),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: context.kColors.card,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: context.kColors.cardBorder,
                                width: 1,
                              ),
                            ),
                            child: Center(
                              child: Icon(
                                Icons.edit_outlined,
                                size: 16,
                                color: context.kColors.success,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 2,
                child: profileAsync.when(
                  loading: () => const KasyabaLoadingSkeleton(lines: 3),
                  error: (error, _) => KasyabaErrorCard(
                    message: friendlyErrorMessage(
                      error,
                      fallback: 'Could not load your salary settings.',
                    ),
                    onRetry: () => ref.invalidate(userProfileProvider),
                  ),
                  data: _buildSalaryCard,
                ),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 3,
                child: _sectionHeader('PREFERENCES'),
              ),
              const SizedBox(height: 6),
              FadeSlideEntrance.staggered(
                index: 4,
                child: _settingsCard([
                  _SettingsRow(
                    title: 'Appearance',
                    subtitle: _themeModeLabel(themeMode),
                    onTap: _showAppearanceSheet,
                  ),
                  _divider(),
                  _SettingsRow(
                    title: 'Take the tour',
                    subtitle: 'A one-minute walk through the app',
                    onTap: () =>
                        ref.read(tourStepProvider.notifier).state = 0,
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 3,
                child: _sectionHeader('MONEY'),
              ),
              const SizedBox(height: 6),
              FadeSlideEntrance.staggered(
                index: 4,
                child: _settingsCard([
                  _SettingsRow(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Accounts and wallets',
                    subtitle: _walletSubtitle(),
                    onTap: () => context.push('/accounts'),
                  ),
                  _divider(),
                  _SettingsRow(
                    icon: Icons.receipt_long_outlined,
                    title: 'Categories',
                    subtitle: 'Shared by Activity and Plan',
                    onTap: () =>
                        showCategoryPickerSheet(context, selectedName: null),
                  ),
                  _divider(),
                  _SettingsRow(
                    icon: Icons.notifications_none_rounded,
                    title: 'Notifications',
                    subtitle: 'Choose which alerts you get',
                    onTap: () => context.push('/settings/notifications'),
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 5,
                child: _sectionHeader('SECURITY'),
              ),
              const SizedBox(height: 6),
              FadeSlideEntrance.staggered(
                index: 6,
                child: _settingsCard([
                  _SettingsRow(
                    title: 'Change password',
                    subtitle: 'Update your account login password',
                    onTap: _showChangePasswordSheet,
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              FadeSlideEntrance.staggered(
                index: 7,
                child: _sectionHeader('YOUR DATA'),
              ),
              const SizedBox(height: 6),
              FadeSlideEntrance.staggered(
                index: 8,
                child: _settingsCard([
                  _SettingsRow(
                    title: 'Download data',
                    subtitle: 'Your data, CSV for Excel, and restore',
                    onTap: () => context.push('/settings/backup'),
                  ),
                  _divider(),
                  _SettingsRow(
                    title: 'Privacy policy',
                    subtitle: 'Server-backed, cached on this device',
                    onTap: () => context.push('/settings/privacy'),
                  ),
                  _divider(),
                  _SettingsRow(
                    title: 'About KasyaBa?',
                    subtitle: 'Version $kAppVersionLabel',
                    onTap: () => context.push('/settings/about'),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
              FadeSlideEntrance.staggered(
                index: 7,
                child: PillButton(
                  label: 'Sign out',
                  variant: PillButtonVariant.secondary,
                  onPressed: () async {
                    await ref.read(authProvider.notifier).logout();
                    if (context.mounted) context.go('/login');
                  },
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 8,
                child: Center(
                  child: SpringTouch(
                    onTap: () => context.push('/settings/delete-account'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 16,
                      ),
                      child: Text(
                        'Delete account and data',
                        style: GoogleFonts.dmSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.kColors.danger,
                        ),
                      ),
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

  /// "3 accounts · ₱23,150", once both figures have loaded.
  String _walletSubtitle() {
    final accounts = ref.watch(accountsProvider).valueOrNull;
    final balances = ref.watch(accountBalancesProvider).valueOrNull;
    if (accounts == null || accounts.isEmpty || balances == null) {
      return 'Cash, bank and e-wallets';
    }
    final total = accounts.fold<double>(
      0,
      (sum, account) => sum + (balances[account.id] ?? 0),
    );
    final noun = accounts.length == 1 ? 'account' : 'accounts';
    return '${accounts.length} $noun · ${CurrencyFormatter.format(total)}';
  }

  Widget _buildSalaryCard(UserProfile profile) => MoneySetupCard(
    profile: profile,
    onEdit: () => _showSalarySheet(profile),
  );

  Widget _sectionHeader(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Text(
        label,
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
          color: context.kColors.textSecondary,
        ),
      ),
    );
  }

  Widget _settingsCard(List<Widget> children) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 19, vertical: 3),
      decoration: BoxDecoration(
        color: context.kColors.card,
        borderRadius: BorderRadius.circular(KasyabaTokens.radiusCard),
        border: Border.all(color: context.kColors.cardBorder, width: 1),
      ),
      child: Column(children: children),
    );
  }

  Widget _divider() {
    return Container(height: 1, color: context.kColors.divider);
  }
}

class _SettingsRow extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsRow({
    this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SpringTouch(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Row(
          children: [
            if (icon != null) ...[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: context.kColors.cardBorderStrong),
                ),
                child: Icon(icon, size: 20, color: context.kColors.textPrimary),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.dmSans(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.kColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: context.kColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.kColors.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
