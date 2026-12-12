import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/auth/auth_token_store.dart';
import 'package:hlang_mobile/core/auth/supabase_auth_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

Map<String, Object> session({
  String access = 'access-token',
  String refresh = 'refresh-token',
  int expiresIn = 3600,
}) =>
    {
      'access_token': access,
      'refresh_token': refresh,
      'expires_in': expiresIn,
      'token_type': 'bearer',
    };

void main() {
  group('SupabaseAuthApi', () {
    late MemorySecureStore secureStore;
    late AuthTokenStore tokenStore;

    setUp(() {
      secureStore = MemorySecureStore();
      tokenStore = AuthTokenStore(secureStore: secureStore);
    });

    test('signs in and persists the complete session securely', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/auth/v1/token');
        expect(request.url.queryParameters['grant_type'], 'password');
        expect(request.headers['apikey'], 'publishable-test-key');
        expect(jsonDecode(request.body), {
          'email': 'person@example.com',
          'password': 'strong-password',
        });
        return http.Response(jsonEncode(session()), 200);
      });
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: client,
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      await api.signInWithPassword(
        email: ' person@example.com ',
        password: 'strong-password',
      );

      final stored = await tokenStore.read();
      expect(stored?.accessToken, 'access-token');
      expect(stored?.refreshToken, 'refresh-token');
      expect(secureStore.values.keys, [AuthTokenStore.storageKey]);
    });

    test('requires email confirmation when sign-up returns no session', () async {
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((_) async => http.Response(
              jsonEncode({'id': 'user-id', 'email': 'person@example.com'}),
              200,
            )),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      final result = await api.signUpWithPassword(
        email: 'person@example.com',
        password: 'strong-password',
      );

      expect(result.sessionCreated, isFalse);
      expect(result.emailConfirmationRequired, isTrue);
      expect(await tokenStore.read(), isNull);
    });

    test('refreshes an expired session and rotates both tokens', () async {
      await tokenStore.save(AuthCredentials(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
        expiresAt: DateTime.utc(2020),
      ));
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((request) async {
          expect(request.url.queryParameters['grant_type'], 'refresh_token');
          expect(jsonDecode(request.body), {'refresh_token': 'old-refresh'});
          return http.Response(jsonEncode(session(
            access: 'new-access',
            refresh: 'new-refresh',
          )), 200);
        }),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      expect(
        await api.requireAccessToken(now: DateTime.utc(2026)),
        'new-access',
      );
      final saved = await tokenStore.read();
      expect(saved?.refreshToken, 'new-refresh');
      expect(saved?.accessToken, 'new-access');
    });

    test('keeps refresh token on transient network errors', () async {
      await tokenStore.save(AuthCredentials(
        accessToken: 'expired-access',
        refreshToken: 'still-valid-refresh',
        expiresAt: DateTime.utc(2020),
      ));
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((_) async => http.Response('unavailable', 503)),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      await expectLater(
        api.requireAccessToken(now: DateTime.utc(2026)),
        throwsA(isA<SupabaseAuthException>()),
      );
      expect((await tokenStore.read())?.refreshToken, 'still-valid-refresh');
    });

    test('clears local credentials after server rejects refresh token', () async {
      await tokenStore.save(AuthCredentials(
        accessToken: 'expired-access',
        refreshToken: 'revoked-refresh',
        expiresAt: DateTime.utc(2020),
      ));
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((_) async => http.Response(
              jsonEncode({'msg': 'Invalid Refresh Token: Already Used'}),
              400,
            )),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      await expectLater(
        api.requireAccessToken(now: DateTime.utc(2026)),
        throwsA(isA<SupabaseAuthException>()),
      );
      expect(await tokenStore.read(), isNull);
    });

    test('always clears local credentials on sign out when offline', () async {
      await tokenStore.save(AuthCredentials(
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.utc(2027),
      ));
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((_) async => throw Exception('offline')),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      expect(await api.signOut(), isFalse);
      expect(await tokenStore.read(), isNull);
    });

    test('rejects missing publishable key before making a request', () async {
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((_) async => fail('No request expected')),
        projectUrl: 'https://example.supabase.co',
        publishableKey: '',
      );

      await expectLater(
        api.signInWithPassword(email: 'person@example.com', password: 'strong-password'),
        throwsA(isA<SupabaseAuthException>()),
      );
    });

    test('validates inputs before network access', () async {
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((_) async => fail('No request expected')),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      await expectLater(
        api.signInWithPassword(email: 'bad-email', password: 'short'),
        throwsA(isA<SupabaseAuthException>()),
      );
    });

    test('performs a fresh password grant for sensitive account actions', () async {
      var calls = 0;
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((request) async {
          calls++;
          if (calls == 1) {
            expect(request.method, 'GET');
            expect(request.url.path, '/auth/v1/user');
            return http.Response(jsonEncode({'email': 'person@example.com'}), 200);
          }
          expect(request.method, 'POST');
          expect(request.url.path, '/auth/v1/token');
          expect(request.url.queryParameters['grant_type'], 'password');
          return http.Response(jsonEncode(session(access: 'fresh-access')), 200);
        }),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );
      await tokenStore.save(AuthCredentials(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      ));
      await api.reauthenticateWithPassword(password: 'strong-password');
      expect(calls, 2);
      expect((await tokenStore.read())?.accessToken, 'fresh-access');
    });

    test('requests password recovery through the Go API without exposing account existence', () async {
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((request) async {
          expect(request.url.path, '/v1/auth/password-reset');
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {'email': 'person@example.com'});
          return http.Response(jsonEncode({
            'message': 'If an account exists for this address, a recovery code will be sent.',
          }), 202);
        }),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      await api.requestPasswordReset(email: ' person@example.com ');
    });

    test('verifies recovery OTP then updates password and stores the new session', () async {
      var calls = 0;
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((request) async {
          calls++;
          if (calls == 1) {
            expect(request.url.path, '/auth/v1/verify');
            expect(jsonDecode(request.body), {
              'type': 'recovery',
              'email': 'person@example.com',
              'token': '123456',
            });
            return http.Response(jsonEncode(session()), 200);
          }
          expect(request.url.path, '/auth/v1/user');
          expect(request.method, 'PUT');
          expect(request.headers['authorization'], 'Bearer access-token');
          expect(jsonDecode(request.body), {'password': 'new-strong-password'});
          return http.Response(jsonEncode({'id': 'user-id'}), 200);
        }),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );

      await api.resetPasswordWithOtp(
        email: 'person@example.com',
        token: '123456',
        newPassword: 'new-strong-password',
      );

      expect(calls, 2);
      expect((await tokenStore.read())?.accessToken, 'access-token');
    });

    test('rejects malformed recovery OTP before network access', () async {
      final api = SupabaseAuthApi(
        tokenStore: tokenStore,
        client: MockClient((_) async => fail('No request expected')),
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'publishable-test-key',
      );
      await expectLater(
        api.resetPasswordWithOtp(
          email: 'person@example.com',
          token: 'not-a-code',
          newPassword: 'new-strong-password',
        ),
        throwsA(isA<SupabaseAuthException>()),
      );
    });
  });
}
