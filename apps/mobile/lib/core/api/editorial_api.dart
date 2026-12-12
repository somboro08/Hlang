import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api_config.dart';
import '../api/learning_api.dart';

typedef EditorialAccessToken = Future<String> Function();

class EditorialUnit {
  const EditorialUnit({required this.unit, required this.status});
  final LearningUnit unit;
  final String status;

  factory EditorialUnit.fromJson(Map<String, dynamic> json) => EditorialUnit(
        unit: LearningUnit.fromJson(json),
        status: json['status'] as String? ?? 'draft',
      );
}

class EditorialReviewEvent {
  const EditorialReviewEvent({
    required this.id,
    required this.reviewerId,
    required this.decision,
    required this.note,
    required this.createdAt,
  });
  final String id;
  final String reviewerId;
  final String decision;
  final String note;
  final DateTime createdAt;

  factory EditorialReviewEvent.fromJson(Map<String, dynamic> json) {
    final createdAt = DateTime.tryParse(json['created_at'] as String? ?? '');
    if (createdAt == null) throw const FormatException('Invalid review event date');
    return EditorialReviewEvent(
      id: json['id'] as String,
      reviewerId: json['reviewer_id'] as String,
      decision: json['decision'] as String,
      note: json['note'] as String? ?? '',
      createdAt: createdAt.toLocal(),
    );
  }
}

class EditorialApiException implements Exception {
  const EditorialApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class EditorialApi {
  EditorialApi({
    required EditorialAccessToken accessToken,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _accessToken = accessToken,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final EditorialAccessToken _accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Future<({List<EditorialUnit> units, bool queue})> listUnits() async {
    final decoded = await _request('GET', '/v1/editorial/units');
    final raw = decoded['units'];
    if (raw is! List) throw const EditorialApiException('Liste éditoriale invalide.');
    return (
      units: raw.map((entry) => EditorialUnit.fromJson(
        Map<String, dynamic>.from(entry as Map),
      )).toList(growable: false),
      queue: decoded['queue'] as bool? ?? false,
    );
  }

  Future<EditorialUnit> createDraft({
    required String languageCode,
    required String slug,
    required String type,
    required String title,
    required String summary,
    required String level,
    required int estimatedMinutes,
    required List<LearningSection> sections,
  }) async {
    final decoded = await _request('POST', '/v1/editorial/units', body: {
      'language_code': languageCode,
      'slug': slug,
      'type': type,
      'title': title,
      'summary': summary,
      'level': level,
      'estimated_minutes': estimatedMinutes,
      'sections': sections.map((section) => section.toJson()).toList(),
    });
    return EditorialUnit.fromJson(decoded);
  }

  Future<EditorialUnit> updateDraft({
    required String id,
    required String languageCode,
    String? orthographyId,
    required String slug,
    required String type,
    required String title,
    required String summary,
    required String level,
    required int estimatedMinutes,
    required List<LearningSection> sections,
  }) async {
    final decoded = await _request('PUT', '/v1/editorial/units/$id', body: {
      'language_code': languageCode,
      if (orthographyId != null && orthographyId.isNotEmpty) 'orthography_id': orthographyId,
      'slug': slug,
      'type': type,
      'title': title,
      'summary': summary,
      'level': level,
      'estimated_minutes': estimatedMinutes,
      'sections': sections.map((section) => section.toJson()).toList(),
    });
    return EditorialUnit.fromJson(decoded);
  }

  Future<void> submit(String id) async {
    await _request('POST', '/v1/editorial/units/$id/submit', body: const {});
  }

  Future<void> decide({required String id, required bool approve, String note = ''}) async {
    await _request('POST', '/v1/editorial/units/$id/decision', body: {
      'decision': approve ? 'approve' : 'reject',
      'note': note.trim(),
    });
  }

  Future<List<EditorialReviewEvent>> history(String id) async {
    final decoded = await _request('GET', '/v1/editorial/units/$id/reviews');
    final raw = decoded['reviews'];
    if (raw is! List) throw const EditorialApiException('Historique de révision invalide.');
    return raw.map((entry) => EditorialReviewEvent.fromJson(
      Map<String, dynamic>.from(entry as Map),
    )).toList(growable: false);
  }

  Future<Map<String, dynamic>> _request(String method, String path, {Map<String, Object?>? body}) async {
    final token = await _accessToken();
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    late final http.Response response;
    try {
      final request = http.Request(method, _baseUri.resolve(path))..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(const Duration(seconds: 12));
      response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 12));
    } on Exception {
      throw const EditorialApiException('Impossible de joindre le service éditorial.');
    }
    if (response.statusCode == 401) {
      throw const EditorialApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const EditorialApiException('Ton compte ne possède pas le rôle requis pour cette action.', statusCode: 403);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Le service éditorial a répondu avec le statut ${response.statusCode}.';
      try {
        final payload = jsonDecode(utf8.decode(response.bodyBytes));
        if (payload is Map && payload['error'] is String) {
          message = switch (payload['error']) {
            'draft_not_editable_or_not_owned' || 'draft_not_submittable_or_not_owned' =>
              'Ce brouillon n’est plus modifiable ou ne t’appartient pas.',
            'unit_not_pending_review_or_self_review' =>
              'Cette leçon n’est plus en attente ou tu ne peux pas réviser ton propre contenu.',
            _ => message,
          };
        }
      } on Object {
        message = 'Le service éditorial a répondu avec le statut ${response.statusCode}.';
      }
      throw EditorialApiException(message, statusCode: response.statusCode);
    }
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('Expected object');
      return Map<String, dynamic>.from(decoded);
    } on Object {
      throw const EditorialApiException('Réponse éditoriale invalide.');
    }
  }

  void close() => _client.close();
}
