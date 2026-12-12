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
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/deterministic_math.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/part_note.dart';
import '../../../shared/widgets/pill_button.dart';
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
/// A titled group of bills. [brief] rows show only name and amount; [heading]
/// sits above the first group of a run, such as "PAID" above its months.
typedef _BillSection = ({
  String title,
  List<BillItem> bills,
  bool brief,
  String? heading,
});

/// The week shown in the bills calendar, and the day picked in it, if any.
typedef BillsCalendar = ({DateTime anchor, DateTime? selected});

final billsCalendarProvider = StateProvider.autoDispose<BillsCalendar>(
  (ref) => (anchor: _dateOnly(DateTime.now()), selected: null),
);

/// The bills calendar, shown above the Plan tabs while Bills is open. Swipe to
/// change week, or tap a day to see only what is due then. Dots mark the due
/// dates of unpaid bills.
class BillsWeekStrip extends ConsumerWidget {
  const BillsWeekStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calendar = ref.watch(billsCalendarProvider);
    final bills = ref.watch(billsProvider).valueOrNull ?? const <BillItem>[];
    final today = _dateOnly(DateTime.now());
    final notifier = ref.read(billsCalendarProvider.notifier);

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity.abs() < 100) return;
        final anchor = calendar.anchor;
        notifier.state = (
          anchor: DateTime(
            anchor.year,
            anchor.month,
            anchor.day + (velocity < 0 ? 7 : -7),
          ),
          selected: null,
        );
      },
      child: WeekStrip(
        anchor: calendar.anchor,
        highlighted: calendar.selected ?? today,
        marked: {
          for (final bill in bills)
            if (resolveBillDisplayStatus(bill, today) !=
                    BillDisplayStatus.paid &&
                resolveBillDisplayStatus(bill, today) !=
                    BillDisplayStatus.cancelled)
              _dateOnly(bill.dueDate),
        },
        // Tapping the chosen day again shows every day.
        onSelected: (day) => notifier.state = (
          anchor: calendar.anchor,
          selected: DateUtils.isSameDay(day, calendar.selected) ? null : day,
        ),
      ),
    );
  }
}

class BillsScreen extends ConsumerStatefulWidget {
  /// True inside the Plan tab, which supplies the header and background.
  final bool embedded;

  const BillsScreen({super.key, this.embedded = false});

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  /// The day picked in the calendar. Read only while building.
  DateTime? get _selectedDay => ref.watch(billsCalendarProvider).selected;

  String _activeFilter = _filters.first;

  static const List<String> _filters = ['All', 'Upcoming', 'Paid', 'Overdue'];

