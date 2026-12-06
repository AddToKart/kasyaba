import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Null when the tour is off, 0 for its welcome card, then 1 to
/// [kTourSteps].length.
final tourStepProvider = StateProvider<int?>((ref) => null);

/// Names of the widgets the tour can spotlight.
abstract final class TourTargets {
  static const hero = 'hero';
  static const actions = 'actions';
  static const navHome = 'nav-home';
  static const navActivity = 'nav-activity';
  static const navForecast = 'nav-forecast';
  static const navPlan = 'nav-plan';
  static const navProfile = 'nav-profile';
}

class TourStepInfo {
  final String route;

  /// The tab the card points at.
  final String navTarget;

  /// Something on the page to spotlight as well.
  final String? pageTarget;
  final String title;
  final String body;

  const TourStepInfo({
    required this.route,
    required this.navTarget,
    required this.title,
    required this.body,
    this.pageTarget,
  });
}

const List<TourStepInfo> kTourSteps = [
  TourStepInfo(
    route: '/dashboard',
    navTarget: TourTargets.navHome,
    pageTarget: TourTargets.hero,
    title: 'Your safe to spend',
    body:
        'This is how much you can safely spend until payday, after bills and savings. Tap Breakdown to see exactly how we calculate it.',
  ),
  TourStepInfo(
    route: '/dashboard',
    navTarget: TourTargets.navHome,
    pageTarget: TourTargets.actions,
    title: 'Add an activity',
    body:
        'Tap Expense when you spend and Income when you get paid. Logging takes a few seconds.',
  ),
  TourStepInfo(
    route: '/transactions',
    navTarget: TourTargets.navActivity,
    title: 'See every activity',
    body:
        'Activity keeps all your expenses, income, and transfers. Search or filter whenever you need.',
  ),
  TourStepInfo(
    route: '/planning/check',
    navTarget: TourTargets.navForecast,
    title: 'Check before you buy',
    body:
        'Not sure you can afford something? KasyaBa? tells you if it fits before you spend. You can also use the middle button.',
  ),
  TourStepInfo(
    route: '/budgets',
    navTarget: TourTargets.navPlan,
    title: 'Plan ahead',
    body:
        'Set budgets, save for goals, and add bills in Plan, so we can set your money aside for you.',
  ),
  TourStepInfo(
    route: '/settings',
    navTarget: TourTargets.navProfile,
    title: 'Make it yours',
    body:
        'In Profile, manage your accounts, reminders, and privacy settings.',
  ),
];

/// Marks a widget so the tour can find where it is on screen.
class TourAnchor extends StatefulWidget {
  final String id;
  final Widget child;

  const TourAnchor({super.key, required this.id, required this.child});

  /// Mounted anchors by id; the newest one wins during page transitions.
  static final Map<String, List<BuildContext>> _mounted = {};

  /// The anchor's rectangle in global coordinates, if it is on screen.
  static Rect? rectOf(String id) {
    final contexts = _mounted[id];
    if (contexts == null) return null;
    for (final context in contexts.reversed) {
      if (!context.mounted) continue;
      final box = context.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        return box.localToGlobal(Offset.zero) & box.size;
      }
    }
    return null;
  }

  @override
  State<TourAnchor> createState() => _TourAnchorState();
}

class _TourAnchorState extends State<TourAnchor> {
  @override
  void initState() {
    super.initState();
    TourAnchor._mounted.putIfAbsent(widget.id, () => []).add(context);
  }

  @override
  void dispose() {
    TourAnchor._mounted[widget.id]?.remove(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
