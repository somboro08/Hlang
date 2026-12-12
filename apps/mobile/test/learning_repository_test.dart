import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/learning_api.dart';
import 'package:hlang_mobile/core/api/learning_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('keeps published learning units available after a network failure', () async {
    SharedPreferences.setMockInitialValues({});
    final online = LearningRepository(
      api: LearningApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((request) async {
          expect(request.url.path, '/v1/learning/units');
          return http.Response.bytes(
            utf8.encode(jsonEncode([
              {
                'id': 'unit-1',
                'language_code': 'bba',
                'slug': 'intro',
                'type': 'grammar',
                'title': 'Introduction',
                'summary': 'Leçon validée',
                'level': 'beginner',
                'estimated_minutes': 5,
                'version': 1,
                'sections': [
                  {'title': 'Repères', 'body': 'Contenu publié'}
                ],
              }
            ])),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
    );
    final first = await online.listUnits(languageCode: 'bba', type: 'grammar');
    expect(first.single.title, 'Introduction');
    online.close();

    final offline = LearningRepository(
      api: LearningApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((_) async => throw http.ClientException('offline')),
      ),
    );
    final cached = await offline.listUnits(languageCode: 'bba', type: 'grammar');
    expect(cached.single.sections.single.body, 'Contenu publié');
    offline.close();
  });

  test('does not serve stale lesson content after an authoritative 404', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = LearningRepository(
      api: LearningApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((_) async => http.Response('not found', 404)),
      ),
    );
    await expectLater(
      repository.getUnit(languageCode: 'bba', slug: 'missing'),
      throwsA(isA<LearningApiException>()),
    );
    repository.close();
  });
}
