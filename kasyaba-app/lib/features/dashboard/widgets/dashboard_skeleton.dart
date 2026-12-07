import 'package:flutter/material.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';

/// What Home shows while it loads: every card in the shape of its content,
/// with one soft light passing over them all.

/// Sweeps a highlight across [child]. With animations turned off on the phone,
/// the placeholder simply stays still.
class Shimmer extends StatefulWidget {
  final Widget child;

  const Shimmer({super.key, required this.child});

  static const Duration period = Duration(milliseconds: 1500);

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: Shimmer.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;

    final light = context.kColors.textPrimary;
    final screenWidth = MediaQuery.sizeOf(context).width;
    return AnimatedBuilder(
      animation: _sweep,
      child: widget.child,
      builder: (context, child) => ShaderMask(
        // Drawn only where the placeholder is, so the gaps stay clear.
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) {
          // Placed by the screen's width, so cards of any size move together.
          final width = screenWidth * 0.7;
          final left = -width + (screenWidth + width) * _sweep.value;
          return LinearGradient(
            colors: [
              light.withValues(alpha: 0),
              light.withValues(alpha: 0.13),
              light.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(left, 0, width, bounds.height));
        },
        child: child,
      ),
    );
  }
}

/// Fades from the [skeleton] to the loaded [child] instead of snapping.
class LoadingSwap extends StatelessWidget {
  final bool isLoading;
  final Widget skeleton;
  final Widget Function() child;

  const LoadingSwap({
    super.key,
    required this.isLoading,
    required this.skeleton,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      // Cards keep the full width while one fades into the other.
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        fit: StackFit.passthrough,
        children: [...previous, ?current],
      ),
      child: KeyedSubtree(
        key: ValueKey(isLoading),
        child: isLoading ? skeleton : child(),
      ),
    );
  }
}

/// A rounded bar standing in for a line of text, or a button.
class _Bone extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const _Bone({this.width, this.height = 12, this.radius = 8});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.kColors.icon.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  const _SkeletonCard({
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.skeletonFill,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: colors.cardBorder),
      ),
      child: child,
    );
  }
}

/// A short bar that never runs wider than its card.
class _Line extends StatelessWidget {
  final double widthFactor;
  final double height;

  const _Line(this.widthFactor, {this.height = 12});

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    alignment: Alignment.centerLeft,
    widthFactor: widthFactor,
    child: _Bone(height: height),
  );
}

/// "Safe to spend today".
class HeroCardSkeleton extends StatelessWidget {
  const HeroCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading your home page',
      child: const Shimmer(
        child: _SkeletonCard(
          radius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Line(0.42, height: 11),
              SizedBox(height: 16),
              _Line(0.68, height: 36),
              SizedBox(height: 14),
              _Line(0.82),
              SizedBox(height: 18),
              _Bone(height: 8, radius: 4),
              SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [_Bone(width: 96), _Bone(width: 118, height: 18)],
              ),
              SizedBox(height: 20),
              Row(
                children: [
                  Expanded(child: _Bone(height: 48, radius: 24)),
                  SizedBox(width: 12),
                  Expanded(child: _Bone(height: 48, radius: 24)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The KasyaBa? button, which loads along with the rest.
class KasyaBaCardSkeleton extends StatelessWidget {
  const KasyaBaCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: Shimmer(
        child: _SkeletonCard(
          radius: 36,
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Line(0.36, height: 15),
                    SizedBox(height: 12),
                    _Line(0.88, height: 11),
                  ],
                ),
              ),
              SizedBox(width: 12),
              _Bone(width: 44, height: 44, radius: 22),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Your money lasts".
class QuickStatsSkeleton extends StatelessWidget {
  const QuickStatsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: Shimmer(
        child: _SkeletonCard(
          radius: 22,
          padding: EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Line(0.5, height: 16),
              SizedBox(height: 10),
              _Line(0.35, height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Spending this month".
class SpendingCardSkeleton extends StatelessWidget {
  const SpendingCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const ExcludeSemantics(
      child: Shimmer(
        child: _SkeletonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Line(0.45, height: 11),
              SizedBox(height: 14),
              _Line(0.58, height: 26),
              SizedBox(height: 22),
              _Bone(height: 10, radius: 5),
              SizedBox(height: 18),
              _Line(0.72),
              SizedBox(height: 12),
              _Line(0.52),
            ],
          ),
        ),
      ),
    );
  }
}

/// Recent activity.
class ActivityCardSkeleton extends StatelessWidget {
  const ActivityCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    const row = Padding(
      padding: EdgeInsets.only(top: 16),
      child: Row(
        children: [
          _Bone(width: 40, height: 40, radius: 20),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Line(0.6, height: 13),
                SizedBox(height: 8),
                _Line(0.38, height: 10),
              ],
            ),
          ),
          SizedBox(width: 12),
          _Bone(width: 68, height: 13),
        ],
      ),
    );
    return const ExcludeSemantics(
      child: Shimmer(
        child: _SkeletonCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_Line(0.4, height: 11), row, row, row],
          ),
        ),
      ),
    );
  }
}
