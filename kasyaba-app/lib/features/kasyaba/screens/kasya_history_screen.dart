import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/providers/kasya_history_provider.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/kasya_verdict.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../data/purchase_presets.dart';
import 'kasya_check_screen.dart';

const String kasyaHistoryRoute = '/planning/history';

/// Checks shown on one page.
const int kHistoryPageSize = 10;

/// The first day of each month that has checks, newest first.
List<DateTime> historyMonths(List<KasyaHistoryEntry> entries) {
  final months = <DateTime>{
    for (final e in entries) DateTime(e.checkedAt.year, e.checkedAt.month),
  }.toList()..sort((a, b) => b.compareTo(a));
  return months;
}

/// The checks made in [month], newest first.
List<KasyaHistoryEntry> historyIn(
  List<KasyaHistoryEntry> entries,
  DateTime month,
) => [
  for (final e in entries)
    if (e.checkedAt.year == month.year && e.checkedAt.month == month.month) e,
]..sort((a, b) => b.checkedAt.compareTo(a.checkedAt));

/// How many pages [count] checks take.
int historyPages(int count) =>
    count == 0 ? 1 : (count + kHistoryPageSize - 1) ~/ kHistoryPageSize;

/// An icon for what was bought, from the quick-pick lists and a few words.
IconData purchaseIcon(String item) {
  final name = item.toLowerCase();
  for (final category in kPurchasePresets) {
    if (category.items.any((p) => p.name.toLowerCase() == name)) {
      return category.icon;
    }
  }
  bool has(List<String> words) => words.any(name.contains);
  if (has(['phone', 'iphone', 'android'])) return Icons.smartphone_rounded;
  if (has(['laptop', 'computer', 'tablet', 'pc'])) {
    return Icons.laptop_mac_rounded;
  }
  if (has([
    'cooker',
    'fridge',
    'refrigerator',
    'washing',
    'aircon',
    'tv',
    'fan',
  ])) {
    return Icons.kitchen_rounded;
  }
  if (has(['motor', 'bike', 'bicycle', 'car'])) {
    return Icons.two_wheeler_rounded;
  }
  return Icons.shopping_bag_outlined;
}

Color verdictColorOf(BuildContext context, KasyaVerdict verdict) =>
    switch (verdict) {
      KasyaVerdict.kasya => context.kColors.success,
      KasyaVerdict.medyoKasya => context.kColors.warning,
      KasyaVerdict.hindiKasya => context.kColors.danger,
    };

String verdictLabelOf(KasyaVerdict verdict) => switch (verdict) {
  KasyaVerdict.kasya => 'Kasya',
  KasyaVerdict.medyoKasya => 'Medyo kasya',
  KasyaVerdict.hindiKasya => 'Hindi kasya',
};

/// The line under a check: when it is planned for, or when to look again.
String historyNote(KasyaHistoryEntry entry, DateTime today) {
  final day = DateTime(entry.date.year, entry.date.month, entry.date.day);
  final isToday = !day.isAfter(DateTime(today.year, today.month, today.day));
  final date = DateFormat('MMM d').format(day);
  if (entry.verdict == KasyaVerdict.kasya) {
    return isToday ? 'You can buy it today' : 'You plan to buy it on $date';
  }
  return isToday ? 'Check again before you buy' : 'Check again on $date';
}

/// "History": every purchase checked with KasyaBa?, a month at a time.
class KasyaHistoryScreen extends ConsumerStatefulWidget {
  const KasyaHistoryScreen({super.key});

  @override
  ConsumerState<KasyaHistoryScreen> createState() => _KasyaHistoryScreenState();
}

class _KasyaHistoryScreenState extends ConsumerState<KasyaHistoryScreen> {
  int _monthIndex = 0;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final all = ref.watch(kasyaHistoryProvider);
    final months = historyMonths(all);
    final monthIndex = _monthIndex.clamp(
      0,
      months.isEmpty ? 0 : months.length - 1,
    );
    final month = months.isEmpty ? DateTime.now() : months[monthIndex];
    final entries = months.isEmpty
        ? const <KasyaHistoryEntry>[]
        : historyIn(all, month);
    final pages = historyPages(entries.length);
    final page = _page.clamp(0, pages - 1);
    final shown = entries
        .skip(page * kHistoryPageSize)
        .take(kHistoryPageSize)
        .toList();
    int count(KasyaVerdict v) => entries.where((e) => e.verdict == v).length;

