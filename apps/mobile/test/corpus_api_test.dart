import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/corpus_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('parses a corpus item returned by the API', () async {
    final client = CorpusApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/items');
        expect(request.url.queryParameters['language_code'], 'fr');
        return http.Response(
          jsonEncode([
            {
              'id': 'item-1',
              'language_code': 'fr',
              'type': 'lexical_entry',
              'text': 'eau',
              'category_label': 'Nature',
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final items = await client.listItems(languageCode: 'fr');
    expect(items, hasLength(1));
    expect(items.single.text, 'eau');
    expect(items.single.categoryLabel, 'Nature');
    client.close();
  });

  test('surfaces non-success HTTP responses', () async {
    final client = CorpusApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((_) async => http.Response('', 503)),
    );

    await expectLater(
      client.listItems(languageCode: 'fr'),
      throwsA(isA<CorpusApiException>()),
    );
    client.close();
  });
}
