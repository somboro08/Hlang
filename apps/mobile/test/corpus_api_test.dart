import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/corpus_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads active languages from the API', () async {
    final client = CorpusApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/languages');
        return http.Response.bytes(utf8.encode(jsonEncode([
          {'code': 'fr', 'name': 'Français', 'endonym': 'Français', 'is_active': true},
          {'code': 'bba', 'name': 'Bariba', 'is_active': true},
          {'code': 'xx', 'name': 'Inactive', 'is_active': false},
         ])), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    final languages = await client.listLanguages();
    expect(languages.map((language) => language.code), ['fr', 'bba']);
    expect(languages.last.displayName, 'Bariba');
    client.close();
  });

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

  test('parses linguistic senses, accepted translations and examples', () async {
    final client = CorpusApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/items/item-1');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'id': 'item-1',
            'language_code': 'fr',
            'type': 'lexical_entry',
            'text': 'eau',
            'senses': [
              {
                'id': 'sense-1',
                'definition': 'Liquide transparent',
                'part_of_speech': 'nom',
                'sort_order': 0,
              }
            ],
            'translations': [
              {
                'id': 'translation-1',
                'language_code': 'bba',
                'text': 'forme validée',
                'status': 'accepted',
              }
            ],
            'examples': [
              {
                'id': 'example-1',
                'source_language_code': 'fr',
                'source_text': 'Je bois de l’eau.',
                'context': 'Usage quotidien',
              }
            ],
            'relations': [
              {
                'id': 'relation-1',
                'relation_kind': 'related_to',
                'related_item_id': 'item-2',
                'related_language_code': 'bba',
                'related_text': 'forme associée',
                'direction': 'outgoing',
                'note': 'Contexte partagé',
              }
            ],
            'variants': [
              {
                'id': 'variant-1',
                'form': 'eau (variante)',
                'variant_kind': 'regional',
                'note': 'Variante régionale',
              }
            ],
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final detail = await client.getItem('item-1');
    expect(detail.item.text, 'eau');
    expect(detail.senses.single.definition, 'Liquide transparent');
    expect(detail.translations.single.languageCode, 'bba');
    expect(detail.examples.single.sourceText, 'Je bois de l’eau.');
    expect(detail.relations.single.relatedItemId, 'item-2');
    expect(detail.relations.single.direction, 'outgoing');
    expect(detail.variants.single.form, 'eau (variante)');
    expect(detail.variants.single.variantKind, 'regional');
    client.close();
  });

  test('loads language-scoped corpus categories', () async {
    final client = CorpusApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/categories');
        expect(request.url.queryParameters['language_code'], 'bba');
        return http.Response(
          jsonEncode([
            {'id': 'cat-1', 'slug': 'nature', 'label': 'Nature', 'language_code': 'bba', 'sort_order': 1},
          ]),
          200,
        );
      }),
    );
    final categories = await client.listCategories(languageCode: 'bba');
    expect(categories.single.id, 'cat-1');
    expect(categories.single.label, 'Nature');
    client.close();
  });

  test('sends server-side filters and parses cursor pagination', () async {
    final client = CorpusApi(
      baseUrl: 'https://api.hlang.test',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/items/page');
        expect(request.url.queryParameters['language_code'], 'bba');
        expect(request.url.queryParameters['q'], 'eau');
        expect(request.url.queryParameters['category_id'], 'cat-1');
        expect(request.url.queryParameters['type'], 'proverb');
        expect(request.url.queryParameters['cursor'], 'cursor-2');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'item-2',
                'language_code': 'bba',
                'type': 'proverb',
                'text': 'expression',
                'category_id': 'cat-1',
                'category_label': 'Nature',
              }
            ],
            'next_cursor': 'cursor-3',
            'has_more': true,
          }),
          200,
        );
      }),
    );
    final page = await client.listItemsPage(
      languageCode: 'bba',
      query: 'eau',
      categoryId: 'cat-1',
      type: 'proverb',
      cursor: 'cursor-2',
    );
    expect(page.items.single.text, 'expression');
    expect(page.hasMore, isTrue);
    expect(page.nextCursor, 'cursor-3');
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
