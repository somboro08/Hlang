import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:hlang_mobile/core/api/audio_contribution_api.dart';
import 'package:hlang_mobile/core/auth/auth_token_store.dart';
import 'package:hlang_mobile/core/audio/audio_capture_service.dart';

class MemorySecureStore implements SecureValueStore {
  String? value;
  @override
  Future<String?> read({required String key}) async => value;
  @override
  Future<void> write({required String key, required String value}) async { this.value = value; }
  @override
  Future<void> delete({required String key}) async { value = null; }
}

Uint8List wav500ms() {
  const dataSize = 16000;
  final bytes = Uint8List(44 + dataSize);
  final data = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, 'RIFF'.codeUnits);
  data.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setRange(8, 12, 'WAVE'.codeUnits);
  bytes.setRange(12, 16, 'fmt '.codeUnits);
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 16000, Endian.little);
  data.setUint32(28, 32000, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, 'data'.codeUnits);
  data.setUint32(40, dataSize, Endian.little);
  return bytes;
}

void main() {
  test('uploads a validated recording with the authenticated token', () async {
    final directory = await Directory.systemTemp.createTemp('hlang-audio-api');
    final file = File('${directory.path}/sample.wav');
    final wav = wav500ms();
    await file.writeAsBytes(wav);
    final secure = MemorySecureStore();
    final tokenStore = AuthTokenStore(secureStore: secure);
    await tokenStore.save(AuthCredentials(
      accessToken: 'user-access-token',
      refreshToken: 'refresh-token',
      expiresAt: DateTime.utc(2035),
    ));
    var sent = false;
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/audio');
      expect(request.headers['Authorization'], 'Bearer user-access-token');
      expect(request.headers['content-type'], startsWith('multipart/form-data;'));
      final body = String.fromCharCodes(request.bodyBytes);
      expect(body, contains('name="item_id"'));
      expect(body, contains('00000000-0000-4000-8000-000000000001'));
      expect(body, contains('hlang_recording.wav'));
      sent = true;
      return http.Response(
        '{"id":"00000000-0000-4000-8000-000000000002","review_task_id":"00000000-0000-4000-8000-000000000003","status":"under_review","created_at":"2026-12-12T00:00:00Z"}',
        201,
        headers: {'content-type':'application/json'},
      );
    });
    final api = AudioContributionApi(tokenStore: tokenStore, client: client, baseUrl: 'https://api.example');
    final result = await api.upload(
      recording: AudioRecordingResult(
        path: file.path,
        durationMs: 500,
        sizeBytes: wav.length,
        checksumSha256: 'a' * 64,
        sampleRateHz: 16000,
        channels: 1,
      ),
      itemId: '00000000-0000-4000-8000-000000000001',
    );
    expect(sent, isTrue);
    expect(result.status, 'under_review');
    expect(result.reviewTaskId, '00000000-0000-4000-8000-000000000003');
    api.close();
    await directory.delete(recursive: true);
  });

  test('requires exactly one target before sending', () async {
    final tokenStore = AuthTokenStore(secureStore: MemorySecureStore());
    final api = AudioContributionApi(tokenStore: tokenStore, client: MockClient((_) async => http.Response('', 500)));
    final file = File('unused.wav');
    expect(
      () => api.upload(
        recording: AudioRecordingResult(path:file.path,durationMs:500,sizeBytes:44,checksumSha256:'a'*64,sampleRateHz:16000,channels:1),
      ),
      throwsA(isA<AudioContributionApiException>()),
    );
    api.close();
  });
}
