import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/providers/preference_providers.dart';
import '../../../core/providers/projection_provider.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../widgets/forecast_blocks.dart';
import '../widgets/outlook_sections.dart';

const String outlookRoute = '/planning/outlook';

/// "Your outlook" (Figma node 4:1953): where this month ends and why, what is
/// left after expenses and obligations, where the spending went, and the next
/// 12 months.
class OutlookScreen extends ConsumerStatefulWidget {
  const OutlookScreen({super.key});

  @override
  ConsumerState<OutlookScreen> createState() => _OutlookScreenState();
}

class _OutlookScreenState extends ConsumerState<OutlookScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final isOnline = ref.watch(isOnlineProvider);
    final query = projectionQuery(
      excludedAccountIds: ref.watch(excludedAccountsProvider),
    );
    final projection = isOnline ? ref.watch(projectionProvider(query)) : null;
    final categories = ref.watch(dashboardProvider).valueOrNull;
    final topPadding = math.max(56.0, MediaQuery.paddingOf(context).top + 16.0);

    final outlook =
        projection?.when(
          loading: () => const KasyabaLoadingSkeleton(lines: 6),
          error: (error, _) => error is ProjectionUnavailable
              ? const ForecastCard(
                  children: [Text('Your outlook is not available yet.')],
                )
              : KasyabaErrorCard(
                  message: friendlyErrorMessage(
                    error,
                    fallback: 'Could not load your outlook.',
                  ),
                  onRetry: () => ref.invalidate(projectionProvider(query)),
                ),
          data: (data) => _tab == 0
              ? ThisMonthOutlook(projection: data)
              : YearOutlook(projection: data),
        ) ??
        const NeedsInternetNotice(message: 'Your outlook needs a connection.');

    return Scaffold(
      backgroundColor: colors.canvas,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          color: colors.canvas,
          gradient: colors.backgroundGradient,
        ),
        child: RefreshIndicator(
          color: colors.textPrimary,
          backgroundColor: colors.card,
          onRefresh: () async {
            ref.invalidate(projectionProvider);
            ref.invalidate(dashboardProvider);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              topPadding,
              20,
              DashboardTokens.dockClearance,
            ),
            children: [
              const _OutlookHeader(),
              const SizedBox(height: 16),
              SlidingSegmentedPill(
                items: const ['This month', 'Next 12 months'],
                selectedIndex: _tab,
                onChanged: (index) => setState(() => _tab = index),
                height: 50,
                borderRadius: 25,
                pillRadius: 21,
                fontSize: 14,
              ),
              const SizedBox(height: 16),
              outlook,
              // The breakdown is of this month, and comes from saved figures,
              // so it also shows offline.
              if (_tab == 0 && categories != null) ...[
                const SizedBox(height: 14),
                SpendingBreakdownCard(categories: categories.categoryExpenses),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OutlookHeader extends StatelessWidget {
  const _OutlookHeader();

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Row(
      children: [
        Tooltip(
          message: 'Back',
          child: Material(
            color: colors.card,
            shape: CircleBorder(side: BorderSide(color: colors.cardBorder)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () =>
                  context.canPop() ? context.pop() : context.go('/planning'),
              child: SizedBox(
                width: 50,
                height: 50,
                child: Center(
                  child: SvgPicture.asset(
                    'assets/images/outlook_back.svg',
                    width: 20,
                    height: 20,
                    colorFilter: ColorFilter.mode(
                      colors.textPrimary,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text(
              'Your outlook',
              style: GoogleFonts.bricolageGrotesque(
                color: colors.textPrimary,
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
