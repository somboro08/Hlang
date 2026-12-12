import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/consent_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads independent consent records and parses timestamps', () async {
    final api = ConsentApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'access-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/me/consents');
        expect(request.headers['authorization'], 'Bearer access-token');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'consents': [
              {
                'purpose': 'research',
                'status': 'granted',
                'consent_text_version': 'hlang-consent-v1',
                'granted_at': '2026-12-12T10:00:00Z',
                'updated_at': '2026-12-12T10:00:00Z',
              }
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final records = await api.list();
    expect(records, hasLength(1));
    expect(records.single.purpose, 'research');
    expect(records.single.isGranted, isTrue);
    expect(records.single.grantedAt, isNotNull);
    api.close();
  });

  test('writes an explicit grant or withdrawal with consent version', () async {
    final api = ConsentApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'access-token',
      client: MockClient((request) async {
        expect(request.method, 'PUT');
        expect(request.url.path, '/v1/me/consents/community_playback');
        expect(request.headers['authorization'], 'Bearer access-token');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['status'], 'withdrawn');
        expect(body['consent_text_version'], 'hlang-consent-v1');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'purpose': 'community_playback',
            'status': 'withdrawn',
            'consent_text_version': 'hlang-consent-v1',
            'withdrawn_at': '2026-12-12T11:00:00Z',
            'updated_at': '2026-12-12T11:00:00Z',
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final record = await api.set(purpose: 'community_playback', granted: false);
    expect(record.isGranted, isFalse);
    expect(record.withdrawnAt, isNotNull);
    api.close();
  });

  test('reports an expired authenticated session clearly', () async {
    final api = ConsentApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'expired-token',
      client: MockClient((_) async => http.Response('', 401)),
    );
    await expectLater(
      api.list(),
      throwsA(isA<ConsentApiException>().having((e) => e.statusCode, 'statusCode', 401)),
    );
    api.close();
  });
}
