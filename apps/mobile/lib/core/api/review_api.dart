import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'media_asset_api.dart';
import 'oral_tradition_api.dart';

typedef ReviewAccessToken = Future<String> Function();

class ReviewTaskRecord {
  const ReviewTaskRecord({
    required this.id,
    required this.targetType,
    required this.targetId,
    required this.text,
    required this.sourceText,
    required this.proposedText,
    required this.requiredVotes,
    required this.createdAt,
    this.dueAt,
  });

  final String id;
  final String targetType;
  final String targetId;
  final String text;
  final String sourceText;
  final String proposedText;
  final int requiredVotes;
  final DateTime? createdAt;
  final DateTime? dueAt;

  factory ReviewTaskRecord.fromJson(Map<String, dynamic> json) {
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toLocal() : null;
    return ReviewTaskRecord(
      id: json['id'] as String? ?? '',
      targetType: json['target_type'] as String? ?? '',
      targetId: json['target_id'] as String? ?? '',
      text: json['text'] as String? ?? '',
      sourceText: json['source_text'] as String? ?? '',
      proposedText: json['proposed_text'] as String? ?? '',
      requiredVotes: (json['required_votes'] as num?)?.toInt() ?? 2,
      createdAt: date(json['created_at']),
      dueAt: date(json['due_at']),
    );
  }
}

class ReviewApiException implements Exception {
  const ReviewApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class ReviewApi {
  ReviewApi({
    required ReviewAccessToken accessToken,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _accessToken = accessToken,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final ReviewAccessToken _accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Future<List<ReviewTaskRecord>> audioQueue({int limit = 30}) async {
    if (limit < 1 || limit > 50) {
      throw const ReviewApiException('Limite de file audio invalide.');
    }
    final payload = await _request('GET', '/v1/reviews?limit=$limit');
    final raw = payload['tasks'];
    if (raw is! List) throw const ReviewApiException('File audio invalide.');
    return raw
        .map((item) => ReviewTaskRecord.fromJson(Map<String, dynamic>.from(item as Map)))
        .where((task) => task.targetType == 'audio')
        .toList(growable: false);
  }

  Future<Uri> reviewAudioUrl(String taskId) async {
    final payload = await _request(
      'GET',
      '/v1/reviews/${Uri.encodeComponent(taskId)}/audio',
    );
    final raw = payload['audio_url'];
    final uri = raw is String ? Uri.tryParse(raw) : null;
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const ReviewApiException('URL audio de vérification non sécurisée.');
    }
    return uri;
  }

  Future<void> submitAudioVote(
    String taskId, {
    required String decision,
    String comment = '',
  }) async {
    if (!const ['approve', 'reject', 'needs_revision'].contains(decision) ||
        comment.trim().length > 1000 ||
        (decision == 'needs_revision' && comment.trim().isEmpty)) {
      throw const ReviewApiException('Décision de vérification invalide.');
    }
    await _request(
      'POST',
      '/v1/reviews/${Uri.encodeComponent(taskId)}/votes',
      body: {'decision': decision, 'comment': comment.trim()},
    );
  }

  Future<List<OralTraditionRecord>> oralQueue() async {
    final payload = await _request('GET', '/v1/review/oral-traditions');
    final raw = payload['records'];
    if (raw is! List) throw const ReviewApiException('File de vérification invalide.');
    return raw
        .map((item) => OralTraditionRecord.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<List<MediaAssetRecord>> imageQueue() async {
    final payload = await _request('GET', '/v1/review/media/images');
    final raw = payload['assets'];
    if (raw is! List) throw const ReviewApiException('File de modération des images invalide.');
    return raw
        .map((item) => MediaAssetRecord.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<Uri> reviewImageUrl(String assetId) async {
    final payload = await _request('GET', '/v1/review/media/images/${Uri.encodeComponent(assetId)}/url');
    final raw = payload['image_url'];
    final uri = raw is String ? Uri.tryParse(raw) : null;
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const ReviewApiException('URL de prévisualisation non sécurisée.');
    }
    return uri;
  }

  Future<void> decideOral(String recordId, {required bool approve, String note = ''}) async {
    await _request(
      'POST',
      '/v1/oral-traditions/${Uri.encodeComponent(recordId)}/decision',
      body: {'decision': approve ? 'approve' : 'reject', 'note': note},
    );
  }

  Future<void> decideImage(String assetId, {required bool approve, String note = ''}) async {
    await _request(
      'POST',
      '/v1/media/images/${Uri.encodeComponent(assetId)}/decision',
      body: {'decision': approve ? 'approve' : 'reject', 'note': note},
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
      throw const ReviewApiException('Le service de vérification est inaccessible.');
    }
    if (response.statusCode == 401) {
      throw const ReviewApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const ReviewApiException('Accès réservé aux comptes réviseur ou administrateur.', statusCode: 403);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ReviewApiException(
        'La vérification a échoué (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('Expected object');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const ReviewApiException('Réponse du service de vérification illisible.');
    }
  }

  void close() => _client.close();
}
