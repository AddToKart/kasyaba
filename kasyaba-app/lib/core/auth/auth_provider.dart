import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import '../api/api_client.dart';
import '../storage/secure_storage_service.dart';
import 'session_events.dart';

// Auth state
/// The account is waiting to be deleted. Signing in again with
/// [AuthNotifier.login] and `cancelDeletion` keeps it.
class AccountPendingDeletion implements Exception {
  final DateTime? deletionDate;

  const AccountPendingDeletion(this.deletionDate);
}

class AuthState {
  final bool isAuthenticated;
  final String? userId;
  final String? email;
  final String? displayName;
  final bool hasPassword;
  final bool isInitializing;
  final bool isLoading;
  final String? error;

  const AuthState({
    this.isAuthenticated = false,
    this.userId,
    this.email,
    this.displayName,
    this.hasPassword = false,
    this.isInitializing = false,
    this.isLoading = false,
    this.error,
  });

  AuthState copyWith({
    bool? isAuthenticated,
    String? userId,
    String? email,
    String? displayName,
    bool? hasPassword,
    bool? isInitializing,
    bool? isLoading,
    String? error,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      userId: userId ?? this.userId,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      hasPassword: hasPassword ?? this.hasPassword,
      isInitializing: isInitializing ?? this.isInitializing,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

class AuthNotifier extends StateNotifier<AuthState> {
  final Dio _dio;
  final SecureStorageService _storage;
  StreamSubscription<void>? _sessionExpiredSubscription;
  int _authOperation = 0;

  AuthNotifier(this._dio, this._storage, Stream<void> sessionExpired)
    : super(const AuthState(isInitializing: true)) {
    _sessionExpiredSubscription = sessionExpired.listen((_) {
      _handleSessionExpired();
    });
    unawaited(checkAuth());
  }

  @override
  void dispose() {
    _sessionExpiredSubscription?.cancel();
    super.dispose();
  }

  /// Forces a local sign-out when the refresh token is rejected so the UI
  /// cannot remain "signed in" with credentials the server no longer accepts.
  void _handleSessionExpired() {
    ++_authOperation;
    state = const AuthState();
    unawaited(_storage.clearTokens().catchError((_) {}));
  }

  String _extractDisplayName(
    Map<String, dynamic>? userJson,
    String fallbackEmail,
  ) {
    if (userJson != null) {
      final name = userJson['displayName'] as String?;
      if (name != null && name.trim().isNotEmpty) return name.trim();
    }
    if (fallbackEmail.isNotEmpty && fallbackEmail.contains('@')) {
      final prefix = fallbackEmail.split('@')[0];
      if (prefix.isNotEmpty) {
        return prefix[0].toUpperCase() + prefix.substring(1);
      }
    }
    return 'User';
  }

  Future<void> _restoreCachedUser(int operation) async {
    try {
      final cached = await _storage.getCachedUser();
      if (!mounted || operation != _authOperation || cached == null) return;
      final email = cached['email'] ?? '';
      state = AuthState(
        isAuthenticated: true,
        userId: cached['id'],
        email: email,
        displayName: cached['displayName'] ?? _extractDisplayName(null, email),
        isInitializing: false,
      );
    } catch (_) {
      // Offline restoration is best-effort; the next online check can recover.
    }
  }

  Future<void> checkAuth() async {
    final operation = ++_authOperation;
    try {
      final token = await _storage.getAccessToken();
      if (!mounted || operation != _authOperation) return;
      if (token != null) {
        final response = await _dio.get('/auth/me');
        if (!mounted || operation != _authOperation) return;
        final user = response.data['data'] as Map<String, dynamic>?;
        if (user != null) {
          final email = (user['email'] as String?) ?? '';
          state = AuthState(
            isAuthenticated: true,
            userId: user['id'] as String?,
            email: email,
            displayName: _extractDisplayName(user, email),
            hasPassword: (user['hasPassword'] as bool?) ?? false,
          );
          final userId = user['id'] as String?;
          if (userId != null) {
            unawaited(
              _storage
                  .saveUser(
                    userId: userId,
                    email: email,
                    displayName: _extractDisplayName(user, email),
                  )
                  .catchError((_) {}),
            );
          }
        } else {
          await _storage.clearTokens();
        }
      }
    } on DioException catch (error) {
      if (!mounted || operation != _authOperation) return;
      if (error.response?.statusCode == 401) {
        try {
          await _storage.clearTokens();
        } catch (_) {
          // Ignore cleanup failures after an invalid session.
        }
      } else {
        await _restoreCachedUser(operation);
      }
    } catch (_) {
      await _restoreCachedUser(operation);
    } finally {
      // Guarantee the startup gate is always released, even when the token is
      // missing, the network is down, and no cached user exists.
      if (mounted && operation == _authOperation && state.isInitializing) {
        state = state.copyWith(isInitializing: false);
      }
    }
  }

  Future<void> register(
    String email,
    String password, {
    String? displayName,
  }) async {
    final operation = ++_authOperation;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final response = await _dio.post(
        '/auth/register',
        data: {
          'email': email,
          'password': password,
          'displayName': displayName,
        },
      );
      final data = response.data['data'];
      final user = data['user'] as Map<String, dynamic>?;
      final resolvedEmail = (user?['email'] as String?) ?? email;
      await _storage.saveTokens(
        data['accessToken'],
        data['refreshToken'],
        userId: user?['id'] as String?,
        email: resolvedEmail,
        displayName: _extractDisplayName(user, resolvedEmail),
      );
      if (!mounted || operation != _authOperation) return;
      state = AuthState(
        isAuthenticated: true,
        userId: user?['id'] as String?,
        email: resolvedEmail,
        displayName: _extractDisplayName(user, resolvedEmail),
        hasPassword: (user?['hasPassword'] as bool?) ?? true,
      );
    } on DioException catch (e) {
      if (!mounted || operation != _authOperation) return;
      final error =
          e.response?.data?['error']?['message'] ?? 'Registration failed';
      state = state.copyWith(isLoading: false, error: error);
      rethrow;
    } catch (_) {
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(isLoading: false, error: 'Registration failed');
      rethrow;
    }
  }

  /// [cancelDeletion] keeps an account that is waiting to be deleted. Without
  /// it, such an account throws [AccountPendingDeletion].
  Future<void> login(
    String email,
    String password, {
    bool cancelDeletion = false,
  }) async {
    final operation = ++_authOperation;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final response = await _dio.post(
        '/auth/login',
        data: {
          'email': email,
          'password': password,
          if (cancelDeletion) 'cancelDeletion': true,
        },
      );
      final data = response.data['data'];
      final user = data['user'] as Map<String, dynamic>?;
      final resolvedEmail = (user?['email'] as String?) ?? email;
      await _storage.saveTokens(
        data['accessToken'],
        data['refreshToken'],
        userId: user?['id'] as String?,
        email: resolvedEmail,
        displayName: _extractDisplayName(user, resolvedEmail),
      );
      if (!mounted || operation != _authOperation) return;
      state = AuthState(
        isAuthenticated: true,
        userId: user?['id'] as String?,
        email: resolvedEmail,
        displayName: _extractDisplayName(user, resolvedEmail),
        hasPassword: (user?['hasPassword'] as bool?) ?? true,
      );
    } on DioException catch (e) {
      if (!mounted || operation != _authOperation) return;
      final body = e.response?.data;
      final problem = body is Map ? body['error'] : null;
      if (problem is Map && problem['code'] == 'ACCOUNT_PENDING_DELETION') {
        // Not shown as an error: the user is asked whether to keep it.
        state = state.copyWith(isLoading: false, error: null);
        final fields = problem['fields'];
        throw AccountPendingDeletion(
          DateTime.tryParse(
            '${fields is Map ? fields['deletionScheduledAt'] : ''}',
          ),
        );
      }
      final error = e.response?.data?['error']?['message'] ?? 'Login failed';
      state = state.copyWith(isLoading: false, error: error);
      rethrow;
    } catch (_) {
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(isLoading: false, error: 'Login failed');
      rethrow;
    }
  }

  /// Sends a password reset link or verification code to the given [email].
  Future<void> requestPasswordReset(String email) async {
    final operation = ++_authOperation;
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _dio.post(
        '/auth/forgot-password',
        data: {'email': email},
      );
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(isLoading: false);
    } on DioException catch (e) {
      if (!mounted || operation != _authOperation) return;
      final error =
          e.response?.data?['error']?['message'] ?? 'Failed to send reset code';
      state = state.copyWith(isLoading: false, error: error);
      rethrow;
    } catch (_) {
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(isLoading: false, error: 'Failed to send reset code');
      rethrow;
    }
  }

