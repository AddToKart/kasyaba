import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../shared/widgets/kasyaba_toast.dart';

/// "Goal achieved": only marks the goal as done. It asks for no price, adds
/// nothing to Activity and does not change Savings or any other part.
Future<void> markGoalAchieved(
  BuildContext context,
  WidgetRef ref,
  SavingsGoal goal,
) async {
  try {
    await ref.read(splitActionsProvider).buyGoal(goalId: goal.id);
    if (context.mounted) {
      KasyabaToast.showSuccess(
        context,
        'Enjoy your ${goal.name}!',
        subtitle: 'Your Savings did not change.',
      );
    }
  } catch (e) {
    if (context.mounted) {
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(e, fallback: 'Could not mark the goal as done.'),
      );
    }
  }
}
