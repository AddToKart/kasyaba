import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/onboarding_answers.dart';
import '../../../core/utils/split_math.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/pill_button.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../widgets/setup_widgets.dart';

/// What was entered in quick setup, in one place.
class MySetupScreen extends ConsumerWidget {
  const MySetupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.kColors;
    final split = ref.watch(allocationProvider);
    final bills = ref.watch(billsProvider).valueOrNull ?? const <BillItem>[];

    // One line per bill: the next time each is due.
    final upcoming = <String, BillItem>{};
    for (final bill in [
      ...bills,
    ]..sort((a, b) => a.dueDate.compareTo(b.dueDate))) {
      if (bill.status != 'paid' &&
          bill.status != 'cancelled' &&
          bill.bucketKey == null) {
        upcoming.putIfAbsent(bill.name, () => bill);
      }
    }

    return Scaffold(
      backgroundColor: colors.canvas,
      body: KasyabaBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            children: [
              Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'Back',
                    onPressed: () => context.pop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text('My setup', style: setupDisplay(context, 26)),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'This is what you entered in quick setup. Your Home and '
                'KasyaBa? use these numbers.',
                style: setupMuted(context, 14),
              ),
              const SizedBox(height: 16),
              ...split.when(
                skipLoadingOnReload: true,
                loading: () => const [
                  Center(child: CircularProgressIndicator()),
                ],
                error: (e, _) => [
                  KasyabaErrorCard(
                    message: friendlyErrorMessage(e),
                    onRetry: () => ref.invalidate(allocationProvider),
                  ),
                ],
                data: (summary) => !summary.isConfigured
                    ? [
                        PillButton(
                          label: 'Set up my split',
                          onPressed: () => context.push('/setup'),
                        ),
                      ]
                    : _setup(
                        context,
                        summary,
                        upcoming.values.toList(),
                        ref.watch(categoriesProvider).valueOrNull ?? const [],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _setup(
    BuildContext context,
    SplitSummary summary,
    List<BillItem> bills,
    List<Category> categories,
  ) {
    final colors = context.kColors;
    // A change waiting for the next payday shows as typed, not the old one.
    final plan = summary.pending ?? summary.plan!;
    String money(double v) => CurrencyFormatter.format(v);

    return [
      SetupCard(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Monthly pay', style: setupMuted(context, 13)),
            Text(
              money(plan.monthlyIncome),
              key: const ValueKey('my-setup-pay'),
              style: setupDisplay(context, 28),
            ),
            Text(
              'Paid every ${ordinalDay(plan.payday)}',
              style: setupMuted(context, 13),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('YOUR SPLIT', style: setupStrong(context, 12)),
                FormulaExamples.splitShare(plan.monthlyIncome, [
                  for (final part in plan.parts)
                    (
                      name: part.name,
                      percent: part.percent,
                      amount: part.amount,
                    ),
                ]),
              ],
            ),
            const SizedBox(height: 8),
            SplitBar(
              shares: [
                for (var i = 0; i < plan.parts.length; i++)
                  (
                    partColor(context, plan.parts[i].kind, i),
                    plan.parts[i].percent,
                  ),
              ],
            ),
            for (final part in plan.parts)
              _line(
                context,
                part.name,
                _inside(plan, part, categories),
                '${percentShown(part.percent)}%',
                money(part.amount),
              ),
            Divider(color: colors.divider, height: 24),
            _line(context, 'Total', null, '✓ 100%', money(plan.monthlyIncome)),
            if (summary.pending != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'A new split starts on your next payday.',
                  style: setupMuted(context, 12),
                ),
              ),
            const SizedBox(height: 18),
            Text(
              'YOUR BILLS · ${bills.length}',
              style: setupStrong(context, 12),
            ),
            if (bills.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('No bills yet.', style: setupMuted(context, 14)),
              ),
            for (final bill in bills)
              _line(
                context,
                bill.name,
                bill.recurrence == 'monthly'
                    ? 'Every ${ordinalDay(bill.dueDate.day)}'
                    : null,
                null,
                money(bill.amount),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      PillButton(
        label: 'Edit my setup',
        onPressed: () => context.push('/settings/setup/edit'),
      ),
      const SizedBox(height: 8),
      Text(
        'Editing goes step by step, so it always adds up to 100%.',
        textAlign: TextAlign.center,
        style: setupMuted(context, 12),
      ),
    ];
  }

  /// The categories spent from a part, and where savings are kept.
  String _inside(SplitPlan plan, SplitPart part, List<Category> categories) {
    final names = [
      for (final c in categories)
        if (partForCategory(
              tags: {for (final p in plan.parts) p.key: p.categoryIds},
              kinds: {for (final p in plan.parts) p.key: p.kind},
              categoryId: c.id,
              categoryName: c.name,
            ) ==
            part.key)
          c.name,
    ];
    final what = names.isEmpty ? partPurpose(part.kind) : names.join(' · ');
    return part.note.isEmpty ? what : '$what · Kept in: ${part.note}';
  }

  Widget _line(
    BuildContext context,
    String title,
    String? subtitle,
    String? percent,
    String amount,
  ) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: setupStrong(context, 14)),
              if (subtitle != null)
                Text(subtitle, style: setupMuted(context, 12)),
            ],
          ),
        ),
        if (percent != null) ...[
          Text(percent, style: setupMuted(context, 13)),
          const SizedBox(width: 12),
        ],
        Text(amount, style: setupStrong(context, 14)),
      ],
    ),
  );
}