  /// Verifies a 6-digit OTP code for the given [email].
  /// Returns the short-lived reset token (JWT) on success.
  Future<String> verifyOtp({
    required String email,
    required String otp,
  }) async {
    final operation = ++_authOperation;
    state = state.copyWith(isLoading: true, error: null);
    try {
      final response = await _dio.post(
        '/auth/verify-otp',
        data: {
          'email': email.trim().toLowerCase(),
          'otp': otp.trim(),
        },
      );
      if (!mounted || operation != _authOperation) return '';
      state = state.copyWith(isLoading: false);
      final resetToken = response.data['data']?['resetToken'] as String?;
      if (resetToken == null || resetToken.isEmpty) {
        throw const FormatException('Missing reset token in verification response.');
      }
      return resetToken;
    } on DioException catch (e) {
      if (!mounted || operation != _authOperation) rethrow;
      final error =
          e.response?.data?['error']?['message'] ?? 'Invalid verification code';
      state = state.copyWith(isLoading: false, error: error);
      rethrow;
    } catch (_) {
      if (!mounted || operation != _authOperation) rethrow;
      state = state.copyWith(
        isLoading: false,
        error: 'Invalid verification code',
      );
      rethrow;
    }
  }

  /// Completes password reset using the 5-minute [resetToken] and [newPassword].
  Future<void> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    final operation = ++_authOperation;
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _dio.post(
        '/auth/reset-password',
        options: Options(
          headers: {'Authorization': 'Bearer $resetToken'},
        ),
        data: {
          'newPassword': newPassword,
        },
      );
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(isLoading: false);
    } on DioException catch (e) {
      if (!mounted || operation != _authOperation) return;
      final error =
          e.response?.data?['error']?['message'] ?? 'Failed to reset password';
      state = state.copyWith(isLoading: false, error: error);
      rethrow;
    } catch (_) {
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to reset password',
      );
      rethrow;
    }
  }

  /// Updates the current authenticated user's password.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final operation = ++_authOperation;
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _dio.post(
        '/auth/change-password',
        data: {
          'currentPassword': currentPassword,
          'newPassword': newPassword,
        },
      );
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(isLoading: false);
    } on DioException catch (e) {
      if (!mounted || operation != _authOperation) return;
      final error =
          e.response?.data?['error']?['message'] ?? 'Failed to update password';
      state = state.copyWith(isLoading: false, error: error);
      rethrow;
    } catch (_) {
      if (!mounted || operation != _authOperation) return;
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to update password',
      );
      rethrow;
    }
  }

  /// Locally updates the cached display name so UI reflects edits instantly.
  void setDisplayName(String name) {
    state = state.copyWith(displayName: name);
    _saveCachedUser();
  }

  /// Keeps the new email after it was changed in Profile.
  void setEmail(String email) {
    state = state.copyWith(email: email);
    _saveCachedUser();
  }

  void _saveCachedUser() {
    final id = state.userId;
    final email = state.email;
    if (id == null || email == null) return;
    unawaited(
      _storage
          .saveUser(userId: id, email: email, displayName: state.displayName)
          .catchError((_) {}),
    );
  }

  /// Fetches a portable JSON export of the signed-in user's financial data.
  Future<Map<String, dynamic>> exportData() async {
    final response = await _dio.get('/auth/export');
    final data = response.data['data'];
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Unexpected export response format.');
    }
    return data;
  }

  /// Restores a portable JSON backup of the signed-in user's financial data.
  Future<Map<String, dynamic>> restoreData(Map<String, dynamic> backupJson) async {
    final response = await _dio.post('/auth/restore', data: backupJson);
    final data = response.data['data'];
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Unexpected restore response format.');
    }
    return data;
  }

  /// Permanently deletes the signed-in account and all associated server data,
  /// then clears local credentials and session state.
  ///
  /// [password] is required by the API for accounts that have one; Google-only
  /// accounts are confirmed by the active session.
  /// Asks for the account to be deleted and signs out. Returns when it will
  /// be deleted, or null when it is already gone (older servers delete at
  /// once).
  Future<DateTime?> deleteAccount({String? password}) async {
    final operation = ++_authOperation;
    state = state.copyWith(isLoading: true, error: null);
    DateTime? deletionDate;
    try {
      final response = await _dio.delete(
        '/auth/me',
        data: {
          if (password != null && password.isNotEmpty) 'password': password,
        },
      );
      final body = response.data;
      final data = body is Map ? body['data'] : null;
      deletionDate = data is Map
          ? DateTime.tryParse('${data['deletionScheduledAt'] ?? ''}')
          : null;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      // 404 means the account is already gone as far as this device is
      // concerned; every other failure (including a wrong password) must be
      // surfaced so the local session is not cleared prematurely.
      if (status != 404) {
        if (mounted && operation == _authOperation) {
          final error =
              e.response?.data?['error']?['message'] ??
              'Failed to delete account';
          state = state.copyWith(isLoading: false, error: error);
        }
        rethrow;
      }
    } catch (_) {
      if (mounted && operation == _authOperation) {
        state = state.copyWith(
          isLoading: false,
          error: 'Failed to delete account',
        );
      }
      rethrow;
    }

    try {
      await _storage.clearTokens();
    } catch (_) {
      // Server-side deletion already succeeded; local cleanup is best effort
      // so the user is never blocked from leaving the deleted account.
    }
    if (mounted && operation == _authOperation) {
      state = const AuthState();
    }
    return deletionDate;
  }

  Future<void> logout() async {
    ++_authOperation;
    try {
      final refreshToken = await _storage.getRefreshToken();
      if (refreshToken != null) {
        await _dio.post('/auth/logout', data: {'refreshToken': refreshToken});
      }
    } catch (_) {
      // Local sign-out must still complete when the API or storage is down.
    } finally {
      try {
        await _storage.clearTokens();
      } catch (_) {
        // Nothing else can safely be done if secure storage is unavailable.
      }
      if (mounted) state = const AuthState();
    }
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final dio = ref.read(dioProvider);
  final storage = ref.read(secureStorageProvider);
  final sessionExpired = ref.watch(sessionExpiredProvider);
  return AuthNotifier(dio, storage, sessionExpired.stream);
});
