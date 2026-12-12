import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'media_asset_api.dart';
import 'oral_tradition_api.dart';

typedef ReviewAccessToken = Future<String> Function();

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
