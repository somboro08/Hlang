import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

typedef ConsentAccessToken = Future<String> Function();

class ConsentRecord {
  const ConsentRecord({
    required this.purpose,
    required this.status,
    required this.consentTextVersion,
    this.grantedAt,
    this.withdrawnAt,
    this.updatedAt,
  });

  final String purpose;
  final String status;
  final String consentTextVersion;
  final DateTime? grantedAt;
  final DateTime? withdrawnAt;
  final DateTime? updatedAt;

  bool get isGranted => status == 'granted';

  factory ConsentRecord.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toLocal() : null;
    return ConsentRecord(
      purpose: json['purpose'] as String? ?? '',
      status: json['status'] as String? ?? 'withdrawn',
      consentTextVersion: json['consent_text_version'] as String? ?? '',
      grantedAt: parseDate(json['granted_at']),
      withdrawnAt: parseDate(json['withdrawn_at']),
      updatedAt: parseDate(json['updated_at']),
    );
  }
}

class ConsentApiException implements Exception {
  const ConsentApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class ConsentApi {
  ConsentApi({
    required ConsentAccessToken accessToken,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _accessToken = accessToken,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final ConsentAccessToken _accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Future<List<ConsentRecord>> list() async {
    final payload = await _request('GET', '/v1/me/consents');
    final raw = payload['consents'];
    if (raw is! List) {
      throw const ConsentApiException('Réponse de consentement invalide.');
    }
    return raw
        .map((item) => ConsentRecord.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<ConsentRecord> set({
    required String purpose,
    required bool granted,
  }) async {
    final payload = await _request(
      'PUT',
      '/v1/me/consents/$purpose',
      body: {
        'status': granted ? 'granted' : 'withdrawn',
        'consent_text_version': 'hlang-consent-v1',
      },
    );
    return ConsentRecord.fromJson(payload);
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
      final streamed = await _client.send(request).timeout(const Duration(seconds: 12));
      response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 12));
    } on Exception {
      throw const ConsentApiException('Impossible de joindre le service de consentement.');
    }
    if (response.statusCode == 401) {
      throw const ConsentApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const ConsentApiException('Ton compte ne peut pas modifier ces autorisations.', statusCode: 403);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Le service a répondu avec le statut ${response.statusCode}.';
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map && decoded['error'] is String) {
          message = switch (decoded['error']) {
            'invalid_consent_purpose' || 'invalid_consent_payload' =>
              'Cette autorisation est invalide. Mets l’application à jour.',
            'account_unavailable' => 'Ce compte est temporairement indisponible.',
            _ => message,
          };
        }
      } on FormatException {
        // Keep the stable HTTP error message for non-JSON responses.
      }
      throw ConsentApiException(message, statusCode: response.statusCode);
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('Expected JSON object');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const ConsentApiException('Réponse du serveur illisible.');
    }
  }

  void close() => _client.close();
}
