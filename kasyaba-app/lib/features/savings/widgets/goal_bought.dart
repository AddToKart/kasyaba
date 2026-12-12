import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../dashboard/widgets/split_cards.dart' show askAmount;

/// "Goal achieved": asks what it really cost, then records it. Its money is
/// released first, so it is taken from Savings once, not twice, and it shows
/// in Activity as an expense.
Future<void> markGoalAchieved(
  BuildContext context,
  WidgetRef ref,
  SavingsGoal goal,
) async {
  final price = await askAmount(
    context,
    title: 'How much did it cost?',
    initial: goal.targetAmount,
  );
  if (price == null || !context.mounted) return;
  try {
    await ref
        .read(splitActionsProvider)
        .buyGoal(goalId: goal.id, amount: price);
    if (context.mounted) {
      KasyabaToast.showSuccess(
        context,
        'Enjoy your ${goal.name}!',
        subtitle: '${CurrencyFormatter.format(price)} taken from Savings.',
      );
    }
  } catch (e) {
    if (context.mounted) {
      KasyabaToast.showError(
        context,
        friendlyErrorMessage(e, fallback: 'Could not save the purchase.'),
      );
    }
  }
}
