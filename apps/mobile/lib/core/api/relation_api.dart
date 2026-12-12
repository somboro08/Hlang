import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

typedef RelationAccessToken = Future<String> Function();

class RelationProposal {
  const RelationProposal({
    required this.id,
    required this.fromItemId,
    required this.fromText,
    required this.toItemId,
    required this.toText,
    required this.languageCode,
    required this.relationKind,
    required this.status,
    required this.createdAt,
    this.note,
    this.reviewNote,
  });

  final String id;
  final String fromItemId;
  final String fromText;
  final String toItemId;
  final String toText;
  final String languageCode;
  final String relationKind;
  final String status;
  final DateTime createdAt;
  final String? note;
  final String? reviewNote;

  factory RelationProposal.fromJson(Map<String, dynamic> json) => RelationProposal(
        id: json['id'] as String? ?? '',
        fromItemId: json['from_item_id'] as String? ?? '',
        fromText: json['from_text'] as String? ?? '',
        toItemId: json['to_item_id'] as String? ?? '',
        toText: json['to_text'] as String? ?? '',
        languageCode: json['language_code'] as String? ?? '',
        relationKind: json['relation_kind'] as String? ?? '',
        status: json['status'] as String? ?? '',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal() ??
            DateTime.fromMillisecondsSinceEpoch(0),
        note: json['note'] as String?,
        reviewNote: json['review_note'] as String?,
      );
}

class RelationApiException implements Exception {
  const RelationApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class RelationApi {
  RelationApi({
    required RelationAccessToken accessToken,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _accessToken = accessToken,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final RelationAccessToken _accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Future<void> createProposal({
    required String fromItemId,
    required String toItemId,
    required String relationKind,
    String note = '',
  }) async {
    await _request('POST', '/v1/relations/proposals', body: {
      'from_item_id': fromItemId,
      'to_item_id': toItemId,
      'relation_kind': relationKind,
      'note': note.trim(),
    });
  }

  Future<List<RelationProposal>> myProposals() async {
    final payload = await _request('GET', '/v1/me/relations/proposals');
    final raw = payload['proposals'];
    if (raw is! List) throw const RelationApiException('Historique des propositions invalide.');
    return raw
        .map((item) => RelationProposal.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<List<RelationProposal>> reviewQueue() async {
    final payload = await _request('GET', '/v1/review/relations');
    final raw = payload['proposals'];
    if (raw is! List) throw const RelationApiException('File de relations invalide.');
    return raw
        .map((item) => RelationProposal.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<void> decide(String proposalId, {required bool approve, String note = ''}) async {
    await _request(
      'POST',
      '/v1/review/relations/${Uri.encodeComponent(proposalId)}/decision',
      body: {'decision': approve ? 'approve' : 'reject', 'note': note.trim()},
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final token = await _accessToken();
    late final http.Response response;
    try {
      final request = http.Request(method, _baseUri.resolve(path))
        ..headers.addAll({
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
          if (body != null) 'Content-Type': 'application/json',
        });
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(const Duration(seconds: 15));
      response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 15));
    } on Exception {
      throw const RelationApiException('Le service des relations est momentanément inaccessible.');
    }
    if (response.statusCode == 401) {
      throw const RelationApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const RelationApiException('Cette action nécessite un rôle de modération.', statusCode: 403);
    }
    if (response.statusCode == 409) {
      throw const RelationApiException('Cette proposition existe déjà ou a déjà été traitée.', statusCode: 409);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RelationApiException(
        'La demande a échoué (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('Expected object');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const RelationApiException('Réponse du service des relations illisible.');
    }
  }

  void close() => _client.close();
}
