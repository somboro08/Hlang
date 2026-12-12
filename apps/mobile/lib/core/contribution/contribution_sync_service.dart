import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../api/api_config.dart';
import '../auth/auth_token_store.dart';
import '../auth/supabase_auth_api.dart';

class ContributionSyncException implements Exception {
  const ContributionSyncException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class AudioUploadTicket {
  const AudioUploadTicket({
    required this.uploadId,
    required this.audioContributionId,
    required this.uploadUrl,
    required this.contentType,
    this.alreadyUploaded = false,
  });
  final String uploadId;
  final String audioContributionId;
  final String uploadUrl;
  final String contentType;
  final bool alreadyUploaded;

  factory AudioUploadTicket.fromJson(Map<String, dynamic> json) {
    final uploadId = json['upload_id'];
    final contributionId = json['audio_contribution_id'];
    final uploadUrl = json['upload_url'];
    final contentType = json['content_type'];
    final alreadyUploaded = json['already_uploaded'] == true;
    if (uploadId is! String || contributionId is! String ||
        uploadUrl is! String || contentType is! String) {
      throw const FormatException('Invalid audio upload ticket');
    }
    if (!alreadyUploaded) {
      final uri = Uri.tryParse(uploadUrl);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw const FormatException('Unsafe audio upload URL');
      }
    }
    return AudioUploadTicket(
      uploadId: uploadId,
      audioContributionId: contributionId,
      uploadUrl: uploadUrl,
      contentType: contentType,
      alreadyUploaded: alreadyUploaded,
    );
  }
}

/// All application data goes through Go. The Supabase client is used only to
/// refresh the user's Auth access token; the service-role key never reaches
/// this code or the mobile application.
class ContributionSyncService {
  ContributionSyncService({
    http.Client? client,
    AuthTokenStore? tokenStore,
    SupabaseAuthApi? authApi,
    String baseUrl = ApiConfig.baseUrl,
  })  : _client = client ?? http.Client(),
        _tokenStore = tokenStore ??
            AuthTokenStore(secureStore: FlutterSecureValueStore()),
        _baseUri = Uri.parse(baseUrl),
        _providedAuthApi = authApi;

  final http.Client _client;
  final AuthTokenStore _tokenStore;
  final Uri _baseUri;
  final SupabaseAuthApi? _providedAuthApi;
  SupabaseAuthApi? _ownedAuthApi;

  SupabaseAuthApi get _authApi => _providedAuthApi ??
      (_ownedAuthApi ??= SupabaseAuthApi(tokenStore: _tokenStore));

  static const consentPurposes = <String>[
    'community_playback',
    'research',
    'model_training',
    'public_distribution',
  ];

  static String newUploadId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<Map<String, String>> _authHeaders({bool json = true}) async {
    final token = await _authApi.requireAccessToken();
    return {
      'Accept': 'application/json',
      if (json) 'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Future<void> syncConsent({
    required String purpose,
    required String status,
    required String consentTextVersion,
  }) async {
    if (!consentPurposes.contains(purpose) ||
        (status != 'granted' && status != 'withdrawn') ||
        consentTextVersion.trim().isEmpty) {
      throw const ContributionSyncException('Choix de consentement invalide.');
    }
    final uri = _baseUri.resolve('/v1/me/consents/${Uri.encodeComponent(purpose)}');
    late final http.Response response;
    try {
      response = await _client.put(
        uri,
        headers: await _authHeaders(),
        body: jsonEncode({
          'status': status,
          'consent_text_version': consentTextVersion,
        }),
      ).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw const ContributionSyncException('La synchronisation du consentement a expiré.');
    } on Exception {
      throw const ContributionSyncException('Consentement conservé localement ; synchronisation à réessayer.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        response.statusCode == 401
            ? 'Reconnecte-toi pour synchroniser tes choix.'
            : 'Le serveur n’a pas accepté la mise à jour du consentement.',
        statusCode: response.statusCode,
      );
    }
  }