    TextStyle label() => GoogleFonts.dmSans(
      fontSize: 12,
      fontWeight: FontWeight.bold,
      letterSpacing: 1.0,
      color: colors.textSecondary,
    );

    return Scaffold(
      backgroundColor: colors.canvas,
      body: KasyabaBackground(
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              20,
              16,
              20,
              DashboardTokens.dockClearance,
            ),
            children: [
              Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'Back',
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/planning'),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'History',
                          style: GoogleFonts.bricolageGrotesque(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          'Tap one to check it again.',
                          style: GoogleFonts.dmSans(
                            fontSize: 13,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              if (all.isEmpty)
                Container(
                  key: const ValueKey('history-empty'),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: colors.cardBorder),
                  ),
                  child: Text(
                    'Nothing here yet. Check a purchase and it shows up here.',
                    style: GoogleFonts.dmSans(
                      fontSize: 14,
                      height: 1.4,
                      color: colors.textSecondary,
                    ),
                  ),
                )
              else ...[
                Row(
                  children: [
                    if (months.length > 1)
                      _MonthArrow(
                        icon: Icons.chevron_left_rounded,
                        label: 'Older month',
                        onTap: monthIndex < months.length - 1
                            ? () => setState(() {
                                _monthIndex = monthIndex + 1;
                                _page = 0;
                              })
                            : null,
                      ),
                    Expanded(
                      child: Text(
                        DateFormat('MMMM yyyy').format(month).toUpperCase(),
                        key: const ValueKey('history-month'),
                        style: label(),
                      ),
                    ),
                    Text(
                      '${entries.length} ${entries.length == 1 ? 'check' : 'checks'}',
                      key: const ValueKey('history-count'),
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                    if (months.length > 1)
                      _MonthArrow(
                        icon: Icons.chevron_right_rounded,
                        label: 'Newer month',
                        onTap: monthIndex > 0
                            ? () => setState(() {
                                _monthIndex = monthIndex - 1;
                                _page = 0;
                              })
                            : null,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final (i, v) in KasyaVerdict.values.indexed) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(
                        child: _Counter(
                          count: count(v),
                          label: verdictLabelOf(v),
                          color: verdictColorOf(context, v),
                          keyName: 'history-count-${v.name}',
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: colors.cardBorder),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      children: [
                        for (final (i, entry) in shown.indexed) ...[
                          if (i > 0)
                            Container(height: 1, color: colors.divider),
                          _HistoryRow(entry: entry),
                        ],
                      ],
                    ),
                  ),
                ),
                if (pages > 1) ...[
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.outlined(
                        key: const ValueKey('history-prev'),
                        tooltip: 'Previous page',
                        onPressed: page > 0
                            ? () => setState(() => _page = page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'Page ${page + 1} of $pages',
                          key: const ValueKey('history-page'),
                          style: GoogleFonts.dmSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      IconButton.outlined(
                        key: const ValueKey('history-next'),
                        tooltip: 'Next page',
                        onPressed: page < pages - 1
                            ? () => setState(() => _page = page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthArrow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _MonthArrow({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    visualDensity: VisualDensity.compact,
    onPressed: onTap,
    icon: Icon(icon),
  );
}

class _Counter extends StatelessWidget {
  final int count;
  final String label;
  final Color color;
  final String keyName;

  const _Counter({
    required this.count,
    required this.label,
    required this.color,
    required this.keyName,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            key: ValueKey(keyName),
            style: GoogleFonts.bricolageGrotesque(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final KasyaHistoryEntry entry;

  const _HistoryRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final color = verdictColorOf(context, entry.verdict);
    // Tapping a check opens it in KasyaBa? again, ready to be re-run.
    return InkWell(
      key: ValueKey('history-entry-${entry.id}'),
      onTap: () => context.pushReplacement(kasyaCheckRoute, extra: entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.canvas.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(
                purchaseIcon(entry.item),
                size: 20,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${entry.item} · ${CurrencyFormatter.format(entry.amount)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    historyNote(entry, DateTime.now()),
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: color),
              ),
              child: Text(
                verdictLabelOf(entry.verdict),
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
