import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../shared/widgets/motion_components.dart';
import '../theme/app_motion.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/providers/onboarding_provider.dart';
import '../../features/tour/tour.dart';
import '../../features/tour/tour_overlay.dart';
import '../theme/kasyaba_color_scheme.dart';

/// ─────────────────────────────────────────────────────────────
///  AppShell — Floating Navigation Dock (Figma Node 106:2024)
/// ─────────────────────────────────────────────────────────────

class AppShell extends ConsumerWidget {
  final Widget child;
  final String location;

  const AppShell({super.key, required this.child, required this.location});

  int _getSelectedIndex() {
    if (location.startsWith('/transactions')) return 1;
    if (location.startsWith('/planning')) return 2;
    if (location.startsWith('/budgets') ||
        location.startsWith('/goals') ||
        location.startsWith('/bills')) {
      return 3;
    }
    if (location.startsWith('/settings') || location.startsWith('/accounts')) {
      return 4;
    }
    // /dashboard and /alerts belong to the Home tab.
    return 0;
  }

  void _onDestinationSelected(BuildContext context, int index) {
    switch (index) {
      case 0:
        context.go('/dashboard');
      case 1:
        context.go('/transactions');
      case 2:
        context.go('/planning');
      case 3:
        context.go('/budgets');
      case 4:
        context.go('/settings');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedIndex = _getSelectedIndex();
    final tourStep = ref.watch(tourStepProvider);

    final shell = Scaffold(
      extendBody: true,
      body: child,
      bottomNavigationBar: _LuxuryFloatingDock(
        selectedIndex: selectedIndex,
        onDestinationSelected: (i) => _onDestinationSelected(context, i),
      ),
    );

    // The wrapper stays put so starting the tour never rebuilds the pages.
    return PopScope(
      canPop: tourStep == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && (tourStep ?? 0) > 1) {
          _showTourStep(context, ref, tourStep! - 1);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The tabs have their own navigator. When it changes it reports that
          // there is nothing to go back to, and Android then closes the app
          // without asking, which would skip the tour. While the tour is on,
          // Back must keep coming to the app.
          NotificationListener<NavigationNotification>(
            onNotification: (notification) {
              if (tourStep == null || notification.canHandlePop) return false;
              const NavigationNotification(
                canHandlePop: true,
              ).dispatch(context);
              return true;
            },
            child: shell,
          ),
          if (tourStep != null)
            TourOverlay(
              step: tourStep,
              name: ref.watch(authProvider.select((s) => s.displayName)) ?? '',
              onNext: () => tourStep >= kTourSteps.length
                  ? _endTour(context, ref)
                  : _showTourStep(context, ref, tourStep + 1),
              onBack: () => _showTourStep(context, ref, tourStep - 1),
            ),
        ],
      ),
    );
  }

  void _showTourStep(BuildContext context, WidgetRef ref, int step) {
    ref.read(tourStepProvider.notifier).state = step;
    final route = kTourSteps[step - 1].route;
    if (location != route) context.go(route);
  }

  /// Home then shows "You are all set".
  void _endTour(BuildContext context, WidgetRef ref) {
    ref.read(tourStepProvider.notifier).state = null;
    ref.read(justOnboardedProvider.notifier).state = true;
    context.go('/dashboard');
  }
}

