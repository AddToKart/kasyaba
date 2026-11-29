import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/api/api_client.dart';
import 'package:kasyaba/core/storage/secure_storage_service.dart';

import '../widget/support/qa_harness.dart';

/// Secure storage on a phone takes a moment, so several requests can be waiting
/// on the same token refresh.
class _SlowStorage extends QaFakeSecureStorage {
  _SlowStorage() : super(authenticated: false);

  @override
  Future<String?> getRefreshToken() async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    return null;
  }
}

final _client = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(baseUrl: 'https://qa.kasyaba.test/api/v1'));
  dio.httpClientAdapter = QaFakeHttpClientAdapter(
    responder: (_) =>
        const QaHttpResponse(statusCode: 401, payload: {'error': {}}),
  );
  dio.interceptors.add(AuthInterceptor(ref, dio, () {}));
  return dio;
});

void main() {
  test(
    'every waiting request fails when the session cannot be renewed',
    () async {
      final uncaught = <Object>[];
      final statuses = <int?>[];
      final finished = Completer<void>();

      runZonedGuarded(() async {
        final container = ProviderContainer(
          overrides: [secureStorageProvider.overrideWithValue(_SlowStorage())],
        );
        final dio = container.read(_client);
        await Future.wait([
          for (var i = 0; i < 3; i++)
            dio
                .get<void>('/accounts')
                .then<void>(
                  (_) => statuses.add(200),
                  onError: (Object e) =>
                      statuses.add((e as DioException).response?.statusCode),
                ),
        ]).timeout(const Duration(seconds: 3), onTimeout: () => <void>[]);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        container.dispose();
        finished.complete();
      }, (error, _) => uncaught.add(error));

      await finished.future;
      expect(statuses, [
        401,
        401,
        401,
      ], reason: 'no request may be left hanging');
      expect(uncaught, isEmpty);
    },
  );
}
