import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/providers/api_providers.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import 'forecast_blocks.dart';
import 'projection_widgets.dart';
import 'step_carousel.dart';

/// "Tip for you": what Kasyaba's own rules noticed in the user's records, one
/// at a time.
class TipsSection extends ConsumerWidget {
  const TipsSection({super.key});

  static const String _label = 'Tip for you';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Offline, the page already says that forecasts need a connection.
    if (!ref.watch(isOnlineProvider)) return const SizedBox.shrink();

    Widget note(String text) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel(_label),
        const SizedBox(height: 8),
        ForecastCard(
          padding: const EdgeInsets.all(18),
          children: [Text(text, style: projectionMuted(context))],
        ),
      ],
    );

    return ref
        .watch(forecastInsightsProvider)
        .when(
          loading: () => const KasyabaLoadingSkeleton(lines: 3),
          error: (_, _) => note('Tips are unavailable right now.'),
          data: (data) => data.insights.isEmpty
              ? note(
                  'Record a few weeks of spending, bills and income to get '
                  'tips here.',
                )
              : StepCarousel(
                  label: _label,
                  items: [
                    for (final insight in data.insights)
                      (insight.title, insight.detail),
                  ],
                ),
        );
  }
}
