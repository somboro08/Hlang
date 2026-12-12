import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/learning_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads published language learning units with filters', () async {
    final api = LearningApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/learning/units');
        expect(request.url.queryParameters['language_code'], 'bba');
        expect(request.url.queryParameters['type'], 'grammar');
        expect(request.url.queryParameters['level'], 'beginner');
        return http.Response.bytes(utf8.encode(jsonEncode([
          {
            'id': 'unit-1',
            'language_code': 'bba',
            'slug': 'sentence-basics',
            'type': 'grammar',
            'title': 'Construire une phrase',
            'summary': 'Introduction',
            'level': 'beginner',
            'estimated_minutes': 8,
            'version': 1,
            'sections': [
              {'title': 'Repères', 'body': 'Contenu validé.', 'examples': ['Exemple approuvé']}
            ],
          }
        ])), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    final units = await api.listUnits(languageCode: 'bba', type: 'grammar', level: 'beginner');
    expect(units.single.slug, 'sentence-basics');
    expect(units.single.sections.single.body, 'Contenu validé.');
    expect(units.single.sections.single.examples, ['Exemple approuvé']);
    api.close();
  });

  test('loads a published orthography reference without inventing characters', () async {
    final api = LearningApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/learning/reference');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'orthography': {'id': 'orth-1', 'name': 'Référentiel validé', 'version': '1.0'},
            'graphemes': [
              {'id': 'g-1', 'grapheme': 'X', 'phoneme': 'phonème validé', 'sort_order': 1}
            ],
            'rules': [
              {'id': 'r-1', 'slug': 'rule-1', 'title': 'Règle validée', 'explanation': 'Description.', 'examples': ['Exemple'], 'sort_order': 1}
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final reference = await api.getReference(languageCode: 'bba');
    expect(reference.orthography?.version, '1.0');
    expect(reference.graphemes.single.grapheme, 'X');
    expect(reference.rules.single.examples, ['Exemple']);
    api.close();
  });

  test('surfaces server errors from the learning API', () async {
    final api = LearningApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((_) async => http.Response('', 503)),
    );
    await expectLater(
      api.listUnits(languageCode: 'bba'),
      throwsA(isA<LearningApiException>()),
    );
    api.close();
  });
}
