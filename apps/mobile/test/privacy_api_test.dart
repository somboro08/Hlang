import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/privacy_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads privacy request history', () async {
    final api = PrivacyApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/me/privacy-requests');
        return http.Response(
          jsonEncode({
            'requests': [
              {
                'id': 'request-1',
                'request_type': 'deletion',
                'status': 'requested',
                'requested_at': '2026-12-12T10:00:00Z',
              }
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final requests = await api.listRequests();
    expect(requests, hasLength(1));
    expect(requests.single.requestType, 'deletion');
    expect(requests.single.status, 'requested');
    api.close();
  });

  test('creates a deletion request without deleting the account client-side', () async {
    final api = PrivacyApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/me/privacy-requests');
        expect(jsonDecode(request.body), {'request_type': 'deletion'});
        return http.Response(
          jsonEncode({
            'id': 'request-2',
            'request_type': 'deletion',
            'status': 'requested',
            'requested_at': '2026-12-12T11:00:00Z',
          }),
          202,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final request = await api.createRequest('deletion');
    expect(request.status, 'requested');
    api.close();
  });

  test('rejects duplicate open requests with a useful conflict', () async {
    final api = PrivacyApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((_) async => http.Response('', 409)),
    );
    await expectLater(
      api.createRequest('export'),
      throwsA(isA<PrivacyApiException>().having((e) => e.statusCode, 'statusCode', 409)),
    );
    api.close();
  });

  test('confirms deletion only through the dedicated endpoint', () async {
    const requestId = '550e8400-e29b-41d4-a716-446655440000';
    final api = PrivacyApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'fresh-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/me/privacy-requests/$requestId/confirm-deletion');
        expect(request.headers['authorization'], 'Bearer fresh-token');
        expect(jsonDecode(request.body), {'confirmation': 'SUPPRIMER'});
        return http.Response(
          jsonEncode({
            'id': requestId,
            'request_type': 'deletion',
            'status': 'processing',
            'requested_at': '2026-12-13T00:00:00Z',
          }),
          202,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final result = await api.confirmDeletion(requestId);
    expect(result.status, 'processing');
    api.close();
  });


  test('downloads the authenticated original media archive', () async {
    final api = PrivacyApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'archive-token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/me/export/archive');
        expect(request.headers['authorization'], 'Bearer archive-token');
        expect(request.headers['accept'], 'application/zip');
        return http.Response.bytes(
          [0x50, 0x4b, 0x03, 0x04],
          200,
          headers: {'content-type': 'application/zip'},
        );
      }),
    );
    final archive = await api.exportMyMediaArchive();
    expect(archive, [0x50, 0x4b, 0x03, 0x04]);
    api.close();
  });

  test('fetches the authenticated personal data export', () async {
    final api = PrivacyApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/me/export');
        return http.Response(
          jsonEncode({'format': 'hlang-user-export-v1', 'translations': []}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final export = await api.exportMyData();
    expect(export['format'], 'hlang-user-export-v1');
    api.close();
  });
}
