import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/auth/auth_token_store.dart';

class MemorySecureStore implements SecureValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String value}) async {
    values[key] = value;
  }

  @override
  Future<void> delete({required String key}) async {
    values.remove(key);
  }
}

void main() {
  group('AuthTokenStore', () {
    late MemorySecureStore secureStore;
    late AuthTokenStore tokenStore;

    setUp(() {
      secureStore = MemorySecureStore();
      tokenStore = AuthTokenStore(secureStore: secureStore);
    });

    test('persists and restores the complete credential set', () async {
      final credentials = AuthCredentials(
        accessToken: 'access-secret',
        refreshToken: 'refresh-secret',
        expiresAt: DateTime.utc(2027, 1, 1),
      );

      await tokenStore.save(credentials);
      final restored = await tokenStore.read();

      expect(restored?.accessToken, credentials.accessToken);
      expect(restored?.refreshToken, credentials.refreshToken);
      expect(restored?.expiresAt, credentials.expiresAt);
      expect(secureStore.values.keys, [AuthTokenStore.storageKey]);
    });

    test('keeps credentials out of any ordinary preference store', () async {
      await tokenStore.save(AuthCredentials(
        accessToken: 'access-secret',
        refreshToken: 'refresh-secret',
        expiresAt: DateTime.utc(2027, 1, 1),
      ));

      expect(secureStore.values, contains('hlang.auth.credentials.v1'));
      expect(secureStore.values.keys, isNot(contains('hlang.explore.v1')));
      expect(secureStore.values.keys, isNot(contains('hlang.contribution.v1')));
    });

    test('stores resumable upload secrets in a separate secure namespace', () async {
      await tokenStore.writeSecureValue(
        'uploads.test.tus.v1',
        '{"url":"https://storage.example/upload/123","token":"ephemeral"}',
      );

      expect(
        await tokenStore.readSecureValue('uploads.test.tus.v1'),
        contains('ephemeral'),
      );
      expect(
        secureStore.values.keys,
        contains('hlang.secure.uploads.test.tus.v1'),
      );
      await tokenStore.deleteSecureValue('uploads.test.tus.v1');
      expect(await tokenStore.readSecureValue('uploads.test.tus.v1'), isNull);
    });

    test('returns null when no credentials exist', () async {
      expect(await tokenStore.read(), isNull);
    });

    test('clears credentials on sign out', () async {
      await tokenStore.save(AuthCredentials(
        accessToken: 'access-secret',
        refreshToken: 'refresh-secret',
        expiresAt: DateTime.utc(2027, 1, 1),
      ));

      await tokenStore.clear();

      expect(await tokenStore.read(), isNull);
    });

    test('fails closed and removes malformed stored credentials', () async {
      secureStore.values[AuthTokenStore.storageKey] = '{not-json';

      expect(await tokenStore.read(), isNull);
      expect(secureStore.values, isEmpty);
    });

    test('detects expiry with a clock-skew safety window', () {
      final credentials = AuthCredentials(
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.utc(2026, 12, 11, 12),
      );

      expect(
        credentials.isAccessTokenExpired(
          now: DateTime.utc(2026, 12, 11, 11, 59, 20),
        ),
        isFalse,
      );
      expect(
        credentials.isAccessTokenExpired(
          now: DateTime.utc(2026, 12, 11, 11, 59, 40),
        ),
        isTrue,
      );
    });
  });
}
