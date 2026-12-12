import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

typedef OralTraditionAccessToken = Future<String> Function();

class SpeakerProfileRef {
  const SpeakerProfileRef({required this.id, this.displayName});
  final String id;
  final String? displayName;

  factory SpeakerProfileRef.fromJson(Map<String, dynamic> json) => SpeakerProfileRef(
        id: json['id'] as String? ?? '',
        displayName: json['display_name'] as String?,
      );
}

class OralTraditionRecord {
  const OralTraditionRecord({
    required this.id,
    required this.languageCode,
    required this.recordType,
    required this.title,
    required this.originalText,
    required this.attributionMode,
    required this.visibility,
    required this.publicationStatus,
    this.translationText,
    this.contextNote,
    this.genre,
    this.speakerName,
    this.createdAt,
  });

  final String id;
  final String languageCode;
  final String recordType;
  final String title;
  final String originalText;
  final String attributionMode;
  final String visibility;
  final String publicationStatus;
  final String? translationText;
  final String? contextNote;
  final String? genre;
  final String? speakerName;
  final DateTime? createdAt;

  factory OralTraditionRecord.fromJson(Map<String, dynamic> json) => OralTraditionRecord(
        id: json['id'] as String? ?? '',
        languageCode: json['language_code'] as String? ?? '',
        recordType: json['record_type'] as String? ?? '',
        title: json['title'] as String? ?? '',
        originalText: json['original_text'] as String? ?? '',
        translationText: json['translation_text'] as String?,
        contextNote: json['context_note'] as String?,
        genre: json['genre'] as String?,
        speakerName: json['speaker_name'] as String?,
        attributionMode: json['attribution_mode'] as String? ?? 'anonymous',
        visibility: json['visibility'] as String? ?? 'private',
        publicationStatus: json['publication_status'] as String? ?? 'draft',
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal(),
      );
}

class OralTraditionApiException implements Exception {
  const OralTraditionApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class OralTraditionApi {
  OralTraditionApi({
    required OralTraditionAccessToken accessToken,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _accessToken = accessToken,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final OralTraditionAccessToken _accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Future<SpeakerProfileRef> speakerProfile() async {
    final payload = await _request('GET', '/v1/me/speaker-profile');
    return SpeakerProfileRef.fromJson(payload);
  }

  Future<List<OralTraditionRecord>> listMine() async =>
      _parseRecords(await _request('GET', '/v1/me/oral-traditions'));

  Future<List<OralTraditionRecord>> listPublic({
    String languageCode = 'bba',
    String? recordType,
  }) async {
    final query = <String, String>{'language_code': languageCode, 'limit': '100'};
    if (recordType != null) query['record_type'] = recordType;
    return _parseRecords(await _request(
      'GET',
      '/v1/oral-traditions',
      query: query,
      authenticated: false,
    ));
  }

  Future<OralTraditionRecord> create({
    required String languageCode,
    required String recordType,
    required String title,
    required String originalText,
    required String speakerId,
    String? translationText,
    String? contextNote,
    String? genre,
    String attributionMode = 'anonymous',
  }) async {
    final payload = await _request(
      'POST',
      '/v1/me/oral-traditions',
      body: {
        'language_code': languageCode,
        'record_type': recordType,
        'title': title,
        'original_text': originalText,
        'speaker_id': speakerId,
        'translation_text': translationText ?? '',
        'context_note': contextNote ?? '',
        'genre': genre ?? '',
        'attribution_mode': attributionMode,
      },
    );
    return OralTraditionRecord.fromJson(payload);
  }

  Future<void> setVisibility(String recordId, String visibility) async {
    await _request(
      'PUT',
      '/v1/me/oral-traditions/$recordId/visibility',
      body: {'visibility': visibility},
    );
  }

  Future<void> submit(String recordId) async {
    await _request('POST', '/v1/me/oral-traditions/$recordId/submit');
  }

  List<OralTraditionRecord> _parseRecords(Map<String, dynamic> payload) {
    final raw = payload['records'];
    if (raw is! List) throw const OralTraditionApiException('Catalogue oral invalide.');
    return raw
        .map((item) => OralTraditionRecord.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    bool authenticated = true,
  }) async {
    final token = authenticated ? await _accessToken() : null;
    late final http.Response response;
    try {
      final uri = _baseUri.resolve(path).replace(queryParameters: query);
      final request = http.Request(method, uri)
        ..headers.addAll({
          'Accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
          if (body != null) 'Content-Type': 'application/json',
        });
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(const Duration(seconds: 15));
      response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 15));
    } on Exception {
      throw const OralTraditionApiException('Le service des proverbes et chants est inaccessible.');
    }
    if (response.statusCode == 401) {
      throw const OralTraditionApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const OralTraditionApiException('Cette contribution ou ce locuteur ne t’appartient pas.', statusCode: 403);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw OralTraditionApiException(
        'La requête a échoué (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('Expected object');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const OralTraditionApiException('Réponse du catalogue oral illisible.');
    }
  }

  void close() => _client.close();
}
