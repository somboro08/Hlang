import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/review_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads reviewer oral queue with bearer authentication', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/review/oral-traditions');
        expect(request.headers['authorization'], 'Bearer reviewer-token');
        return http.Response(jsonEncode({'records': []}), 200);
      }),
    );
    expect(await api.oralQueue(), isEmpty);
    api.close();
  });

  test('explains role denial when a contributor opens moderation', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'contributor-token',
      client: MockClient((_) async => http.Response('{"error":"editorial_permission_required"}', 403)),
    );
    await expectLater(
      api.oralQueue(),
      throwsA(isA<ReviewApiException>().having((e) => e.statusCode, 'statusCode', 403)),
    );
    api.close();
  });

  test('sends moderation decision and note', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/oral-traditions/record-1/decision');
        expect(jsonDecode(request.body), {'decision': 'reject', 'note': 'Traduction à revoir'});
        return http.Response(jsonEncode({'status': 'decision_recorded'}), 200);
      }),
    );
    await api.decideOral('record-1', approve: false, note: 'Traduction à revoir');
    api.close();
  });

  test('rejects non-HTTPS reviewer image preview URLs', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((_) async =>
          http.Response(jsonEncode({'image_url': 'http://untrusted.example/image'}), 200)),
    );
    await expectLater(
      api.reviewImageUrl('asset-1'),
      throwsA(isA<ReviewApiException>()),
    );
    api.close();
  });
}
