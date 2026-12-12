import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_config.dart';

typedef MediaAccessToken = Future<String> Function();

class MediaUploadTicket {
  const MediaUploadTicket({required this.assetId, required this.uploadUrl});
  final String assetId;
  final Uri uploadUrl;

  factory MediaUploadTicket.fromJson(Map<String, dynamic> json) {
    final rawAsset = json['asset'];
    final rawAssetId = rawAsset is Map ? rawAsset['id'] : null;
    final rawUploadUrl = json['upload_url'];
    if (rawAssetId is! String || rawAssetId.trim().isEmpty ||
        rawUploadUrl is! String) {
      throw const FormatException('Invalid media upload ticket');
    }
    final uploadUrl = Uri.tryParse(rawUploadUrl);
    if (uploadUrl == null || uploadUrl.scheme != 'https' ||
        uploadUrl.host.isEmpty || uploadUrl.userInfo.isNotEmpty) {
      throw const FormatException('Unsafe media upload URL');
    }
    return MediaUploadTicket(assetId: rawAssetId, uploadUrl: uploadUrl);
  }
}

class MediaAssetRecord {
  const MediaAssetRecord({
    required this.id,
    required this.status,
    required this.mimeType,
    required this.fileSizeBytes,
    this.oralTraditionId,
  });

  final String id;
  final String status;
  final String mimeType;
  final int fileSizeBytes;
  final String? oralTraditionId;

  factory MediaAssetRecord.fromJson(Map<String, dynamic> json) => MediaAssetRecord(
        id: json['id'] as String? ?? '',
        status: json['status'] as String? ?? '',
        mimeType: json['mime_type'] as String? ?? '',
        fileSizeBytes: (json['file_size_bytes'] as num?)?.toInt() ?? 0,
        oralTraditionId: json['oral_tradition_id'] as String?,
      );
}

class MediaAssetApiException implements Exception {
  const MediaAssetApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class MediaAssetApi {
  MediaAssetApi({
    required MediaAccessToken accessToken,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _accessToken = accessToken,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final MediaAccessToken _accessToken;
  final http.Client _client;
  final Uri _baseUri;

  Future<List<MediaAssetRecord>> listMine() async {
    final payload = await _request('GET', '/v1/me/media/images');
    final raw = payload['assets'];
    if (raw is! List) throw const MediaAssetApiException('Liste des images invalide.');
    return raw
        .map((item) => MediaAssetRecord.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList(growable: false);
  }

  Future<void> deleteAsset(String assetId) async {
    await _request('DELETE', '/v1/me/media/images/${Uri.encodeComponent(assetId)}');
  }

  Future<MediaUploadTicket> createUpload({
    required String oralTraditionId,
    required String speakerId,
    required String mimeType,
    required int fileSizeBytes,
    required String checksumSha256,
    required String rightsEvidence,
  }) async {
    final payload = await _request(
      'POST',
      '/v1/me/media/images',
      body: {
        'oral_tradition_id': oralTraditionId,
        'speaker_id': speakerId,
        'mime_type': mimeType,
        'file_size_bytes': fileSizeBytes,
        'checksum_sha256': checksumSha256,
        'source_type': 'author_owned',
        'rights_evidence': rightsEvidence,
        'rights_confirmed': true,
        'allowed_uses': ['community'],
      },
    );
    return MediaUploadTicket.fromJson(payload);
  }

  Future<void> uploadBytes({
    required MediaUploadTicket ticket,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (ticket.uploadUrl.scheme != 'https' ||
        ticket.uploadUrl.host.isEmpty ||
        ticket.uploadUrl.userInfo.isNotEmpty) {
      throw const MediaAssetApiException('Adresse de transfert image non sécurisée.');
    }
    late final http.Response response;
    try {
      response = await _client.put(
        ticket.uploadUrl,
        headers: {
          'Content-Type': mimeType,
          'x-upsert': 'false',
        },
        body: bytes,
      ).timeout(const Duration(seconds: 30));
    } on Exception {
      throw const MediaAssetApiException('Le transfert de l’image a échoué. Vérifie ta connexion.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MediaAssetApiException(
        'Le stockage a refusé l’image (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
  }

  Future<void> completeUpload(String assetId) async {
    await _request('POST', '/v1/me/media/images/${Uri.encodeComponent(assetId)}/complete');
  }

  Future<Uri> imageUrl(String assetId) async {
    final payload = await _request('GET', '/v1/me/media/images/${Uri.encodeComponent(assetId)}/url');
    final raw = payload['image_url'];
    final uri = raw is String ? Uri.tryParse(raw) : null;
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const MediaAssetApiException('URL de l’image non sécurisée.');
    }
    return uri;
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
      throw const MediaAssetApiException('Le service de stockage est inaccessible.');
    }
    if (response.statusCode == 401) {
      throw const MediaAssetApiException('Session expirée. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const MediaAssetApiException('Tu ne peux pas modifier cette ressource.', statusCode: 403);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw MediaAssetApiException(
        'La requête image a échoué (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) throw const FormatException('Expected object');
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const MediaAssetApiException('Réponse du stockage illisible.');
    }
  }

  void close() => _client.close();
}
