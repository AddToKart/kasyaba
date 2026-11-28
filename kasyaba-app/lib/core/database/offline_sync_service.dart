import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../auth/auth_provider.dart';
import '../connectivity/connectivity_service.dart';
import '../providers/api_providers.dart';
import '../providers/session_refresh_provider.dart';
import 'cache_service.dart';

/// Keeps the small local mutation queue moving after connectivity returns.
/// The provider is watched by the app root so it remains active for the whole
/// authenticated session.
final offlineSyncProvider = Provider<void>((ref) {
  final cache = ref.watch(cacheServiceProvider);
  final dio = ref.watch(dioProvider);
  var syncing = false;
  Timer? retry;
  late final Future<void> Function() sync;

  // The phone's connection does not change when only the server is down, so
  // keep checking while entries wait. Entries are sent only after the server
  // answers, so an outage does not use up their five attempts.
  void scheduleRetry() {
    if (retry?.isActive ?? false) return;
    retry = Timer(const Duration(seconds: 30), () async {
      if (!ref.read(isOnlineProvider)) return;
      try {
        await dio.get('$kApiBaseUrl/health/live');
      } catch (_) {
        scheduleRetry();
        return;
      }
      await sync();
    });
  }

  sync = () async {
    if (syncing || !ref.read(isOnlineProvider)) return;
    final userId = ref.read(authProvider).userId;
    if (userId == null) return;

    syncing = true;
    try {
      final synced = await cache.syncPendingTransactions(dio, userId);
      if (synced > 0) {
        // A replay can touch balances, planning, budgets, goals, bills and
        // alerts, not just the transaction list. Reuse the session-wide
        // finance invalidation so no derived surface stays stale.
        invalidateFinanceData(ref);
      }
      final waiting = await cache.getPendingSyncTransactions(userId);
      if (waiting.isNotEmpty) scheduleRetry();
    } finally {
      syncing = false;
    }
  };

  ref.onDispose(() => retry?.cancel());
  ref.listen(pendingSyncCountProvider, (previous, next) {
    if (next > (previous ?? 0)) scheduleRetry();
  });
  unawaited(sync());
  ref.listen(connectivityStatusProvider, (_, next) {
    if (next.valueOrNull != null) unawaited(sync());
  });
  ref.listen(authProvider, (_, next) {
    if (next.isAuthenticated) unawaited(sync());
  });
});
