import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/corpus_api.dart';
import 'package:hlang_mobile/core/api/corpus_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('caches and restores the language catalogue when offline', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = CorpusRepository(
      api: CorpusApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((request) async => http.Response.bytes(
          utf8.encode(jsonEncode([
            {'code': 'fr', 'name': 'Français', 'is_active': true},
            {'code': 'bba', 'name': 'Bariba', 'is_active': true},
          ])),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        )),
      ),
    );
    expect(await repository.listLanguages(), hasLength(2));
    repository.close();

    final offlineRepository = CorpusRepository(
      api: CorpusApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((_) async => http.Response('', 503)),
      ),
    );
    final offline = await offlineRepository.listLanguages();
    expect(offline.map((language) => language.code), ['fr', 'bba']);
    offlineRepository.close();
  });

  test('saves a successful corpus response locally', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = CorpusRepository(
      api: CorpusApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((_) async => http.Response(
              jsonEncode([
                {
                  'id': 'item-1',
                  'language_code': 'fr',
                  'type': 'lexical_entry',
                  'text': 'eau',
                }
              ]),
              200,
            )),
      ),
    );

    final result = await repository.listItems(languageCode: 'fr');
    final preferences = await SharedPreferences.getInstance();
    expect(result.isFromCache, isFalse);
    expect(preferences.getString('hlang.corpus.cache.v1.fr'), contains('eau'));
    repository.close();
  });

  test('uses cached linguistic details when offline', () async {
    SharedPreferences.setMockInitialValues({
      'hlang.corpus.detail.v1.item-1': jsonEncode({
        'id': 'item-1',
        'language_code': 'fr',
        'type': 'lexical_entry',
        'text': 'eau',
        'senses': [
          {'id': 'sense-1', 'definition': 'Liquide transparent'}
        ],
        'translations': [],
        'examples': [],
      }),
    });
    final repository = CorpusRepository(
      api: CorpusApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((_) async => http.Response('', 503)),
      ),
    );

    final detail = await repository.getItem('item-1');
    expect(detail.item.text, 'eau');
    expect(detail.senses.single.definition, 'Liquide transparent');
    repository.close();
  });

  test('does not serve stale detail cache after an authoritative 404', () async {
    SharedPreferences.setMockInitialValues({
      'hlang.corpus.detail.v1.item-1': jsonEncode({
        'id': 'item-1',
        'language_code': 'fr',
        'type': 'lexical_entry',
        'text': 'ancienne entrée',
        'senses': [],
        'translations': [],
        'examples': [],
      }),
    });
    final repository = CorpusRepository(
      api: CorpusApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((_) async => http.Response('', 404)),
      ),
    );

    await expectLater(
      repository.getItem('item-1'),
      throwsA(isA<CorpusApiException>()),
    );
    repository.close();
  });

  test('uses the last successful corpus cache when API is unavailable', () async {
    SharedPreferences.setMockInitialValues({
      'hlang.corpus.cache.v1.fr': jsonEncode([
        {
          'id': 'cached-item',
          'language_code': 'fr',
          'type': 'lexical_entry',
          'text': 'eau',
        }
      ]),
    });
    final repository = CorpusRepository(
      api: CorpusApi(
        baseUrl: 'https://api.hlang.test',
        client: MockClient((_) async => http.Response('', 503)),
      ),
    );

    final result = await repository.listItems(languageCode: 'fr');
    expect(result.isFromCache, isTrue);
    expect(result.items.single.id, 'cached-item');
    repository.close();
  });
}
