import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/week_strip.dart';
import '../../bills/screens/bills_screen.dart';
import '../../budgets/screens/budgets_screen.dart';
import '../../savings/screens/goals_screen.dart';

enum PlanTab {
  budgets('Budgets', '/budgets'),
  goals('Goals', '/goals'),
  bills('Bills', '/bills');

  const PlanTab(this.label, this.path);

  final String label;
  final String path;
}

/// Plan tab: one header and segmented control over Budgets, Goals and Bills.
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
                    Semantics(
                      button: true,
                      label: 'Add to plan',
                      child: SpringTouch(
                        scaleDown: 0.88,
                        onTap: () {
                          AppHaptics.lightImpact();
                          _showAddPicker(context, ref);
                        },
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: colors.primaryButton,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.add_rounded,
                            color: colors.onPrimaryButton,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // One calendar for the whole tab. It filters only Bills; budgets
              // are monthly and goals have their own dates.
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
                      PlanTab.budgets => const BudgetsScreen(embedded: true),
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

  void _showAddPicker(BuildContext context, WidgetRef ref) {
    final isOnline = ref.read(isOnlineProvider);

    showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = sheetContext.kColors;

        void choose(VoidCallback action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        return AppSheet(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'What do you want to add?',
                      style: GoogleFonts.dmSans(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    icon: Icon(Icons.close_rounded, color: colors.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _AddOption(
                icon: Icons.shopping_bag_outlined,
                title: 'Budget',
                subtitle: isOnline
                    ? 'Limit what you spend on a category each month'
                    : 'Needs an internet connection',
                onTap: isOnline
                    ? () => choose(() => showCreateBudgetSheet(context))
                    : null,
              ),
              const SizedBox(height: 14),
              _AddOption(
                icon: Icons.track_changes_rounded,
                title: 'Savings goal',
                subtitle: isOnline
                    ? 'Save toward a target and a date'
                    : 'Needs an internet connection',
                onTap: isOnline
                    ? () => choose(() => context.push('/goals/new'))
                    : null,
              ),
              const SizedBox(height: 14),
              _AddOption(
                icon: Icons.receipt_long_outlined,
                title: 'Bill',
                subtitle: 'A payment that is due on a date or repeats',
                onTap: () => choose(() => context.push('/bills/add')),
              ),
            ],
          ),
        );
      },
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
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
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

class _AddOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _AddOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: SpringTouch(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.canvas,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.cardBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.cardBorderStrong),
                ),
                child: Icon(icon, color: colors.textPrimary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
