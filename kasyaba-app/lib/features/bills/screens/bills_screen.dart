import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/database/cache_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/offline/offline_capabilities.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../../core/utils/category_icon_helper.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/week_strip.dart';
import '../../transactions/widgets/category_picker_sheet.dart';

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Locally resolved display state for a bill.
///
/// Server-provided `paid` and `cancelled` are authoritative. Every other
/// server status (`upcoming`, `overdue`) is recomputed from the bill's due
/// date so tab membership, calendar dots, list subtitles and the action sheet
/// always agree.
enum BillDisplayStatus { paid, cancelled, overdue, dueToday, upcoming }

BillDisplayStatus resolveBillDisplayStatus(BillItem bill, DateTime today) {
  final status = bill.status.trim().toLowerCase();
  if (status == 'paid') return BillDisplayStatus.paid;
  if (status == 'cancelled') return BillDisplayStatus.cancelled;

  final dueDay = _dateOnly(bill.dueDate);
  final todayDay = _dateOnly(today);
  if (dueDay.isBefore(todayDay)) return BillDisplayStatus.overdue;
  if (dueDay.isAtSameMomentAs(todayDay)) return BillDisplayStatus.dueToday;
  return BillDisplayStatus.upcoming;
}

String billDisplayStatusLabel(BillDisplayStatus status) {
  return switch (status) {
    BillDisplayStatus.paid => 'Paid',
    BillDisplayStatus.cancelled => 'Cancelled',
    BillDisplayStatus.overdue => 'Overdue',
    BillDisplayStatus.dueToday => 'Due today',
    BillDisplayStatus.upcoming => 'Upcoming',
  };
}

String? _billRecurrenceLabel(String? recurrence) {
  switch (recurrence?.toLowerCase()) {
    case 'monthly':
      return 'Monthly';
    case 'weekly':
      return 'Weekly';
    case 'biweekly':
      return 'Every 2 weeks';
    case 'once':
    case 'one-time':
    case 'one_time':
    case 'onetime':
    case 'none':
      return 'One-time';
    default:
      return null;
  }
}

/// ─────────────────────────────────────────────────────────────
///  Bills Screen
///  Figma 1:1 Carbon Copy:
///    - Node 42:6729 (Upcoming Week view)
///    - Node 106:595 (Paid Week view & empty state)
///    - Node 106:723 (Overdue Week view & empty state)
///    - Node 106:937 (Upcoming Month view)
///    - Node 106:1563 (Paid Month view)
///    - Node 106:1740 (Overdue Month view)
/// ─────────────────────────────────────────────────────────────
class BillsScreen extends ConsumerStatefulWidget {
  /// True inside the Plan tab, which supplies the header and background.
  final bool embedded;

  const BillsScreen({super.key, this.embedded = false});

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  DateTime _weekAnchor = _dateOnly(DateTime.now());
  DateTime? _selectedDay;
  String _activeFilter = _filters.first;

  static const List<String> _filters = ['All', 'Upcoming', 'Paid', 'Overdue'];

  /// Pull-to-refresh: bills can change server-side (hourly generation/overdue
  /// rollover), and bills feed safe-spend, planning, alerts and budgets.
  Future<void> _refreshAll() async {
    ref.invalidate(billsProvider);
    ref.invalidate(dashboardProvider);
    ref.invalidate(alertsProvider);
    ref.invalidate(planningProvider);
    ref.invalidate(accountBalancesProvider);
    ref.invalidate(budgetStatusProvider);

    final futures = <Future<Object?>>[
      ref.read(billsProvider.future),
      ref.read(dashboardProvider.future),
      ref.read(alertsProvider.future),
      ref.read(planningProvider.future),
      ref.read(accountBalancesProvider.future),
      ref.read(budgetStatusProvider.future),
    ];
    for (final future in futures) {
      try {
        await future;
      } catch (_) {
        // Each provider surfaces its own error state; let the refresh finish.
      }
    }
  }

