import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_config.dart';

typedef PrivacyAccessToken = Future<String> Function();

class PrivacyRequestRecord {
  const PrivacyRequestRecord({
    required this.id,
    required this.requestType,
    required this.status,
    required this.requestedAt,
    this.completedAt,
    this.completionNote,
  });

  final String id;
  final String requestType;
  final String status;
  final DateTime requestedAt;
  final DateTime? completedAt;
  final String? completionNote;

  factory PrivacyRequestRecord.fromJson(Map<String, dynamic> json) {
    return PrivacyRequestRecord(
      id: json['id'] as String? ?? '',
      requestType: json['request_type'] as String? ?? '',
      status: json['status'] as String? ?? '',
      requestedAt: DateTime.tryParse(json['requested_at'] as String? ?? '')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
      completedAt: DateTime.tryParse(json['completed_at'] as String? ?? '')?.toLocal(),
      completionNote: json['completion_note'] as String?,
    );
  }
}

class PrivacyApiException implements Exception {
  const PrivacyApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class PrivacyApi {
  PrivacyApi({
    required PrivacyAccessToken accessToken,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _accessToken = accessToken,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final PrivacyAccessToken _accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Future<List<PrivacyRequestRecord>> listRequests() async {
    final payload = await _request('GET', '/v1/me/privacy-requests');
    final raw = payload['requests'];
    if (raw is! List) throw const PrivacyApiException('Historique de confidentialité invalide.');
    return raw
        .map((item) => PrivacyRequestRecord.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<PrivacyRequestRecord> createRequest(String requestType) async {
    if (requestType != 'export' && requestType != 'deletion') {
      throw const PrivacyApiException('Type de demande invalide.');
    }
    final payload = await _request(
      'POST',
      '/v1/me/privacy-requests',
      body: {'request_type': requestType},
    );
    return PrivacyRequestRecord.fromJson(payload);
  }

  Future<PrivacyRequestRecord> confirmDeletion(String requestId) async {
    if (requestId.length != 36) {
      throw const PrivacyApiException('Identifiant de demande invalide.');
    }
    final payload = await _request(
      'POST',
      '/v1/me/privacy-requests/$requestId/confirm-deletion',
      body: {'confirmation': 'SUPPRIMER'},
    );
    return PrivacyRequestRecord.fromJson(payload);
  }

  Future<Map<String, dynamic>> exportMyData() =>
      _request('GET', '/v1/me/export');

  Future<Uint8List> exportMyMediaArchive() async {
    final token = await _accessToken();
    late final http.Response response;
    try {
      final request = http.Request('GET', _baseUri.resolve('/v1/me/export/archive'))
        ..headers.addAll({
          'Accept': 'application/zip',
          'Authorization': 'Bearer $token',
        });
      final streamed = await _client.send(request).timeout(const Duration(seconds: 90));
      response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 90));
    } on Exception {
      throw const PrivacyApiException('Le service d’export des fichiers est momentanément inaccessible.');
    }
    if (response.statusCode == 401) {
      throw const PrivacyApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PrivacyApiException(
        'L’export des fichiers a échoué (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (response.bodyBytes.isEmpty || response.headers['content-type']?.contains('application/zip') != true) {
      throw const PrivacyApiException('L’archive des fichiers reçue est invalide.');
    }
    return response.bodyBytes;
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
      throw const PrivacyApiException('Le service de confidentialité est momentanément inaccessible.');
    }
    if (response.statusCode == 401) {
      throw const PrivacyApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 409) {
      throw const PrivacyApiException('Une demande de ce type est déjà en cours.', statusCode: 409);
    }
    if (response.statusCode == 428) {
      throw const PrivacyApiException(
        'Reconnecte-toi avec ton mot de passe pour confirmer cette suppression.',
        statusCode: 428,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PrivacyApiException(
        'La demande a échoué (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('Expected object');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const PrivacyApiException('Réponse de confidentialité illisible.');
    }
  }

  void close() => _client.close();
}