  Future<AudioUploadTicket> prepareAudioUpload({
    required String uploadId,
    required String languageCode,
    required String sourceText,
    required String targetText,
    required String contextNote,
    required int fileSizeBytes,
    required int durationMs,
    required String checksumSha256,
    required int sampleRateHz,
    required int channels,
  }) async {
    final uri = _baseUri.resolve('/v1/me/audio/uploads');
    late final http.Response response;
    try {
      response = await _client.post(
        uri,
        headers: await _authHeaders(),
        body: jsonEncode({
          'upload_id': uploadId,
          'language_code': languageCode,
          'source_text': sourceText,
          'target_text': targetText,
          'context_note': contextNote,
          'mime_type': 'audio/wav',
          'file_size_bytes': fileSizeBytes,
          'duration_ms': durationMs,
          'sample_rate_hz': sampleRateHz,
          'channels': channels,
          'checksum_sha256': checksumSha256,
        }),
      ).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ContributionSyncException('La préparation de l’envoi a expiré.');
    } on Exception {
      throw const ContributionSyncException('Impossible de préparer l’envoi audio. Le brouillon est conservé.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        'Le serveur a refusé la préparation audio (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      return AudioUploadTicket.fromJson(
        Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map),
      );
    } on Object {
      throw const ContributionSyncException('Réponse de préparation audio invalide.');
    }
  }

  Future<void> uploadAudioFile({
    required AudioUploadTicket ticket,
    required File file,
    required int sizeBytes,
  }) async {
    final request = http.StreamedRequest('PUT', Uri.parse(ticket.uploadUrl))
      ..contentLength = sizeBytes
      ..headers['Content-Type'] = ticket.contentType
      ..headers['x-upsert'] = 'false';
    try {
      await request.sink.addStream(file.openRead());
      await request.sink.close();
      final response = await _client.send(request).timeout(const Duration(minutes: 3));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.stream.drain<void>();
        throw ContributionSyncException(
          'Le stockage audio a refusé le fichier (HTTP ${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      await response.stream.drain<void>();
    } on TimeoutException {
      throw const ContributionSyncException('Envoi interrompu par délai dépassé. Tu peux réessayer.');
    } on ContributionSyncException {
      rethrow;
    } on Exception {
      throw const ContributionSyncException('Connexion interrompue pendant l’envoi. Le fichier local est conservé.');
    }
  }

  Future<Map<String, dynamic>> completeAudioUpload(String uploadId) async {
    final uri = _baseUri.resolve(
      '/v1/me/audio/uploads/${Uri.encodeComponent(uploadId)}/complete',
    );
    late final http.Response response;
    try {
      response = await _client.post(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ContributionSyncException('La confirmation de l’envoi a expiré. Réessaie sans réenregistrer.');
    } on Exception {
      throw const ContributionSyncException('Impossible de confirmer l’envoi. Le fichier local est conservé.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        'La confirmation audio a échoué (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
    } on Object {
      throw const ContributionSyncException('Réponse de confirmation audio invalide.');
    }
  }

  Future<Map<String, dynamic>> submitLexicalContribution({
    required String requestId,
    required String sourceLanguageCode,
    required String targetLanguageCode,
    required String sourceText,
    required String targetText,
    String contextNote = '',
    String exampleSource = '',
    String exampleTarget = '',
  }) async {
    if (sourceText.trim().isEmpty || sourceText.trim().length > 1000 ||
        targetText.trim().isEmpty || targetText.trim().length > 1000 ||
        contextNote.trim().length > 1000 ||
        exampleSource.trim().length > 1000 || exampleTarget.trim().length > 1000 ||
        (exampleSource.trim().isEmpty != exampleTarget.trim().isEmpty)) {
      throw const ContributionSyncException('Vérifie les champs obligatoires et les deux phrases d’exemple.');
    }
    final uri = _baseUri.resolve('/v1/contributions/lexical');
    late final http.Response response;
    try {
      response = await _client.post(
        uri,
        headers: await _authHeaders(),
        body: jsonEncode({
          'request_id': requestId,
          'source_language_code': sourceLanguageCode,
          'target_language_code': targetLanguageCode,
          'source_text': sourceText.trim(),
          'target_text': targetText.trim(),
          'context_note': contextNote.trim(),
          'example_source': exampleSource.trim(),
          'example_target': exampleTarget.trim(),
        }),
      ).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ContributionSyncException('La soumission a expiré. Réessaie : le même identifiant évitera un doublon.');
    } on Exception {
      throw const ContributionSyncException('Connexion impossible. Ton brouillon reste disponible pour réessayer.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = switch (response.statusCode) {
        401 => 'Reconnecte-toi pour envoyer ta contribution.',
        403 => 'Ton compte ne peut pas encore contribuer.',
        400 => 'Certaines informations sont invalides ou la langue n’est pas disponible.',
        _ => 'Le serveur n’a pas accepté la contribution (HTTP ${response.statusCode}).',
      };
      throw ContributionSyncException(message, statusCode: response.statusCode);
    }
    try {
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
    } on Object {
      throw const ContributionSyncException('Réponse de soumission invalide. Réessaie avec le même brouillon.');
    }
  }

  Future<String> getMyAudioPlaybackUrl(String audioId) async {
    final uri = _baseUri.resolve(
      '/v1/me/audio/${Uri.encodeComponent(audioId)}/playback',
    );
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ContributionSyncException('La préparation de l’écoute a expiré.');
    } on Exception {
      throw const ContributionSyncException('Impossible de préparer l’écoute de cet enregistrement.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        'L’enregistrement n’est pas disponible pour la lecture (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final value = decoded['audio_url'];
      final uri = value is String ? Uri.tryParse(value) : null;
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw const FormatException('Unsafe playback URL');
      }
      return value as String;
    } on Object {
      throw const ContributionSyncException('Adresse de lecture audio invalide.');
    }
  }

  Future<List<Map<String, dynamic>>> listAudioSegments(String audioId) async {
    final uri = _baseUri.resolve(
      '/v1/me/audio/${Uri.encodeComponent(audioId)}/segments',
    );
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ContributionSyncException('Le chargement de la transcription a expiré.');
    } on Exception {
      throw const ContributionSyncException('Impossible de charger les segments audio.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        'Les segments audio ne sont pas disponibles (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final values = decoded['segments'];
      if (values is! List) throw const FormatException('Missing segments');
      return values.map((value) => Map<String, dynamic>.from(value as Map)).toList();
    } on Object {
      throw const ContributionSyncException('Réponse des segments audio invalide.');
    }
  }

  Future<List<Map<String, dynamic>>> replaceAudioSegments({
    required String audioId,
    required List<Map<String, dynamic>> segments,
  }) async {
    if (segments.isEmpty || segments.length > 300) {
      throw const ContributionSyncException('Ajoute entre 1 et 300 segments.');
    }
    final uri = _baseUri.resolve(
      '/v1/me/audio/${Uri.encodeComponent(audioId)}/segments',
    );
    late final http.Response response;
    try {
      response = await _client.put(
        uri,
        headers: await _authHeaders(),
        body: jsonEncode({'segments': segments}),
      ).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ContributionSyncException('La sauvegarde de l’alignement a expiré.');
    } on Exception {
      throw const ContributionSyncException('Impossible de sauvegarder l’alignement audio.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        response.statusCode == 404
            ? 'Cet enregistrement ne t’appartient pas ou ne peut pas encore être aligné.'
            : 'Le serveur a refusé l’alignement (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final values = decoded['segments'];
      if (values is! List) throw const FormatException('Missing segments');
      return values.map((value) => Map<String, dynamic>.from(value as Map)).toList();
    } on Object {
      throw const ContributionSyncException('Réponse de sauvegarde d’alignement invalide.');
    }
  }

  Future<List<Map<String, dynamic>>> listMyContributions({int limit = 30}) async {
    if (limit < 1 || limit > 100) {
      throw const ContributionSyncException('Limite d’historique invalide.');
    }
    final uri = _baseUri.resolve('/v1/me/contributions?limit=$limit');
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ContributionSyncException('Le chargement de ton historique a expiré.');
    } on Exception {
      throw const ContributionSyncException('Impossible de charger ton historique.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        'Le serveur n’a pas chargé ton historique (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final values = decoded['contributions'];
      if (values is! List) throw const FormatException('Missing contributions');
      return values.map((item) => Map<String, dynamic>.from(item as Map)).toList();
    } on Object {
      throw const ContributionSyncException('Réponse d’historique invalide.');
    }
  }

  Future<Map<String, dynamic>> correctContribution({
    required String translationId,
    required String text,
    String confidenceNote = '',
  }) async {
    if (text.trim().isEmpty || text.trim().length > 1000 ||
        confidenceNote.trim().length > 500) {
      throw const ContributionSyncException('La correction doit contenir entre 1 et 1 000 caractères.');
    }
    final uri = _baseUri.resolve(
      '/v1/me/contributions/${Uri.encodeComponent(translationId)}/correction',
    );
    late final http.Response response;
    try {
      response = await _client.patch(
        uri,
        headers: await _authHeaders(),
        body: jsonEncode({
          'text': text.trim(),
          'confidence_note': confidenceNote.trim(),
        }),
      ).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const ContributionSyncException('La correction n’a pas reçu de réponse. Recharge ton historique avant de réessayer.');
    } on Exception {
      throw const ContributionSyncException('Impossible d’envoyer la correction.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = switch (response.statusCode) {
        401 => 'Reconnecte-toi pour corriger cette contribution.',
        403 => 'Tu ne peux pas modifier cette contribution.',
        404 => 'Cette contribution est introuvable.',
        409 => 'Cette contribution n’attend pas de correction.',
        _ => 'Le serveur a refusé la correction (HTTP ${response.statusCode}).',
      };
      throw ContributionSyncException(message, statusCode: response.statusCode);
    }
    try {
      return Map<String, dynamic>.from(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map,
      );
    } on Object {
      throw const ContributionSyncException('Réponse de correction invalide.');
    }
  }

  Future<List<Map<String, dynamic>>> listReviewTasks({int limit = 30}) async {
    if (limit < 1 || limit > 50) {
      throw const ContributionSyncException('Limite de vérification invalide.');
    }
    final uri = _baseUri.resolve('/v1/reviews?limit=$limit');
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ContributionSyncException('Le chargement des vérifications a expiré.');
    } on Exception {
      throw const ContributionSyncException('Impossible de charger les vérifications.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        'Le serveur n’a pas chargé la file de vérification (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final tasks = decoded['tasks'];
      if (tasks is! List) {
        throw const FormatException('Missing review tasks');
      }
      return tasks.map((task) => Map<String, dynamic>.from(task as Map)).toList();
    } on Object {
      throw const ContributionSyncException('Réponse de vérification invalide.');
    }
  }

  Future<String> getReviewAudioUrl(String taskId) async {
    final uri = _baseUri.resolve('/v1/reviews/${Uri.encodeComponent(taskId)}/audio');
    late final http.Response response;
    try {
      response = await _client.get(uri, headers: await _authHeaders())
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw const ContributionSyncException('La préparation de l’écoute a expiré.');
    } on Exception {
      throw const ContributionSyncException('Impossible de préparer la lecture audio.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ContributionSyncException(
        response.statusCode == 404
            ? 'Cet audio n’est pas disponible ou son écoute n’est pas autorisée.'
            : 'Le serveur a refusé la lecture audio (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final value = decoded['audio_url'];
      final playbackUri = value is String ? Uri.tryParse(value) : null;
      if (playbackUri == null || playbackUri.scheme != 'https' || playbackUri.host.isEmpty) {
        throw const FormatException('Unsafe audio playback URL');
      }
      return value as String;
    } on Object {
      throw const ContributionSyncException('Adresse de lecture audio invalide.');
    }
  }

  Future<void> submitReviewVote({
    required String taskId,
    required String decision,
    String comment = '',
  }) async {
    if (!const ['approve', 'reject', 'needs_revision'].contains(decision) ||
        comment.trim().length > 1000) {
      throw const ContributionSyncException('Vote de vérification invalide.');
    }
    final uri = _baseUri.resolve(
      '/v1/reviews/${Uri.encodeComponent(taskId)}/votes',
    );
    late final http.Response response;
    try {
      response = await _client.post(
        uri,
        headers: await _authHeaders(),
        body: jsonEncode({'decision': decision, 'comment': comment.trim()}),
      ).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const ContributionSyncException('L’envoi du vote a expiré. Recharge la file avant de réessayer.');
    } on Exception {
      throw const ContributionSyncException('Impossible d’envoyer le vote.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = switch (response.statusCode) {
        403 => 'Tu ne peux pas vérifier ta propre contribution.',
        404 => 'Cette tâche n’est plus disponible.',
        409 => 'Un vote a déjà été enregistré ou la tâche est clôturée.',
        _ => 'Le serveur a refusé le vote (HTTP ${response.statusCode}).',
      };
      throw ContributionSyncException(message, statusCode: response.statusCode);
    }
  }

  Future<void> close() async {
    _client.close();
    _ownedAuthApi?.close();
  }
}
