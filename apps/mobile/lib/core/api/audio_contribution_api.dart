import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../audio/audio_capture_service.dart';
import '../auth/auth_token_store.dart';
import '../auth/supabase_auth_api.dart';
import 'api_config.dart';

class AudioContributionApiException implements Exception {
  const AudioContributionApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class AudioUploadResult {
  const AudioUploadResult({
    required this.id,
    required this.reviewTaskId,
    required this.status,
    required this.createdAt,
  });
  final String id;
  final String reviewTaskId;
  final String status;
  final DateTime createdAt;

  factory AudioUploadResult.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final task = json['review_task_id'];
    final status = json['status'];
    final createdAt = json['created_at'];
    if (id is! String || task is! String || status is! String || createdAt is! String) {
      throw const FormatException('Invalid audio upload response');
    }
    final date = DateTime.tryParse(createdAt);
    if (date == null) throw const FormatException('Invalid audio upload timestamp');
    return AudioUploadResult(
      id: id,
      reviewTaskId: task,
      status: status,
      createdAt: date.toUtc(),
    );
  }
}

class AudioContributionApi {
  AudioContributionApi({
    required AuthTokenStore tokenStore,
    SupabaseAuthApi? authApi,
    http.Client? client,
    String baseUrl = ApiConfig.baseUrl,
  })  : _tokenStore = tokenStore,
        _authApi = authApi,
        _client = client ?? http.Client(),
        _baseUri = Uri.parse(baseUrl);

  final AuthTokenStore _tokenStore;
  final SupabaseAuthApi? _authApi;
  final http.Client _client;
  final Uri _baseUri;

  Future<AudioUploadResult> upload({
    required AudioRecordingResult recording,
    String? itemId,
    String? translationId,
  }) async {
    final normalizedItemId = itemId?.trim() ?? '';
    final normalizedTranslationId = translationId?.trim() ?? '';
    if ((normalizedItemId.isEmpty) == (normalizedTranslationId.isEmpty)) {
      throw const AudioContributionApiException('Choisis un élément du corpus ou une traduction.');
    }

    final file = File(recording.path);
    if (!await file.exists()) {
      throw const AudioContributionApiException('Le fichier audio local est introuvable.');
    }
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size != recording.sizeBytes ||
        stat.size > 12 * 1024 * 1024) {
      throw const AudioContributionApiException('Le fichier audio a changé ou dépasse la taille autorisée.');
    }
    final inspected = await WavFileInspector.inspect(file);
    if (inspected.durationMs != recording.durationMs ||
        inspected.sampleRateHz != recording.sampleRateHz ||
        inspected.channels != recording.channels) {
      throw const AudioContributionApiException('Les métadonnées audio ne correspondent plus au fichier.');
    }

    final credentials = await _tokenStore.read();
    if (credentials == null) {
      throw const AudioContributionApiException('Connecte-toi pour envoyer cet enregistrement.', statusCode: 401);
    }
    late final String accessToken;
    try {
      if (_authApi != null) {
        accessToken = await _authApi.requireAccessToken();
      } else {
        if (credentials.isAccessTokenExpired()) {
          throw const AudioContributionApiException('Ta session a expiré. Reconnecte-toi.', statusCode: 401);
        }
        accessToken = credentials.accessToken;
      }
    } on SupabaseAuthException catch (error) {
      throw AudioContributionApiException(error.message, statusCode: error.statusCode);
    }

    final request = http.MultipartRequest('POST', _baseUri.resolve('/v1/audio'))
      ..headers['Accept'] = 'application/json'
      ..headers['Authorization'] = 'Bearer $accessToken'
      ..fields.addAll({
        if (normalizedItemId.isNotEmpty) 'item_id': normalizedItemId,
        if (normalizedTranslationId.isNotEmpty) 'translation_id': normalizedTranslationId,
      });
    request.files.add(await http.MultipartFile.fromPath(
      'file',
      recording.path,
      filename: 'hlang_recording.wav',
    ));

    late final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(request).timeout(const Duration(minutes: 2));
    } on Exception {
      throw const AudioContributionApiException('Envoi interrompu. Le brouillon audio est conservé sur cet appareil.');
    }
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401) {
      throw const AudioContributionApiException('Session invalide. Reconnecte-toi.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const AudioContributionApiException('Ce compte ne peut pas envoyer de contribution audio.', statusCode: 403);
    }
    if (response.statusCode == 404) {
      throw const AudioContributionApiException('L’élément du corpus ou la traduction est introuvable.', statusCode: 404);
    }
    if (response.statusCode != 201) {
      throw AudioContributionApiException(
        'Le serveur n’a pas accepté l’audio (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return AudioUploadResult.fromJson(Map<String, dynamic>.from(decoded as Map));
    } on FormatException {
      throw const AudioContributionApiException('La réponse du serveur audio est invalide.');
    } on TypeError {
      throw const AudioContributionApiException('La structure de la réponse audio est invalide.');
    }
  }

  void close() => _client.close();
}
