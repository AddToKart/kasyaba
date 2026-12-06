import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/utils/currency_formatter.dart';

// The pieces the Forecast and Outlook pages are built from (Figma nodes
// 4:1953 and 4:2041).

/// The small spaced-out heading above a card.
class SectionLabel extends StatelessWidget {
  final String text;

  /// Shown at the right end, such as "1 of 3".
  final String? trailing;

  const SectionLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final style = GoogleFonts.dmSans(
      color: context.kColors.icon,
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 1,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: style)),
          if (trailing != null)
            Text(trailing!, style: style.copyWith(letterSpacing: 0)),
        ],
      ),
    );
  }
}

/// A card. The [hero] one holds a page's main figure.
class ForecastCard extends StatelessWidget {
  final bool hero;
  final EdgeInsetsGeometry padding;
  final List<Widget> children;

  const ForecastCard({
    super.key,
    this.hero = false,
    this.padding = const EdgeInsets.all(16),
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: hero ? colors.cardHero : colors.card,
        borderRadius: BorderRadius.circular(hero ? 28 : 24),
        border: Border.all(
          color: hero ? colors.cardBorderStrong : colors.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// A hero card's large amount, shrinking instead of being cut off.
class HeroAmount extends StatelessWidget {
  final double amount;

  const HeroAmount(this.amount, {super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return FittedBox(
      alignment: Alignment.centerLeft,
      fit: BoxFit.scaleDown,
      child: Text(
        CurrencyFormatter.format(amount),
        style: GoogleFonts.bricolageGrotesque(
          fontSize: 36,
          height: 44 / 36,
          fontWeight: FontWeight.w700,
          color: amount < 0 ? colors.danger : colors.textPrimary,
        ),
      ),
    );
  }
}

/// How a [MoneyRow] amount is signed and coloured.
enum MoneyKind { moneyIn, moneyOut, result }

class MoneyRow extends StatelessWidget {
  final String label;
  final double amount;
  final MoneyKind kind;

  const MoneyRow(this.label, this.amount, this.kind, {super.key});

  /// "+₱1" coming in, "−₱1" going out, and never "−₱0".
  static String signed(double amount, MoneyKind kind) {
    final shown = CurrencyFormatter.toPesos(amount) == 0 ? 0.0 : amount;
    final text = CurrencyFormatter.format(shown.abs());
    if (shown == 0) return text;
    final isNegative = kind == MoneyKind.moneyOut ? shown > 0 : shown < 0;
    if (isNegative) return '−$text';
    return kind == MoneyKind.result ? text : '+$text';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final isResult = kind == MoneyKind.result;
    final size = isResult ? 16.0 : 15.0;
    final isZero = CurrencyFormatter.toPesos(amount) == 0;
    return SizedBox(
      height: isResult ? 50 : 42,
      child: Row(
        children: [
          Expanded(
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: GoogleFonts.dmSans(
                  fontSize: size,
                  fontWeight: isResult ? FontWeight.w700 : FontWeight.w400,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            signed(amount, kind),
            style: GoogleFonts.dmSans(
              fontSize: size,
              fontWeight: FontWeight.w700,
              fontFeatures: CurrencyFormatter.tabularFigures,
              color: switch (kind) {
                MoneyKind.result =>
                  amount < -0.005 ? colors.danger : colors.textPrimary,
                _ when isZero => colors.textSecondary,
                MoneyKind.moneyIn => colors.success,
                MoneyKind.moneyOut => colors.textPrimary,
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A tappable card with a title, a short line under it and a chevron.
class LinkRowCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Turns the chevron down while the card's details are shown under it.
  final bool isExpanded;

  /// Shown inside the card, under the row.
  final Widget? details;

  const LinkRowCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isExpanded = false,
    this.details,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Material(
      color: colors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 66),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: GoogleFonts.dmSans(
                              color: colors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: GoogleFonts.dmSans(
                              color: colors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    AnimatedRotation(
                      turns: isExpanded ? 0.25 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: SvgPicture.asset(
                        'assets/images/row_chevron.svg',
                        width: 16,
                        height: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ?details,
        ],
      ),
    );
  }
}
