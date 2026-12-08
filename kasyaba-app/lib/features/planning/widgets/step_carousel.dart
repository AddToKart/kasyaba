import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import 'forecast_blocks.dart';

/// One card at a time with its place ("1 of 3"), dots and a button for the
/// next one, as in "Tip for you" and "Where you stand".
class StepCarousel extends StatefulWidget {
  final String label;

  /// A title and its explanation for each card.
  final List<(String, String)> items;

  const StepCarousel({super.key, required this.label, required this.items});

  @override
  State<StepCarousel> createState() => _StepCarouselState();
}

class _StepCarouselState extends State<StepCarousel> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();

    final colors = context.kColors;
    // The list can get shorter while the page is open.
    final index = _index % items.length;
    final (title, detail) = items[index];
    final hasMore = items.length > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          widget.label,
          trailing: hasMore ? '${index + 1} of ${items.length}' : null,
        ),
        const SizedBox(height: 8),
        ForecastCard(
          // The button keeps a full-size touch area around its 36px shape, so
          // less space is added around it.
          padding: EdgeInsets.fromLTRB(18, 18, 18, hasMore ? 12 : 18),
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 62),
              child: Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.dmSans(
                        color: colors.textPrimary,
                        fontSize: 15,
                        height: 20 / 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: GoogleFonts.dmSans(
                        color: colors.textSecondary,
                        fontSize: 13,
                        height: 19 / 13,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (hasMore) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < items.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: i == index ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == index
                                  ? colors.textPrimary
                                  : colors.secondaryBorder,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: () {
                      AppHaptics.selectionClick();
                      setState(() => _index = (index + 1) % items.length);
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.padded,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      backgroundColor: colors.canvas.withValues(alpha: 0.55),
                      side: BorderSide(color: colors.cardBorderStrong),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: Text(
                      'Next tip',
                      style: GoogleFonts.dmSans(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}
