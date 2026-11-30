import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app/theme/kasyaba_color_scheme.dart';
import '../../shared/widgets/pill_button.dart';
import 'tour.dart';

/// Dims the app, spotlights the current step's targets and explains them.
/// It blocks touches underneath and has no skip button: Next on the last step
/// is the only way to finish it.
class TourOverlay extends StatefulWidget {
  final int step;
  final String name;
  final VoidCallback onNext;
  final VoidCallback onBack;

  const TourOverlay({
    super.key,
    required this.step,
    required this.name,
    required this.onNext,
    required this.onBack,
  });

  @override
  State<TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<TourOverlay> {
  List<Rect> _spots = const [];
  Rect? _navSpot;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback(_measure);
  }

  /// Follows the targets through page transitions. Registering a post-frame
  /// callback does not schedule frames, so this idles when the app is still.
  void _measure(Duration _) {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize && widget.step > 0) {
      final info = kTourSteps[widget.step - 1];
      Rect? local(String? id, double inflate) {
        final rect = id == null ? null : TourAnchor.rectOf(id);
        return rect?.shift(-box.localToGlobal(Offset.zero)).inflate(inflate);
      }

      final nav = local(info.navTarget, 2);
      final spots = [?local(info.pageTarget, 4), ?nav];
      if (nav != _navSpot || !_sameRects(spots, _spots)) {
        setState(() {
          _spots = spots;
          _navSpot = nav;
        });
      }
    } else if (_spots.isNotEmpty) {
      setState(() {
        _spots = const [];
        _navSpot = null;
      });
    }
    SchedulerBinding.instance.addPostFrameCallback(_measure);
  }

  static bool _sameRects(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final isWelcome = widget.step == 0;
    final barrier = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      onVerticalDragUpdate: (_) {},
      child: CustomPaint(
        size: Size.infinite,
        painter: _SpotlightPainter(
          spots: isWelcome ? const [] : _spots,
          dim: colors.scrim,
          ring: colors.textPrimary,
        ),
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: isWelcome
                ? BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                    child: barrier,
                  )
                : barrier,
          ),
          if (isWelcome)
            Center(child: _welcomeCard(context))
          else
            Positioned(
              left: 20,
              right: 20,
              bottom: 124 + MediaQuery.paddingOf(context).bottom,
              child: _stepCard(context),
            ),
        ],
      ),
    );
  }

  BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
    color: context.kColors.card,
    borderRadius: BorderRadius.circular(28),
    border: Border.all(color: context.kColors.cardBorderStrong),
  );

  TextStyle _display(BuildContext context, double size) =>
      GoogleFonts.bricolageGrotesque(
        fontSize: size,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: context.kColors.textPrimary,
      );

  TextStyle _muted(BuildContext context, double size) => GoogleFonts.dmSans(
    fontSize: size,
    height: 1.45,
    color: context.kColors.textSecondary,
  );

  Widget _welcomeCard(BuildContext context) {
    final colors = context.kColors;
    final firstName = widget.name.trim().split(' ').first;

    Widget bar(double width, Color color) => Container(
      width: width,
      height: 11,
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
    );

    return Container(
      margin: const EdgeInsets.all(20),
      constraints: const BoxConstraints(maxWidth: 380),
      decoration: _cardDecoration(context),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            bar(34, colors.textPrimary),
            bar(26, colors.icon),
            bar(18, colors.secondaryBorder),
            const SizedBox(height: 12),
            Text(
              firstName.isEmpty
                  ? 'Welcome to KasyaBa?'
                  : 'Hi, $firstName!\nWelcome to KasyaBa?',
              style: _display(context, 27),
            ),
            const SizedBox(height: 12),
            Text(
              'Let us show you around. This quick tour takes about a minute and shows where everything is.',
              style: _muted(context, 14.5),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              children: [
                for (final label in [
                  '${kTourSteps.length} steps',
                  'About 1 minute',
                ])
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.dockSelected,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      label,
                      style: GoogleFonts.dmSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: colors.onDockSelected,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            PillButton(label: 'Start the tour', onPressed: widget.onNext),
          ],
        ),
      ),
    );
  }

  Widget _stepCard(BuildContext context) {
    final colors = context.kColors;
    final info = kTourSteps[widget.step - 1];
    final isLast = widget.step == kTourSteps.length;
    final cardWidth = MediaQuery.sizeOf(context).width - 40;
    // The pointer aims at the highlighted tab.
    final pointerX = ((_navSpot?.center.dx ?? cardWidth / 2 + 20) - 20 - 10)
        .clamp(22.0, cardWidth - 42);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: _cardDecoration(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    'STEP ${widget.step} OF ${kTourSteps.length}',
                    style: _muted(context, 12).copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                  const Spacer(),
                  for (var i = 1; i <= kTourSteps.length; i++)
                    Container(
                      width: i == widget.step ? 18 : 6,
                      height: 6,
                      margin: const EdgeInsets.only(left: 4),
                      decoration: BoxDecoration(
                        color: i <= widget.step
                            ? colors.textPrimary
                            : colors.textSecondary.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(info.title, style: _display(context, 22)),
              const SizedBox(height: 8),
              Text(info.body, style: _muted(context, 14)),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (widget.step > 1)
                    PillButton(
                      label: 'Back',
                      icon: Icons.arrow_back_rounded,
                      variant: PillButtonVariant.secondary,
                      height: 46,
                      expand: false,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      onPressed: widget.onBack,
                    ),
                  const Spacer(),
                  PillButton(
                    label: isLast ? 'Finish' : 'Next',
                    icon: Icons.arrow_forward_rounded,
                    height: 46,
                    expand: false,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    onPressed: widget.onNext,
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: pointerX),
          child: CustomPaint(
            size: const Size(20, 10),
            painter: _PointerPainter(
              fill: colors.card,
              border: colors.cardBorderStrong,
            ),
          ),
        ),
      ],
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final List<Rect> spots;
  final Color dim;
  final Color ring;

  const _SpotlightPainter({
    required this.spots,
    required this.dim,
    required this.ring,
  });

  @override
  void paint(Canvas canvas, Size size) {
    var shade = Path()..addRect(Offset.zero & size);
    final holes = [
      for (final rect in spots)
        RRect.fromRectAndRadius(rect, const Radius.circular(30)),
    ];
    for (final hole in holes) {
      shade = Path.combine(
        PathOperation.difference,
        shade,
        Path()..addRRect(hole),
      );
    }
    canvas.drawPath(shade, Paint()..color = dim);
    for (final hole in holes) {
      canvas.drawRRect(
        hole.inflate(3),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = ring.withValues(alpha: 0.18),
      );
      canvas.drawRRect(
        hole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = ring,
      );
    }
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) =>
      old.spots != spots || old.dim != dim || old.ring != ring;
}

class _PointerPainter extends CustomPainter {
  final Color fill;
  final Color border;

  const _PointerPainter({required this.fill, required this.border});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, -1)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, -1);
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = border,
    );
  }

  @override
  bool shouldRepaint(_PointerPainter old) =>
      old.fill != fill || old.border != border;
}
