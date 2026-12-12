import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/media_asset_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('creates a signed upload, transfers bytes, then completes verification', () async {
    final calls = <String>[];
    final api = MediaAssetApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.url.path == '/v1/me/media/images') {
          expect(request.headers['authorization'], 'Bearer token');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['rights_confirmed'], isTrue);
          expect(body['allowed_uses'], ['community']);
          return http.Response(
            jsonEncode({
              'asset': {'id': 'asset-1'},
              'upload_url': 'https://storage.hlang.test/signed-upload',
            }),
            201,
          );
        }
        if (request.url.host == 'storage.hlang.test') {
          expect(request.method, 'PUT');
          expect(request.headers['content-type'], 'image/png');
          expect(request.headers.containsKey('authorization'), isFalse);
          expect(request.bodyBytes, Uint8List.fromList([1, 2, 3]));
          return http.Response('', 200);
        }
        if (request.url.path == '/v1/me/media/images/asset-1/complete') {
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer token');
          return http.Response(jsonEncode({'status': 'pending_review'}), 200);
        }
        return http.Response('', 404);
      }),
    );

    final ticket = await api.createUpload(
      oralTraditionId: 'record-1',
      speakerId: 'speaker-1',
      mimeType: 'image/png',
      fileSizeBytes: 3,
      checksumSha256: 'a' * 64,
      rightsEvidence: 'creator_attestation_v1',
    );
    await api.uploadBytes(
      ticket: ticket,
      bytes: Uint8List.fromList([1, 2, 3]),
      mimeType: 'image/png',
    );
    await api.completeUpload(ticket.assetId);

    expect(calls, contains('POST /v1/me/media/images'));
    expect(calls, contains('POST /v1/me/media/images/asset-1/complete'));
    api.close();
  });

  test('rejects non-HTTPS signed upload URLs', () {
    expect(
      () => MediaUploadTicket.fromJson({
        'asset': {'id': 'asset-2'},
        'upload_url': 'http://untrusted.example/upload',
      }),
      throwsFormatException,
    );
  });

  test('rejects signed upload URLs containing user information', () {
    expect(
      () => MediaUploadTicket.fromJson({
        'asset': {'id': 'asset-2'},
        'upload_url': 'https://user:password@storage.example/upload',
      }),
      throwsFormatException,
    );
  });

  test('rejects non-HTTPS image preview URLs', () async {
    final api = MediaAssetApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((_) async =>
          http.Response(jsonEncode({'image_url': 'http://untrusted.example/image'}), 200)),
    );
    await expectLater(api.imageUrl('asset-3'), throwsA(isA<MediaAssetApiException>()));
    api.close();
  });
}
