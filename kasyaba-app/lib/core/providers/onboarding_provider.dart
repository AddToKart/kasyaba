import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_provider.dart';
import 'api_providers.dart';
import '../storage/secure_storage_service.dart';

const String _pendingUserKey = 'onboarding_pending_user';
String _billsKey(String userId) => 'onboarding_bills_$userId';
String _incomeTypeKey(String userId) => 'onboarding_income_type_$userId';

/// True while a newly registered user still has onboarding to finish.
///
/// Only [begin], called by registration, turns this on, so existing accounts
/// are never interrupted. The user's id is stored on the device so an app
/// restart returns them to onboarding.
class OnboardingNotifier extends StateNotifier<bool> {
  OnboardingNotifier(this._ref) : super(false) {
    _ref.listen<AuthState>(
      authProvider,
      (_, next) => _sync(next),
      fireImmediately: true,
    );
  }

  final Ref _ref;

  /// Set between pressing "Create account" and the session being saved.
  bool _registering = false;

  /// Known immediately after sign-up, before the device write finishes. Other
  /// sign-in listeners ask [isPendingFor] during that gap.
  String? _pendingUserId;

  SecureStorageService get _storage => _ref.read(secureStorageProvider);

  /// Call before registering, so nothing runs the returning-user setup.
  void begin() {
    _registering = true;
    state = true;
  }

  /// Call when registration fails.
  void abort() {
    _registering = false;
    state = false;
  }

  Future<void> _sync(AuthState auth) async {
    final userId = auth.userId;
    if (!auth.isAuthenticated || userId == null) {
      if (!_registering && mounted) state = false;
      return;
    }
    if (_registering) {
      _registering = false;
      _pendingUserId = userId;
      await _write(_pendingUserKey, userId);
      return;
    }
    final pending = await isPendingFor(userId);
    if (mounted) state = pending;
  }

  Future<bool> isPendingFor(String userId) async {
    if (_registering || _pendingUserId == userId) return true;
    try {
      return await _storage.readRaw(_pendingUserKey) == userId;
    } catch (_) {
      return false;
    }
  }

  Future<void> complete() async {
    _registering = false;
    _pendingUserId = null;
    await _write(_pendingUserKey, '');
    if (mounted) state = false;
  }

  /// Choices the server has no field for stay on this device.
  Future<void> saveAnswers({
    required String userId,
    required String? incomeType,
    required List<String> bills,
  }) async {
    // Skipping the question leaves nothing to remember.
    if (incomeType != null) await _write(_incomeTypeKey(userId), incomeType);
    await _write(_billsKey(userId), jsonEncode(bills));
  }

  /// Forgets the bills picked during setup, for someone who no longer pays
  /// them, so safe-to-spend no longer waits for their amounts.
  Future<void> forgetBills(String userId) => _write(_billsKey(userId), '[]');

  /// Keeps the phone's copy in step when the type is changed in Profile.
  Future<void> saveIncomeType(String userId, String incomeType) =>
      _write(_incomeTypeKey(userId), incomeType);

  Future<void> _write(String key, String value) async {
    try {
      await _storage.writeRaw(key, value);
    } catch (_) {
      // Losing this only means onboarding is not resumed after a restart.
    }
  }
}

final onboardingProvider = StateNotifierProvider<OnboardingNotifier, bool>(
  (ref) => OnboardingNotifier(ref),
);

/// Whether the router must show onboarding. It changes only once someone is
/// signed in, so starting or failing a sign-up never rebuilds the router.
final needsOnboardingProvider = Provider<bool>((ref) {
  final signedIn = ref.watch(authProvider.select((s) => s.isAuthenticated));
  return ref.watch(onboardingProvider) && signedIn;
});

/// Set when onboarding is finished, so Home can welcome the user once.
final justOnboardedProvider = StateProvider<bool>((ref) => false);

/// `salary`, `allowance` or `other`, as remembered on this phone. The
/// account's own `incomeType` comes first; this covers accounts and servers
/// that do not have it yet.
final incomeTypeProvider = FutureProvider<String?>((ref) async {
  final userId = ref.watch(authProvider.select((s) => s.userId));
  if (userId == null) return null;
  try {
    return await ref.read(secureStorageProvider).readRaw(_incomeTypeKey(userId));
  } catch (_) {
    return null;
  }
});

/// Bills picked during onboarding, suggested first as names in New bill.
final onboardingBillsProvider = FutureProvider<List<String>>((ref) async {
  final userId = ref.watch(authProvider.select((s) => s.userId));
  if (userId == null) return const [];
  try {
    final raw = await ref.read(secureStorageProvider).readRaw(_billsKey(userId));
    if (raw == null || raw.isEmpty) return const [];
    return (jsonDecode(raw) as List<dynamic>).cast<String>();
  } catch (_) {
    return const [];
  }
});

/// Bills ticked during setup that still have no amount: none of the saved
/// bills has their name. While any are left, safe-to-spend shows no number,
/// because a bill without an amount would count as ₱0.
final missingBillAmountsProvider = Provider<List<String>>((ref) {
  final picked = ref.watch(onboardingBillsProvider).valueOrNull ?? const [];
  if (picked.isEmpty) return const [];
  final bills = ref.watch(billsProvider).valueOrNull;
  // Not known yet: say nothing rather than block the number.
  if (bills == null) return const [];
  final added = {for (final bill in bills) bill.name.trim().toLowerCase()};
  return [
    for (final name in picked)
      if (!added.contains(name.trim().toLowerCase())) name,
  ];
});
