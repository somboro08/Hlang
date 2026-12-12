import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/oral_tradition_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads the authenticated speaker profile', () async {
    final api = OralTraditionApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/me/speaker-profile');
        expect(request.headers['authorization'], 'Bearer token');
        return http.Response(
          jsonEncode({'id': '123e4567-e89b-42d3-a456-426614174000', 'display_name': 'Locuteur'}),
          200,
        );
      }),
    );
    final speaker = await api.speakerProfile();
    expect(speaker.id, '123e4567-e89b-42d3-a456-426614174000');
    api.close();
  });

  test('creates a proverb with speaker ownership and anonymity', () async {
    final api = OralTraditionApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/me/oral-traditions');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['record_type'], 'proverb');
        expect(body['speaker_id'], '123e4567-e89b-42d3-a456-426614174000');
        expect(body['attribution_mode'], 'anonymous');
        return http.Response(
          jsonEncode({
            'id': '223e4567-e89b-42d3-a456-426614174000',
            'language_code': 'bba',
            'record_type': 'proverb',
            'title': 'Contribution',
            'original_text': 'Texte saisi par le contributeur',
            'attribution_mode': 'anonymous',
            'visibility': 'private',
            'publication_status': 'draft',
          }),
          201,
        );
      }),
    );
    final record = await api.create(
      languageCode: 'bba',
      recordType: 'proverb',
      title: 'Contribution',
      originalText: 'Texte saisi par le contributeur',
      speakerId: '123e4567-e89b-42d3-a456-426614174000',
    );
    expect(record.publicationStatus, 'draft');
    api.close();
  });

  test('lists only published public records from the public endpoint', () async {
    final api = OralTraditionApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'token',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/oral-traditions');
        expect(request.url.queryParameters['language_code'], 'bba');
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response(jsonEncode({'records': []}), 200);
      }),
    );
    expect(await api.listPublic(), isEmpty);
    api.close();
  });
}
