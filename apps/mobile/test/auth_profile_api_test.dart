import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/auth/auth_token_store.dart';
import 'package:hlang_mobile/core/auth/profile_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemorySecureStore implements SecureValueStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read({required String key}) async => values[key];
  @override
  Future<void> write({required String key, required String value}) async { values[key] = value; }
  @override
  Future<void> delete({required String key}) async { values.remove(key); }
}

void main() {
  late MemorySecureStore secure;
  late AuthTokenStore tokens;

  setUp(() {
    secure = MemorySecureStore();
    tokens = AuthTokenStore(secureStore: secure);
  });

  Future<void> saveValidToken() => tokens.save(AuthCredentials(
    accessToken: 'access-token',
    refreshToken: 'refresh-token',
    expiresAt: DateTime.utc(2030),
  ));

  test('does not call API without a saved session', () async {
    var called = false;
    final api = AuthProfileApi(
      tokenStore: tokens,
      client: MockClient((_) async { called = true; return http.Response('{}', 200); }),
      baseUrl: 'https://api.example.test',
    );
    expect(() => api.currentProfile(), throwsA(isA<AuthProfileApiException>()));
    await Future<void>.delayed(Duration.zero);
    expect(called, isFalse);
  });

  test('sends bearer access token and parses profile', () async {
    await saveValidToken();
    final api = AuthProfileApi(
      tokenStore: tokens,
      client: MockClient((request) async {
        expect(request.url.path, '/v1/me');
        expect(request.headers['authorization'], 'Bearer access-token');
        return http.Response.bytes(utf8.encode(jsonEncode({
          'id':'00000000-0000-4000-8000-000000000001',
          'display_name':'Hlang User',
          'preferred_locale':'fr',
          'created_at':'2026-12-11T12:00:00Z',
        })), 200, headers:{'content-type':'application/json; charset=utf-8'});
      }),
      baseUrl: 'https://api.example.test',
    );
    final profile = await api.currentProfile(now: DateTime.utc(2026));
    expect(profile.displayName, 'Hlang User');
    expect(profile.preferredLocale, 'fr');
  });

  test('clears invalid credentials after an API 401', () async {
    await saveValidToken();
    final api = AuthProfileApi(
      tokenStore: tokens,
      client: MockClient((_) async => http.Response('{}', 401)),
      baseUrl: 'https://api.example.test',
    );
    await expectLater(api.currentProfile(now: DateTime.utc(2026)), throwsA(isA<AuthProfileApiException>()));
    expect(await tokens.read(), isNull);
  });

  test('does not clear session on forbidden account response', () async {
    await saveValidToken();
    final api = AuthProfileApi(
      tokenStore: tokens,
      client: MockClient((_) async => http.Response('{}', 403)),
      baseUrl: 'https://api.example.test',
    );
    await expectLater(api.currentProfile(now: DateTime.utc(2026)), throwsA(isA<AuthProfileApiException>()));
    expect(await tokens.read(), isNotNull);
  });

  test('rejects locally expired access token without network call', () async {
    await saveValidToken();
    var called = false;
    final api = AuthProfileApi(
      tokenStore: tokens,
      client: MockClient((_) async { called = true; return http.Response('{}', 200); }),
      baseUrl: 'https://api.example.test',
    );
    await expectLater(
      api.currentProfile(now: DateTime.utc(2030)),
      throwsA(isA<AuthProfileApiException>()),
    );
    expect(called, isFalse);
  });
}