class _LuxuryFloatingDock extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const _LuxuryFloatingDock({
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  static const _forecastIndex = 2;
  static const _tourIds = [
    TourTargets.navHome,
    TourTargets.navActivity,
    TourTargets.navForecast,
    TourTargets.navPlan,
    TourTargets.navProfile,
  ];
  static const double _forecastRise = 31;
  static const double _maxLabelScale = 1.1;

  static const _destinations = [
    _NavDestination(
      svgAsset: 'assets/images/nav_home.svg',
      fallbackIcon: Icons.home_rounded,
      label: 'Home',
    ),
    _NavDestination(
      svgAsset: 'assets/images/nav_activity.svg',
      fallbackIcon: Icons.swap_horiz_rounded,
      label: 'Activity',
    ),
    _NavDestination(
      svgAsset: 'assets/images/nav_forecast.svg',
      fallbackIcon: Icons.insights_rounded,
      label: 'Forecast',
    ),
    _NavDestination(
      svgAsset: 'assets/images/nav_plan.svg',
      fallbackIcon: Icons.receipt_long_rounded,
      label: 'Plan',
    ),
    _NavDestination(
      svgAsset: 'assets/images/nav_profile.svg',
      fallbackIcon: Icons.person_rounded,
      label: 'Profile',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final colors = context.kColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shadowColor =
        isDark ? colors.shadow.withValues(alpha: 0.5) : colors.shadow;

    final dock = Padding(
      padding: const EdgeInsets.only(top: _forecastRise),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(34),
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(34),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
            child: Container(
              height: 68,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: colors.dockFill,
                borderRadius: BorderRadius.circular(34),
                border: Border.all(
                  color: colors.dockBorder,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  for (int i = 0; i < _destinations.length; i++) ...[
                    if (i == _forecastIndex)
                      // Gap under the raised button.
                      const Expanded(child: SizedBox.shrink())
                    else
                      Expanded(
                        child: TourAnchor(
                          id: _tourIds[i],
                          child: _NavItem(
                            destination: _destinations[i],
                            isSelected: selectedIndex == i,
                            onTap: () => onDestinationSelected(i),
                          ),
                        ),
                      ),
                    if (i < _destinations.length - 1)
                      const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // The bar has a fixed height, so its short labels grow only a little with
    // the phone's text size. The rest of the app follows it fully.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _maxLabelScale,
      child: Center(
      heightFactor: 1.0,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 370),
        margin: EdgeInsets.fromLTRB(
          10,
          0,
          10,
          bottomPadding > 0 ? bottomPadding : 16,
        ),
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            dock,
            Positioned(
              top: 0,
              child: TourAnchor(
                id: _tourIds[_forecastIndex],
                child: _ForecastButton(
                  destination: _destinations[_forecastIndex],
                  isSelected: selectedIndex == _forecastIndex,
                  onTap: () => onDestinationSelected(_forecastIndex),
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

class _ForecastButton extends StatelessWidget {
  final _NavDestination destination;
  final bool isSelected;
  final VoidCallback onTap;

  const _ForecastButton({
    required this.destination,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return Semantics(
      button: true,
      selected: isSelected,
      label: destination.label,
      excludeSemantics: true,
      child: SpringTouch(
        scaleDown: 0.92,
        onTap: () {
          AppHaptics.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: 76,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.dockBorder, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: colors.secondaryBorder.withValues(alpha: 0.55),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryButton,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: ColorFiltered(
                      colorFilter: ColorFilter.mode(
                        colors.onPrimaryButton,
                        BlendMode.srcIn,
                      ),
                      child: SvgPicture.asset(
                        destination.svgAsset,
                        width: 24,
                        height: 24,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  destination.label,
                  maxLines: 1,
                  softWrap: false,
                  style: GoogleFonts.dmSans(
                    color: isSelected
                        ? colors.textPrimary
                        : colors.textSecondary,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                    letterSpacing: 0.5,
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

class _NavDestination {
  final String svgAsset;
  final IconData fallbackIcon;
  final String label;

  const _NavDestination({
    required this.svgAsset,
    required this.fallbackIcon,
    required this.label,
  });
}

class _NavItem extends StatelessWidget {
  final _NavDestination destination;
  final bool isSelected;
  final VoidCallback onTap;

  const _NavItem({
    required this.destination,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final iconColor =
        isSelected ? colors.onDockSelected : colors.textSecondary;
    final labelColor =
        isSelected ? colors.onDockSelected : colors.textSecondary;

    return SpringTouch(
        scaleDown: 0.92,
        onTap: () {
          AppHaptics.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 54,
          decoration: BoxDecoration(
            color: isSelected ? colors.dockSelected : Colors.transparent,
            borderRadius: BorderRadius.circular(27),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: isSelected ? 1.08 : 1.0,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutBack,
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
                  child: SvgPicture.asset(
                    destination.svgAsset,
                    width: 20,
                    height: 20,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              // Shrinks to the room left under the icon.
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      softWrap: false,
                      style: GoogleFonts.dmSans(
                        color: labelColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
    );
  }
}
