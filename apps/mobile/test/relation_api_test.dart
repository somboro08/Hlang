import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/relation_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('creates a relation proposal with bearer authentication', () async {
    final api = RelationApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'member-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/relations/proposals');
        expect(request.headers['authorization'], 'Bearer member-token');
        expect(jsonDecode(request.body), {
          'from_item_id': 'item-a',
          'to_item_id': 'item-b',
          'relation_kind': 'synonym_of',
          'note': 'Même sens dans ce contexte',
        });
        return http.Response(jsonEncode({'id': 'proposal-1', 'status': 'pending'}), 201);
      }),
    );
    await api.createProposal(
      fromItemId: 'item-a',
      toItemId: 'item-b',
      relationKind: 'synonym_of',
      note: 'Même sens dans ce contexte',
    );
    api.close();
  });

  test('parses personal proposal history', () async {
    final api = RelationApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'member-token',
      client: MockClient((_) async => http.Response(jsonEncode({
        'proposals': [{
          'id': 'proposal-1',
          'from_item_id': 'item-a',
          'from_text': 'a',
          'to_item_id': 'item-b',
          'to_text': 'b',
          'language_code': 'bba',
          'relation_kind': 'related_to',
          'status': 'pending',
          'created_at': '2026-12-12T12:00:00Z',
        }],
      }), 200)),
    );
    final proposals = await api.myProposals();
    expect(proposals, hasLength(1));
    expect(proposals.single.status, 'pending');
    expect(proposals.single.relationKind, 'related_to');
    api.close();
  });

  test('sends relation review decisions and notes', () async {
    final api = RelationApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/review/relations/proposal-1/decision');
        expect(jsonDecode(request.body), {'decision': 'reject', 'note': 'Relation incorrecte'});
        return http.Response(jsonEncode({'status': 'rejected'}), 200);
      }),
    );
    await api.decide('proposal-1', approve: false, note: 'Relation incorrecte');
    api.close();
  });

  test('reports role denial for reviewer queue', () async {
    final api = RelationApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'member-token',
      client: MockClient((_) async => http.Response('{"error":"forbidden"}', 403)),
    );
    await expectLater(
      api.reviewQueue(),
      throwsA(isA<RelationApiException>().having((error) => error.statusCode, 'statusCode', 403)),
    );
    api.close();
  });
}