  void _showBillActionSheet(BillItem bill) {
    final colors = context.kColors;
    AppHaptics.selectionClick();
    final today = _dateOnly(DateTime.now());
    final displayStatus = resolveBillDisplayStatus(bill, today);
    final isPaid = displayStatus == BillDisplayStatus.paid;
    final isCancelled = displayStatus == BillDisplayStatus.cancelled;
    final accounts = ref.read(accountsProvider).valueOrNull ?? [];
    String? selectedAccount = accounts.isNotEmpty ? accounts.first.id : null;
    var isSubmitting = false;
    final isOnline = ref.read(isOnlineProvider);
    final canMarkPaid =
        isOnline || !OfflineCapabilities.isQueueable(OfflineAction.markBillPaid);
    final canMarkUnpaid =
        isOnline ||
        !OfflineCapabilities.isQueueable(OfflineAction.markBillUnpaid);

    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return AppSheet(
              color: colors.card,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                bill.name,
                                style: GoogleFonts.bricolageGrotesque(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${DateFormat('EEE, MMM d, yyyy').format(bill.dueDate)} · ${billDisplayStatusLabel(displayStatus).toUpperCase()}',
                                style: GoogleFonts.dmSans(
                                  fontSize: 13,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(bill.amount),
                          style: GoogleFonts.dmSans(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: isPaid
                                ? colors.success
                                : (isCancelled
                                      ? colors.textSecondary
                                      : colors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    if (!isOnline && !isCancelled) ...[
                      NeedsInternetNotice(
                        message: isPaid
                            ? 'Marking a bill as unpaid needs an internet connection.'
                            : 'Marking bills as paid needs an internet connection.',
                      ),
                      const SizedBox(height: 16),
                    ],

                    if (isCancelled) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: colors.canvas.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: colors.cardBorder,
                            width: 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'This bill was cancelled and no longer counts toward your safe-to-spend.',
                                style: GoogleFonts.dmSans(
                                  fontSize: 13,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (!isPaid) ...[
                      if (accounts.isNotEmpty) ...[
                        Text(
                          'PAY FROM ACCOUNT',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.0,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.canvas.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: colors.cardBorder,
                              width: 1,
                            ),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: selectedAccount,
                              dropdownColor: colors.card,
                              isExpanded: true,
                              icon: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: colors.textPrimary,
                              ),
                              items: accounts.map((acc) {
                                return DropdownMenuItem(
                                  value: acc.id,
                                  child: Text(
                                    acc.name,
                                    style: GoogleFonts.dmSans(
                                      fontWeight: FontWeight.bold,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) =>
                                  setSheetState(() => selectedAccount = val),
                            ),
                          ),
                        ),
                        if ((ref
                                    .read(accountBalancesProvider)
                                    .valueOrNull?[selectedAccount] ??
                                bill.amount) <
                            bill.amount - 0.005)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'This wallet has less than the bill. Its balance '
                              'will go below zero.',
                              style: GoogleFonts.dmSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colors.danger,
                              ),
                            ),
                          ),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: colors.canvas,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: colors.danger.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 18,
                                color: colors.danger,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Add a wallet first to record bill payments.',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 13,
                                    color: colors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),

                      Opacity(
                        opacity: canMarkPaid ? 1 : 0.5,
                        child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap:
                            !canMarkPaid ||
                                isSubmitting ||
                                selectedAccount == null
                            ? null
                            : () async {
                                setSheetState(() => isSubmitting = true);
                                try {
                                  AppHaptics.mediumImpact();
                                  await ref
                                      .read(transactionMutatorProvider)
                                      .markBillPaid(
                                        billId: bill.id,
                                        accountId: selectedAccount!,
                                      );
                                  if (!mounted) return;
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext).pop();
                                  }
                                  KasyabaToast.showSuccess(
                                    context,
                                    '${bill.name} marked as paid!',
                                    subtitle:
                                        'Deducted ${CurrencyFormatter.format(bill.amount)}',
                                  );
                                } catch (e) {
                                  if (mounted) {
                                    setSheetState(() => isSubmitting = false);
                                    KasyabaToast.showError(
                                      context,
                                      friendlyErrorMessage(
                                        e,
                                        fallback:
                                            'Failed to mark bill as paid.',
                                      ),
                                    );
                                  }
                                }
                              },
                        child: Container(
                          height: 52,
                          decoration: BoxDecoration(
                            color: colors.primaryButton,
                            borderRadius: BorderRadius.circular(26),
                          ),
                          alignment: Alignment.center,
                          child: isSubmitting
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.onPrimaryButton,
                                  ),
                                )
                              : Text(
                                  'Mark as Paid',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: colors.onPrimaryButton,
                                  ),
                                ),
                        ),
                      ),
                      ),
                    ] else ...[
                      Opacity(
                        opacity: canMarkUnpaid ? 1 : 0.5,
                        child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: !canMarkUnpaid || isSubmitting
                            ? null
                            : () async {
                                setSheetState(() => isSubmitting = true);
                                try {
                                  AppHaptics.mediumImpact();
                                  await ref
                                      .read(transactionMutatorProvider)
                                      .markBillUnpaid(bill.id);
                                  if (!mounted) return;
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext).pop();
                                  }
                                  KasyabaToast.showInfo(
                                    context,
                                    '${bill.name} marked as unpaid',
                                  );
                                } catch (e) {
                                  if (mounted) {
                                    setSheetState(() => isSubmitting = false);
                                    KasyabaToast.showError(
                                      context,
                                      friendlyErrorMessage(
                                        e,
                                        fallback: 'Failed to update bill.',
                                      ),
                                    );
                                  }
                                }
                              },
                        child: Container(
                          height: 52,
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: colors.cardBorderStrong,
                              width: 1,
                            ),
                            borderRadius: BorderRadius.circular(26),
                          ),
                          alignment: Alignment.center,
                          child: isSubmitting
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.textPrimary,
                                  ),
                                )
                              : Text(
                                  'Mark as Unpaid',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: colors.textPrimary,
                                  ),
                                ),
                        ),
                       ),
                      ),
                     ],
                    ],
                  ),
                ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final billsAsync = ref.watch(billsProvider);
    final isOnline = ref.watch(isOnlineProvider);
    final allBills = billsAsync.valueOrNull ?? [];
    final today = _dateOnly(DateTime.now());
    // Cancelled instances are inactive and appear nowhere.
    final bills =
        allBills
            .where(
              (b) =>
                  resolveBillDisplayStatus(b, today) !=
                  BillDisplayStatus.cancelled,
            )
            .toList()
          ..sort((a, b) => a.dueDate.compareTo(b.dueDate));

    // Shortcuts disappear once a bill with that name exists.
    final billNames = {for (final b in allBills) b.name.trim().toLowerCase()};
    final setupBills = !billsAsync.hasValue
        ? const <String>[]
        : [
            for (final name
                in ref.watch(onboardingBillsProvider).valueOrNull ??
                    const <String>[])
              if (!billNames.contains(name.toLowerCase())) name,
          ];

    final sections = _sections(bills, today);

    return Scaffold(
      backgroundColor: widget.embedded ? Colors.transparent : colors.canvas,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: widget.embedded
            ? null
            : BoxDecoration(
                color: colors.canvas,
                gradient: colors.backgroundGradient,
              ),
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: colors.textPrimary,
            backgroundColor: colors.card,
            onRefresh: _refreshAll,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                20,
                10,
                20,
                DashboardTokens.dockClearance,
              ),
              children: [
                if (!widget.embedded) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Bills',
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Add a bill',
                        onPressed: () => context.push('/bills/add'),
                        icon: Icon(
                          Icons.add_rounded,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                if (setupBills.isNotEmpty) ...[
                  _sectionLabel('FROM YOUR SETUP: ADD THE AMOUNT AND DATE'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final name in setupBills)
                        ActionChip(
                          avatar: Icon(
                            Icons.add_rounded,
                            size: 18,
                            color: colors.textPrimary,
                          ),
                          label: Text(name),
                          onPressed: () =>
                              context.push('/bills/add', extra: name),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                // Swipe the week to look back or ahead.
                GestureDetector(
                  onHorizontalDragEnd: (details) {
                    final velocity = details.primaryVelocity ?? 0;
                    if (velocity.abs() < 100) return;
                    _shiftWeek(velocity < 0 ? 1 : -1);
                  },
                  child: WeekStrip(
                    anchor: _weekAnchor,
                    highlighted: _selectedDay ?? today,
                    marked: {
                      for (final b in bills)
                        if (resolveBillDisplayStatus(b, today) !=
                            BillDisplayStatus.paid)
                          _dateOnly(b.dueDate),
                    },
                    // Tapping the chosen day again shows every day.
                    onSelected: (day) => setState(
                      () => _selectedDay = DateUtils.isSameDay(day, _selectedDay)
                          ? null
                          : day,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final filter in _filters)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: CategoryChoicePill(
                            label: filter,
                            isSelected: _activeFilter == filter,
                            onTap: () {
                              AppHaptics.selectionClick();
                              setState(() => _activeFilter = filter);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (!isOnline) ...[
                  const OfflineStatusBadge(
                    snapshotKey: CacheService.snapshotKeyBills,
                  ),
                  const SizedBox(height: 10),
                ],
                if (billsAsync.hasError && allBills.isEmpty && !isOnline)
                  const NeedsInternetNotice(
                    message:
                        "Bills aren't saved on this device — reconnect to load them.",
                  )
                else if (billsAsync.hasError && allBills.isEmpty)
                  KasyabaErrorCard(
                    message: friendlyErrorMessage(
                      billsAsync.error,
                      fallback: 'Could not load your bills.',
                    ),
                    onRetry: () => ref.invalidate(billsProvider),
                  )
                else if (billsAsync.isLoading && allBills.isEmpty)
                  const KasyabaLoadingSkeleton(lines: 4)
                else if (sections.isEmpty)
                  KasyabaEmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: _selectedDay != null
                        ? 'Nothing due on ${DateFormat('MMM d').format(_selectedDay!)}'
                        : _activeFilter == 'All'
                        ? 'No bills yet'
                        : 'No ${_activeFilter.toLowerCase()} bills',
                    message:
                        "Add your bills and due dates. Keep track of what's coming up.",
                  )
                else
                  for (final (title, items) in sections) ...[
                    _sectionLabel(title),
                    for (final bill in items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildBillCard(bill, today),
                      ),
                    const SizedBox(height: 6),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _shiftWeek(int weeks) {
    setState(() {
      _weekAnchor = DateTime(
        _weekAnchor.year,
        _weekAnchor.month,
        _weekAnchor.day + 7 * weeks,
      );
      _selectedDay = null;
    });
  }

  /// Titled groups for the current filter and selected day.
  List<(String, List<BillItem>)> _sections(
    List<BillItem> bills,
    DateTime today,
  ) {
    BillDisplayStatus statusOf(BillItem b) =>
        resolveBillDisplayStatus(b, today);
    bool isOpen(BillItem b) =>
        statusOf(b) == BillDisplayStatus.upcoming ||
        statusOf(b) == BillDisplayStatus.dueToday;
    bool matches(BillItem b) => switch (_activeFilter) {
      'Upcoming' => isOpen(b),
      'Paid' => statusOf(b) == BillDisplayStatus.paid,
      'Overdue' => statusOf(b) == BillDisplayStatus.overdue,
      _ => true,
    };

    final selected = _selectedDay;
    if (selected != null) {
      final due = bills
          .where((b) => DateUtils.isSameDay(b.dueDate, selected) && matches(b))
          .toList();
      return [
        if (due.isNotEmpty)
          ('DUE ${DateFormat('MMM d').format(selected).toUpperCase()}', due),
      ];
    }

    final weekEnd = DateTime(today.year, today.month, today.day + 6);
    final shown = bills.where(matches);
    List<BillItem> pick(bool Function(BillItem) test) =>
        shown.where(test).toList();

    return [
      // Unpaid bills stay visible however old they are.
      ('OVERDUE', pick((b) => statusOf(b) == BillDisplayStatus.overdue)),
      (
        'DUE THIS WEEK',
        pick((b) => isOpen(b) && !_dateOnly(b.dueDate).isAfter(weekEnd)),
      ),
      (
        'LATER THIS MONTH',
        pick(
          (b) =>
              isOpen(b) &&
              _dateOnly(b.dueDate).isAfter(weekEnd) &&
              DateUtils.isSameMonth(b.dueDate, today),
        ),
      ),
      (
        'COMING UP',
        pick(
          (b) =>
              isOpen(b) &&
              _dateOnly(b.dueDate).isAfter(weekEnd) &&
              !DateUtils.isSameMonth(b.dueDate, today),
        ),
      ),
      (
        'PAID',
        pick(
          (b) =>
              statusOf(b) == BillDisplayStatus.paid &&
              DateUtils.isSameMonth(b.dueDate, today),
        ),
      ),
    ].where((section) => section.$2.isNotEmpty).toList();
  }

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(
      text,
      style: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.8,
        color: context.kColors.textSecondary,
      ),
    ),
  );

  Widget _buildBillCard(BillItem bill, DateTime today) {
    final colors = context.kColors;
    final status = resolveBillDisplayStatus(bill, today);
    final days = _dateOnly(bill.dueDate).difference(today).inDays;
    final repeats = _billRecurrenceLabel(bill.recurrence);
    final due = 'Due ${DateFormat('MMM d').format(bill.dueDate)}';
    final subtitle = repeats == null || repeats == 'One-time'
        ? due
        : '$due · repeats ${repeats.toLowerCase()}';
    final (pill, pillColor) = switch (status) {
      BillDisplayStatus.paid => ('Paid', colors.success),
      BillDisplayStatus.overdue => (
        days == -1 ? '1 day late' : '${-days} days late',
        colors.danger,
      ),
      BillDisplayStatus.dueToday => ('Due today', colors.warning),
      _ => (days == 1 ? 'Tomorrow' : 'In $days days', colors.textPrimary),
    };

    return SpringTouch(
      scaleDown: 0.98,
      onTap: () => _showBillActionSheet(bill),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colors.cardBorderStrong),
              ),
              child: Icon(
                CategoryIconHelper.getIcon(bill.name),
                size: 21,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bill.name,
                    style: GoogleFonts.dmSans(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  CurrencyFormatter.format(bill.amount),
                  style: GoogleFonts.dmSans(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: pillColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    pill,
                    style: GoogleFonts.dmSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: pillColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