  /// Pull-to-refresh: bills can change server-side (hourly generation/overdue
  /// rollover), and bills feed safe-spend, planning, alerts and budgets.
  Future<void> _refreshAll() async {
    ref.invalidate(billsProvider);
    ref.invalidate(dashboardProvider);
    ref.invalidate(alertsProvider);
    ref.invalidate(planningProvider);
    ref.invalidate(allocationProvider);
    ref.invalidate(budgetStatusProvider);

    final futures = <Future<Object?>>[
      ref.read(billsProvider.future),
      ref.read(alertsProvider.future),
      ref.read(allocationProvider.future),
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
    var isSubmitting = false;
    final isOnline = ref.read(isOnlineProvider);
    final canMarkPaid =
        isOnline ||
        !OfflineCapabilities.isQueueable(OfflineAction.markBillPaid);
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
                                'This bill was cancelled and no longer counts toward your money after bills.',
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
                      Text(
                        'This comes out of the money already set aside for '
                        'your bills.',
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),

                      Opacity(
                        opacity: canMarkPaid ? 1 : 0.5,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: !canMarkPaid || isSubmitting
                              ? null
                              : () async {
                                  setSheetState(() => isSubmitting = true);
                                  try {
                                    AppHaptics.mediumImpact();
                                    await ref
                                        .read(transactionMutatorProvider)
                                        .markBillPaid(billId: bill.id);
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
                // Inside Plan the calendar sits above the tabs instead, and
                // there is no + above, so adding lives here.
                if (widget.embedded) ...[
                  PillButton(
                    key: const ValueKey('add-bill'),
                    label: 'Add a bill',
                    icon: Icons.add_rounded,
                    variant: PillButtonVariant.secondary,
                    // Bills are set in My setup, which also reworks the split.
                    onPressed: () {
                      AppHaptics.lightImpact();
                      context.push('/settings/setup/edit?step=bills');
                    },
                  ),
                  const SizedBox(height: 2),
                ],
                if (!widget.embedded) const BillsWeekStrip(),
                const SizedBox(height: 12),
                // All four stay in view: the row shrinks on narrow phones.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final filter in _filters) ...[
                        if (filter != _filters.first) const SizedBox(width: 8),
                        CategoryChoicePill(
                          label: filter,
                          isSelected: _activeFilter == filter,
                          onTap: () {
                            AppHaptics.selectionClick();
                            setState(() => _activeFilter = filter);
                          },
                        ),
                      ],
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
                const PartNote.bills(),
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
                  for (final section in sections) ...[
                    if (section.heading case final heading?)
                      _sectionLabel(heading),
                    _sectionLabel(section.title),
                    for (final bill in section.bills)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildBillCard(
                          bill,
                          today,
                          brief: section.brief,
                        ),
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

  /// Titled groups for the current filter and selected day. Next month's bills
  /// and paid ones are listed by month, and show only name and amount.
  List<_BillSection> _sections(List<BillItem> bills, DateTime today) {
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
    _BillSection section(
      String title,
      List<BillItem> bills, {
      bool brief = false,
      String? heading,
    }) => (title: title, bills: bills, brief: brief, heading: heading);
    String month(DateTime date) => DateFormat(
      date.year == today.year ? 'MMMM' : 'MMMM yyyy',
    ).format(date).toUpperCase();

    final selected = _selectedDay;
    if (selected != null) {
      final due = bills
          .where((b) => DateUtils.isSameDay(b.dueDate, selected) && matches(b))
          .toList();
      return [
        if (due.isNotEmpty)
          section(
            'DUE ${DateFormat('MMM d').format(selected).toUpperCase()}',
            due,
          ),
      ];
    }

    final weekEnd = DateTime(today.year, today.month, today.day + 6);
    // Only one month ahead is listed.
    final nextMonth = DateTime(today.year, today.month + 1);
    final shown = bills.where(matches);
    List<BillItem> pick(bool Function(BillItem) test) =>
        shown.where(test).toList();

    // Paid bills a month at a time, the latest month first.
    final paid = pick((b) => statusOf(b) == BillDisplayStatus.paid);
    final paidMonths = {
      for (final b in paid) DateTime(b.dueDate.year, b.dueDate.month),
    }.toList()..sort((a, b) => b.compareTo(a));

    return [
      // Unpaid bills stay visible however old they are.
      section('OVERDUE', pick((b) => statusOf(b) == BillDisplayStatus.overdue)),
      section(
        'DUE THIS WEEK',
        pick((b) => isOpen(b) && !_dateOnly(b.dueDate).isAfter(weekEnd)),
      ),
      section(
        'LATER THIS MONTH',
        pick(
          (b) =>
              isOpen(b) &&
              _dateOnly(b.dueDate).isAfter(weekEnd) &&
              DateUtils.isSameMonth(b.dueDate, today),
        ),
      ),
      section(
        // Next month is only its name, even across the new year.
        DateFormat('MMMM').format(nextMonth).toUpperCase(),
        pick(
          (b) =>
              isOpen(b) &&
              _dateOnly(b.dueDate).isAfter(weekEnd) &&
              DateUtils.isSameMonth(b.dueDate, nextMonth),
        ),
        brief: true,
      ),
      for (final (i, m) in paidMonths.indexed)
        section(
          month(m),
          [
            for (final b in paid)
              if (DateUtils.isSameMonth(b.dueDate, m)) b,
          ],
          brief: true,
          // The Paid tab needs only the months. Under "All" the word keeps
          // paid bills apart from the ones still to pay.
          heading: i == 0 && _activeFilter != 'Paid' ? 'PAID' : null,
        ),
    ].where((s) => s.bills.isNotEmpty).toList();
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

  Widget _buildBillCard(BillItem bill, DateTime today, {bool brief = false}) {
    final colors = context.kColors;
    final status = resolveBillDisplayStatus(bill, today);
    final days = daysBetween(today, bill.dueDate);
    final repeats = _billRecurrenceLabel(bill.recurrence);
    final due = 'Due ${DateFormat('MMM d').format(bill.dueDate)}';
    final repeating = repeats == null || repeats == 'One-time'
        ? due
        : '$due · repeats ${repeats.toLowerCase()}';
    // Loans and installments say when they finish.
    final subtitle = bill.endsOn == null || repeats == 'One-time'
        ? repeating
        : '$repeating · last payment ${DateFormat('MMM yyyy').format(bill.endsOn!)}';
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
                  if (!brief) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.dmSans(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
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
                if (!brief) ...[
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
              ],
            ),
          ],
        ),
      ),
    );
  }
}
