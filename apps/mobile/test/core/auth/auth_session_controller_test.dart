import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hlang_mobile/core/auth/auth_session_controller.dart';
import 'package:hlang_mobile/core/auth/auth_token_store.dart';
import 'package:hlang_mobile/core/auth/profile_api.dart';
import 'package:hlang_mobile/core/auth/supabase_auth_api.dart';

class _MemorySecureStore implements SecureValueStore {
  String? value;

  @override
  Future<String?> read({required String key}) async => value;

  @override
  Future<void> write({required String key, required String value}) async {
    this.value = value;
  }

  @override
  Future<void> delete({required String key}) async {
    value = null;
  }
}

AuthCredentials _validCredentials() => AuthCredentials(
      accessToken: 'test-access-token',
      refreshToken: 'test-refresh-token',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );

void main() {
  group('AuthSessionController', () {
    test('keeps a valid local session when the Go API is temporarily offline',
        () async {
      final secureStore = _MemorySecureStore();
      final tokenStore = AuthTokenStore(secureStore: secureStore);
      await tokenStore.save(_validCredentials());

      final authApi = SupabaseAuthApi(
        tokenStore: tokenStore,
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'test-key',
        client: MockClient((_) async => http.Response('', 204)),
      );
      final profileApi = AuthProfileApi(
        tokenStore: tokenStore,
        baseUrl: 'https://api.example.test',
        client: MockClient((_) async => http.Response(
              jsonEncode({'error': 'temporarily unavailable'}),
              503,
            )),
      );
      final controller = AuthSessionController(
        authApi: authApi,
        profileApi: profileApi,
        tokenStore: tokenStore,
      );

      await controller.restore();

      expect(controller.status, AuthSessionStatus.signedIn);
      expect(controller.isSignedIn, isTrue);
      expect(controller.profile, isNull);
      expect(controller.message, isNotNull);
      expect(await tokenStore.read(), isNotNull);

      controller.dispose();
    });

    test('restores as signed out when secure storage has no credentials',
        () async {
      final tokenStore = AuthTokenStore(secureStore: _MemorySecureStore());
      final authApi = SupabaseAuthApi(
        tokenStore: tokenStore,
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'test-key',
        client: MockClient((_) async {
          fail('Auth network must not be called without credentials');
          return http.Response('', 500);
        }),
      );
      final profileApi = AuthProfileApi(
        tokenStore: tokenStore,
        baseUrl: 'https://api.example.test',
        client: MockClient((_) async {
          fail('Profile API must not be called without credentials');
          return http.Response('', 500);
        }),
      );
      final controller = AuthSessionController(
        authApi: authApi,
        profileApi: profileApi,
        tokenStore: tokenStore,
      );

      await controller.restore();

      expect(controller.status, AuthSessionStatus.signedOut);
      expect(controller.profile, isNull);
      expect(controller.isBusy, isFalse);

      controller.dispose();
    });

    test('clears local credentials on sign out even when Supabase is offline',
        () async {
      final tokenStore = AuthTokenStore(secureStore: _MemorySecureStore());
      await tokenStore.save(_validCredentials());
      final authApi = SupabaseAuthApi(
        tokenStore: tokenStore,
        projectUrl: 'https://example.supabase.co',
        publishableKey: 'test-key',
        client: MockClient((_) async {
          throw http.ClientException('offline');
        }),
      );
      final profileApi = AuthProfileApi(
        tokenStore: tokenStore,
        baseUrl: 'https://api.example.test',
        client: MockClient((_) async => http.Response('', 503)),
      );
      final controller = AuthSessionController(
        authApi: authApi,
        profileApi: profileApi,
        tokenStore: tokenStore,
      );

      await controller.signOut();

      expect(controller.status, AuthSessionStatus.signedOut);
      expect(controller.profile, isNull);
      expect(await tokenStore.read(), isNull);
      expect(controller.isBusy, isFalse);

      controller.dispose();
    });
  });
}
