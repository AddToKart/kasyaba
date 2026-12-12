import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/api_providers.dart';
import '../../../core/storage/secure_storage_service.dart';

/// The goals the person has tapped "Start saving" on, kept on this phone.
///
/// A new goal shows only that button, so it is clear a goal is for saving. Its
/// progress bar and Deposit appear once saving has started. A goal that already
/// holds money counts as started, so nothing disappears for older goals.
final startedGoalsProvider =
    StateNotifierProvider<StartedGoalsNotifier, Set<String>>(
      (ref) => StartedGoalsNotifier(ref.watch(secureStorageProvider)),
    );

class StartedGoalsNotifier extends StateNotifier<Set<String>> {
  StartedGoalsNotifier(this._storage) : super(const <String>{}) {
    unawaited(_load());
  }

  static const storageKey = 'started_goal_ids';

  final SecureStorageService _storage;

  Future<void> _load() async {
    try {
      final raw = await _storage.readRaw(storageKey);
      if (raw == null || raw.isEmpty) return;
      // Ids tapped before this finished loading stay.
      state = {...raw.split(','), ...state};
    } catch (_) {
      return;
    }
  }

  void start(String goalId) {
    if (state.contains(goalId)) return;
    state = {...state, goalId};
    unawaited(
      _storage.writeRaw(storageKey, state.join(',')).catchError((_) {}),
    );
  }
}

/// True when [goal]'s bar and Deposit should show.
bool goalHasStarted(SavingsGoal goal, Set<String> started) =>
    goal.status == GoalStatus.completed ||
    goal.currentAmount > 0 ||
    started.contains(goal.id);
