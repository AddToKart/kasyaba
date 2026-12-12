import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/week_strip.dart';
import '../../bills/screens/bills_screen.dart';
import '../../savings/screens/goals_screen.dart';

enum PlanTab {
  goals('Goals', '/goals'),
  bills('Bills', '/bills');

  const PlanTab(this.label, this.path);

  final String label;
  final String path;
}

/// Plan tab: one header and segmented control over Goals and Bills.
class PlanScreen extends ConsumerWidget {
  final PlanTab tab;

  const PlanScreen({super.key, required this.tab});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: KasyabaBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Plan',
                            style: GoogleFonts.bricolageGrotesque(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            DateFormat('MMMM yyyy').format(DateTime.now()),
                            style: GoogleFonts.dmSans(
                              fontSize: 14,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // One calendar for the whole tab. It filters only Bills; goals have
              // their own dates.
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: tab == PlanTab.bills
                    ? const BillsWeekStrip()
                    : WeekStrip(
                        anchor: DateTime.now(),
                        highlighted: DateTime.now(),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: _PlanSegments(selected: tab),
              ),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: KeyedSubtree(
                    key: ValueKey(tab),
                    child: switch (tab) {
                      PlanTab.goals => const GoalsScreen(embedded: true),
                      PlanTab.bills => const BillsScreen(embedded: true),
                    },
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

class _PlanSegments extends StatelessWidget {
  final PlanTab selected;

  const _PlanSegments({required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Row(
        children: [
          for (final item in PlanTab.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: item == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (item == selected) return;
                    AppHaptics.selectionClick();
                    context.go(item.path);
                  },
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: item == selected
                          ? colors.primaryButton
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Text(
                      item.label,
                      style: GoogleFonts.dmSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: item == selected
                            ? colors.onPrimaryButton
                            : colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
