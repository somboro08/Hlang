import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/api/review_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('loads reviewer oral queue with bearer authentication', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/review/oral-traditions');
        expect(request.headers['authorization'], 'Bearer reviewer-token');
        return http.Response(jsonEncode({'records': []}), 200);
      }),
    );
    expect(await api.oralQueue(), isEmpty);
    api.close();
  });

  test('explains role denial when a contributor opens moderation', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'contributor-token',
      client: MockClient((_) async => http.Response('{"error":"editorial_permission_required"}', 403)),
    );
    await expectLater(
      api.oralQueue(),
      throwsA(isA<ReviewApiException>().having((e) => e.statusCode, 'statusCode', 403)),
    );
    api.close();
  });

  test('sends moderation decision and note', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/oral-traditions/record-1/decision');
        expect(jsonDecode(request.body), {'decision': 'reject', 'note': 'Traduction à revoir'});
        return http.Response(jsonEncode({'status': 'decision_recorded'}), 200);
      }),
    );
    await api.decideOral('record-1', approve: false, note: 'Traduction à revoir');
    api.close();
  });

  test('rejects non-HTTPS reviewer image preview URLs', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((_) async =>
          http.Response(jsonEncode({'image_url': 'http://untrusted.example/image'}), 200)),
    );
    await expectLater(
      api.reviewImageUrl('asset-1'),
      throwsA(isA<ReviewApiException>()),
    );
    api.close();
  });

  test('loads audio review tasks and maps their fields', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((request) async {
        expect(request.url.path, '/v1/reviews');
        expect(request.url.queryParameters['limit'], '30');
        return http.Response(jsonEncode({
          'tasks': [
            {
              'id': 'task-1',
              'target_type': 'audio',
              'target_id': 'audio-1',
              'text': 'Bonjour',
              'source_text': 'Bariba',
              'proposed_text': 'Bonjour',
              'required_votes': 2,
              'created_at': '2026-12-13T00:00:00Z'
            },
            {
              'id': 'task-2',
              'target_type': 'translation',
              'target_id': 'translation-1',
              'text': 'Salut'
            }
          ]
        }), 200);
      }),
    );
    final tasks = await api.audioQueue();
    expect(tasks, hasLength(1));
    expect(tasks.single.id, 'task-1');
    expect(tasks.single.sourceText, 'Bariba');
    expect(tasks.single.requiredVotes, 2);
    api.close();
  });

  test('rejects non-HTTPS audio review URLs', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((_) async =>
          http.Response(jsonEncode({'audio_url': 'http://untrusted.example/audio'}), 200)),
    );
    await expectLater(api.reviewAudioUrl('task-1'), throwsA(isA<ReviewApiException>()));
    api.close();
  });

  test('submits audio review votes with a comment', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/reviews/task-1/votes');
        expect(jsonDecode(request.body), {
          'decision': 'needs_revision',
          'comment': 'Réécouter la prononciation.'
        });
        return http.Response(jsonEncode({'task_status': 'in_progress'}), 200);
      }),
    );
    await api.submitAudioVote(
      'task-1',
      decision: 'needs_revision',
      comment: 'Réécouter la prononciation.',
    );
    api.close();
  });

  test('requires a comment when asking for audio revision', () async {
    final api = ReviewApi(
      baseUrl: 'https://api.hlang.test',
      accessToken: () async => 'reviewer-token',
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    await expectLater(
      api.submitAudioVote('task-1', decision: 'needs_revision'),
      throwsA(isA<ReviewApiException>()),
    );
    api.close();
  });

}
