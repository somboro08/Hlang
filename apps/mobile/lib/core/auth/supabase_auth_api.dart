import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api_config.dart';

import 'auth_token_store.dart';
import 'supabase_auth_config.dart';

class SupabaseAuthException implements Exception {
  const SupabaseAuthException(
    this.message, {
    this.statusCode,
    this.code,
  });

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

class SignUpResult {
  const SignUpResult({
    required this.sessionCreated,
    required this.emailConfirmationRequired,
  });

  final bool sessionCreated;
  final bool emailConfirmationRequired;
}

/// Supabase Auth REST client. Application data still goes exclusively through
/// the Go API; this client only creates, refreshes and revokes identity sessions.
class SupabaseAuthApi {
  SupabaseAuthApi({
    required AuthTokenStore tokenStore,
    http.Client? client,
    String projectUrl = SupabaseAuthConfig.projectUrl,
    String publishableKey = SupabaseAuthConfig.publishableKey,
    Duration timeout = const Duration(seconds: 12),
  })  : _tokenStore = tokenStore,
        _client = client ?? http.Client(),
        _projectUri = Uri.parse(projectUrl),
        _publishableKey = publishableKey,
        _timeout = timeout {
    if (_projectUri.scheme != 'https' || _projectUri.host.isEmpty) {
      throw ArgumentError.value(projectUrl, 'projectUrl', 'Must be an HTTPS URL.');
    }
  }

  final AuthTokenStore _tokenStore;
  final http.Client _client;
  final Uri _projectUri;
  final String _publishableKey;
  final Duration _timeout;

  Uri _authUri(String path, [Map<String, String>? query]) =>
      _projectUri.replace(
        path: '${_projectUri.path.replaceFirst(RegExp(r'/+$'), '')}/auth/v1/$path',
        queryParameters: query,
      );

  Map<String, String> get _headers {
    if (_publishableKey.trim().isEmpty) {
      throw const SupabaseAuthException(
        'Configuration Supabase manquante. Ajoutez HLANG_SUPABASE_PUBLISHABLE_KEY au build.',
      );
    }
    return {
      'apikey': _publishableKey,
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
  }

  Future<SignUpResult> signUpWithPassword({
    required String email,
    required String password,
  }) async {
    _validateCredentials(email, password);
    final payload = await _send(
      'signup',
      body: {'email': email.trim(), 'password': password},
    );
    final credentials = _credentialsFrom(payload);
    if (credentials != null) {
      await _tokenStore.save(credentials);
      return const SignUpResult(
        sessionCreated: true,
        emailConfirmationRequired: false,
      );
    }
    // GoTrue returns the user object at the top level when email confirmation
    // is required; some response variants wrap it under `user`.
    if (payload['id'] is! String && payload['user'] is! Map) {
      throw const SupabaseAuthException('Réponse d’inscription incomplète.');
    }
    return const SignUpResult(
      sessionCreated: false,
      emailConfirmationRequired: true,
    );
  }

  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) async {
    _validateCredentials(email, password);
    final payload = await _send(
      'token',
      query: {'grant_type': 'password'},
      body: {'email': email.trim(), 'password': password},
    );
    final credentials = _credentialsFrom(payload);
    if (credentials == null) {
      throw const SupabaseAuthException('Supabase n’a pas retourné de session valide.');
    }
    await _tokenStore.save(credentials);
  }


  Future<void> requestPasswordReset({required String email}) async {
    final normalizedEmail = email.trim();
    if (!_isValidEmail(normalizedEmail)) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    late final http.Response response;
    try {
      final request = http.Request(
        'POST',
        Uri.parse(ApiConfig.baseUrl).resolve('/v1/auth/password-reset'),
      )
        ..headers.addAll({
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        })
        ..body = jsonEncode({'email': normalizedEmail});
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service d’e-mail ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de joindre le service de réinitialisation.');
    }
    if (response.statusCode != 202) {
      throw SupabaseAuthException(
        response.statusCode == 503
            ? 'La réinitialisation est momentanément indisponible.'
            : 'Impossible de demander la réinitialisation.',
        statusCode: response.statusCode,
      );
    }
  }

  Future<void> resetPasswordWithOtp({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    final normalizedEmail = email.trim();
    final normalizedToken = token.trim();
    if (!_isValidEmail(normalizedEmail)) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    if (normalizedToken.length < 6 || normalizedToken.length > 12 ||
        normalizedToken.contains(RegExp('[^0-9]'))) {
      throw const SupabaseAuthException('Le code de vérification est invalide.');
    }
    if (newPassword.length < 8 || newPassword.length > 128) {
      throw const SupabaseAuthException('Le nouveau mot de passe doit contenir entre 8 et 128 caractères.');
    }
    final payload = await _send('verify', body: {
      'type': 'recovery',
      'email': normalizedEmail,
      'token': normalizedToken,
    });
    final credentials = _credentialsFrom(payload);
    if (credentials == null) {
      throw const SupabaseAuthException('Le code est invalide ou expiré.');
    }
    await _tokenStore.save(credentials);
    late final http.Response response;
    try {
      final request = http.Request('PUT', _authUri('user'))
        ..headers.addAll({
          ..._headers,
          'Authorization': 'Bearer ${credentials.accessToken}',
        })
        ..body = jsonEncode({'password': newPassword});
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service de compte ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de mettre à jour le mot de passe.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = _decodeError(response.bodyBytes);
      throw SupabaseAuthException(error.message, statusCode: response.statusCode, code: error.code);
    }
  }

  bool _isValidEmail(String email) {
    final at = email.indexOf('@');
    return email.length <= 254 &&
        at > 0 &&
        at == email.lastIndexOf('@') &&
        at < email.length - 3 &&
        email.indexOf('.', at) > at + 1 &&
        !email.contains(' ');
  }

  /// Transient network errors preserve the current refresh token for retry.
  Future<String> requireAccessToken({DateTime? now}) async {
    final credentials = await _tokenStore.read();
    if (credentials == null) {
      throw const SupabaseAuthException('Connexion requise.');
    }
    if (!credentials.isAccessTokenExpired(now: now)) {
      return credentials.accessToken;
    }

    try {
      final payload = await _send(
        'token',
        query: {'grant_type': 'refresh_token'},
        body: {'refresh_token': credentials.refreshToken},
      );
      final refreshed = _credentialsFrom(payload);
      if (refreshed == null) {
        throw const SupabaseAuthException('Réponse de renouvellement invalide.');
      }
      await _tokenStore.save(refreshed);
      return refreshed.accessToken;
    } on SupabaseAuthException catch (error) {
      if (error.statusCode == 400 ||
          error.statusCode == 401 ||
          error.statusCode == 403) {
        await _tokenStore.clear();
      }
      rethrow;
    }
  }

  /// Clears local credentials even if the device is offline. The return value
  /// indicates whether Supabase also confirmed remote revocation.
  Future<bool> signOut() async {
    final credentials = await _tokenStore.read();
    if (credentials == null) return true;

    var revokedRemotely = false;
    try {
      await _send(
        'logout',
        bearerToken: credentials.accessToken,
      );
      revokedRemotely = true;
    } on Exception {
      // Local sign-out must remain possible while offline.
    } finally {
      await _tokenStore.clear();
    }
    return revokedRemotely;
  }

  Future<Map<String, dynamic>> _send(
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{..._headers};
    if (bearerToken != null) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }

    late final http.Response response;
    try {
      final request = http.Request('POST', _authUri(path, query))
        ..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service d’authentification ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de joindre le service d’authentification.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = _decodeError(response.bodyBytes);
      throw SupabaseAuthException(
        error.message,
        statusCode: response.statusCode,
        code: error.code,
      );
    }
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('Expected JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const SupabaseAuthException('Réponse Supabase invalide.');
    } on TypeError {
      throw const SupabaseAuthException('Structure de réponse Supabase invalide.');
    }
  }

  ({String message, String? code}) _decodeError(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final message = map['msg'] ?? map['message'] ?? map['error_description'];
        final code = map['code'] ?? map['error'];
        if (message is String && message.trim().isNotEmpty) {
          return (
            message: _safeMessage(message),
            code: code is String ? code : null,
          );
        }
      }
    } on Object {
      // Use a generic error when the response cannot be parsed safely.
    }
    return (message: 'Échec de l’authentification.', code: null);
  }

  String _safeMessage(String value) {
    final normalized = value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    if (normalized.length > 180) return 'Échec de l’authentification.';
    return normalized;
  }

  AuthCredentials? _credentialsFrom(Map<String, dynamic> payload) {
    final accessToken = payload['access_token'];
    final refreshToken = payload['refresh_token'];
    if (accessToken == null && refreshToken == null) return null;
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      throw const SupabaseAuthException('Identifiants de session incomplets.');
    }

    final expiresAtEpoch = payload['expires_at'];
    final expiresIn = payload['expires_in'];
    DateTime? expiresAt;
    if (expiresAtEpoch is num) {
      expiresAt = DateTime.fromMillisecondsSinceEpoch(
        expiresAtEpoch.toInt() * 1000,
        isUtc: true,
      );
    } else if (expiresIn is num && expiresIn.isFinite && expiresIn > 0) {
      expiresAt = DateTime.now().toUtc().add(
            Duration(seconds: expiresIn.toInt()),
          );
    }
    if (expiresAt == null) {
      throw const SupabaseAuthException('Expiration de session invalide.');
    }

    return AuthCredentials(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
    );
  }

  void _validateCredentials(String email, String password) {
    final normalizedEmail = email.trim();
    if (!normalizedEmail.contains('@') ||
        normalizedEmail.startsWith('@') ||
        normalizedEmail.endsWith('@')) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    if (password.length < 8) {
      throw const SupabaseAuthException('Le mot de passe doit contenir au moins 8 caractères.');
    }
  }

  void close() => _client.close();
}
).hasMatch(normalizedEmail)) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    late final http.Response response;
    try {
      final request = http.Request('POST', Uri.parse(ApiConfig.baseUrl).resolve('/v1/auth/password-reset'))
        ..headers.addAll({'Accept': 'application/json', 'Content-Type': 'application/json'})
        ..body = jsonEncode({'email': normalizedEmail});
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service d’e-mail ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de joindre le service de réinitialisation.');
    }
    if (response.statusCode != 202) {
      throw SupabaseAuthException(
        response.statusCode == 503
            ? 'La réinitialisation est momentanément indisponible.'
            : 'Impossible de demander la réinitialisation.',
        statusCode: response.statusCode,
      );
    }
  }

  Future<void> resetPasswordWithOtp({
    required String email,
    required String token,
    required String newPassword,
  }) async {
    final normalizedEmail = email.trim();
    final normalizedToken = token.trim();
    if (normalizedEmail.length > 254 ||
        !RegExp(r'^[^\\s@]+@[^\\s@]+\\.[^\\s@]+
  /// Transient network errors preserve the current refresh token for retry.
  Future<String> requireAccessToken({DateTime? now}) async {
    final credentials = await _tokenStore.read();
    if (credentials == null) {
      throw const SupabaseAuthException('Connexion requise.');
    }
    if (!credentials.isAccessTokenExpired(now: now)) {
      return credentials.accessToken;
    }

    try {
      final payload = await _send(
        'token',
        query: {'grant_type': 'refresh_token'},
        body: {'refresh_token': credentials.refreshToken},
      );
      final refreshed = _credentialsFrom(payload);
      if (refreshed == null) {
        throw const SupabaseAuthException('Réponse de renouvellement invalide.');
      }
      await _tokenStore.save(refreshed);
      return refreshed.accessToken;
    } on SupabaseAuthException catch (error) {
      if (error.statusCode == 400 ||
          error.statusCode == 401 ||
          error.statusCode == 403) {
        await _tokenStore.clear();
      }
      rethrow;
    }
  }

  /// Clears local credentials even if the device is offline. The return value
  /// indicates whether Supabase also confirmed remote revocation.
  Future<bool> signOut() async {
    final credentials = await _tokenStore.read();
    if (credentials == null) return true;

    var revokedRemotely = false;
    try {
      await _send(
        'logout',
        bearerToken: credentials.accessToken,
      );
      revokedRemotely = true;
    } on Exception {
      // Local sign-out must remain possible while offline.
    } finally {
      await _tokenStore.clear();
    }
    return revokedRemotely;
  }

  Future<Map<String, dynamic>> _send(
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{..._headers};
    if (bearerToken != null) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }

    late final http.Response response;
    try {
      final request = http.Request('POST', _authUri(path, query))
        ..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service d’authentification ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de joindre le service d’authentification.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = _decodeError(response.bodyBytes);
      throw SupabaseAuthException(
        error.message,
        statusCode: response.statusCode,
        code: error.code,
      );
    }
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('Expected JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const SupabaseAuthException('Réponse Supabase invalide.');
    } on TypeError {
      throw const SupabaseAuthException('Structure de réponse Supabase invalide.');
    }
  }

  ({String message, String? code}) _decodeError(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final message = map['msg'] ?? map['message'] ?? map['error_description'];
        final code = map['code'] ?? map['error'];
        if (message is String && message.trim().isNotEmpty) {
          return (
            message: _safeMessage(message),
            code: code is String ? code : null,
          );
        }
      }
    } on Object {
      // Use a generic error when the response cannot be parsed safely.
    }
    return (message: 'Échec de l’authentification.', code: null);
  }

  String _safeMessage(String value) {
    final normalized = value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    if (normalized.length > 180) return 'Échec de l’authentification.';
    return normalized;
  }

  AuthCredentials? _credentialsFrom(Map<String, dynamic> payload) {
    final accessToken = payload['access_token'];
    final refreshToken = payload['refresh_token'];
    if (accessToken == null && refreshToken == null) return null;
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      throw const SupabaseAuthException('Identifiants de session incomplets.');
    }

    final expiresAtEpoch = payload['expires_at'];
    final expiresIn = payload['expires_in'];
    DateTime? expiresAt;
    if (expiresAtEpoch is num) {
      expiresAt = DateTime.fromMillisecondsSinceEpoch(
        expiresAtEpoch.toInt() * 1000,
        isUtc: true,
      );
    } else if (expiresIn is num && expiresIn.isFinite && expiresIn > 0) {
      expiresAt = DateTime.now().toUtc().add(
            Duration(seconds: expiresIn.toInt()),
          );
    }
    if (expiresAt == null) {
      throw const SupabaseAuthException('Expiration de session invalide.');
    }

    return AuthCredentials(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
    );
  }

  void _validateCredentials(String email, String password) {
    final normalizedEmail = email.trim();
    if (!normalizedEmail.contains('@') ||
        normalizedEmail.startsWith('@') ||
        normalizedEmail.endsWith('@')) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    if (password.length < 8) {
      throw const SupabaseAuthException('Le mot de passe doit contenir au moins 8 caractères.');
    }
  }

  void close() => _client.close();
}
).hasMatch(normalizedEmail)) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    if (!RegExp(r'^[0-9]{6,12}
  /// Transient network errors preserve the current refresh token for retry.
  Future<String> requireAccessToken({DateTime? now}) async {
    final credentials = await _tokenStore.read();
    if (credentials == null) {
      throw const SupabaseAuthException('Connexion requise.');
    }
    if (!credentials.isAccessTokenExpired(now: now)) {
      return credentials.accessToken;
    }

    try {
      final payload = await _send(
        'token',
        query: {'grant_type': 'refresh_token'},
        body: {'refresh_token': credentials.refreshToken},
      );
      final refreshed = _credentialsFrom(payload);
      if (refreshed == null) {
        throw const SupabaseAuthException('Réponse de renouvellement invalide.');
      }
      await _tokenStore.save(refreshed);
      return refreshed.accessToken;
    } on SupabaseAuthException catch (error) {
      if (error.statusCode == 400 ||
          error.statusCode == 401 ||
          error.statusCode == 403) {
        await _tokenStore.clear();
      }
      rethrow;
    }
  }

  /// Clears local credentials even if the device is offline. The return value
  /// indicates whether Supabase also confirmed remote revocation.
  Future<bool> signOut() async {
    final credentials = await _tokenStore.read();
    if (credentials == null) return true;

    var revokedRemotely = false;
    try {
      await _send(
        'logout',
        bearerToken: credentials.accessToken,
      );
      revokedRemotely = true;
    } on Exception {
      // Local sign-out must remain possible while offline.
    } finally {
      await _tokenStore.clear();
    }
    return revokedRemotely;
  }

  Future<Map<String, dynamic>> _send(
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{..._headers};
    if (bearerToken != null) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }

    late final http.Response response;
    try {
      final request = http.Request('POST', _authUri(path, query))
        ..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service d’authentification ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de joindre le service d’authentification.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = _decodeError(response.bodyBytes);
      throw SupabaseAuthException(
        error.message,
        statusCode: response.statusCode,
        code: error.code,
      );
    }
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('Expected JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const SupabaseAuthException('Réponse Supabase invalide.');
    } on TypeError {
      throw const SupabaseAuthException('Structure de réponse Supabase invalide.');
    }
  }

  ({String message, String? code}) _decodeError(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final message = map['msg'] ?? map['message'] ?? map['error_description'];
        final code = map['code'] ?? map['error'];
        if (message is String && message.trim().isNotEmpty) {
          return (
            message: _safeMessage(message),
            code: code is String ? code : null,
          );
        }
      }
    } on Object {
      // Use a generic error when the response cannot be parsed safely.
    }
    return (message: 'Échec de l’authentification.', code: null);
  }

  String _safeMessage(String value) {
    final normalized = value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    if (normalized.length > 180) return 'Échec de l’authentification.';
    return normalized;
  }

  AuthCredentials? _credentialsFrom(Map<String, dynamic> payload) {
    final accessToken = payload['access_token'];
    final refreshToken = payload['refresh_token'];
    if (accessToken == null && refreshToken == null) return null;
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      throw const SupabaseAuthException('Identifiants de session incomplets.');
    }

    final expiresAtEpoch = payload['expires_at'];
    final expiresIn = payload['expires_in'];
    DateTime? expiresAt;
    if (expiresAtEpoch is num) {
      expiresAt = DateTime.fromMillisecondsSinceEpoch(
        expiresAtEpoch.toInt() * 1000,
        isUtc: true,
      );
    } else if (expiresIn is num && expiresIn.isFinite && expiresIn > 0) {
      expiresAt = DateTime.now().toUtc().add(
            Duration(seconds: expiresIn.toInt()),
          );
    }
    if (expiresAt == null) {
      throw const SupabaseAuthException('Expiration de session invalide.');
    }

    return AuthCredentials(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
    );
  }

  void _validateCredentials(String email, String password) {
    final normalizedEmail = email.trim();
    if (!normalizedEmail.contains('@') ||
        normalizedEmail.startsWith('@') ||
        normalizedEmail.endsWith('@')) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    if (password.length < 8) {
      throw const SupabaseAuthException('Le mot de passe doit contenir au moins 8 caractères.');
    }
  }

  void close() => _client.close();
}
).hasMatch(normalizedToken)) {
      throw const SupabaseAuthException('Le code de vérification est invalide.');
    }
    if (newPassword.length < 8 || newPassword.length > 128) {
      throw const SupabaseAuthException('Le nouveau mot de passe doit contenir entre 8 et 128 caractères.');
    }
    final payload = await _send('verify', body: {
      'type': 'recovery',
      'email': normalizedEmail,
      'token': normalizedToken,
    });
    final credentials = _credentialsFrom(payload);
    if (credentials == null) {
      throw const SupabaseAuthException('Le code est invalide ou expiré.');
    }
    await _tokenStore.save(credentials);
    late final http.Response response;
    try {
      final request = http.Request('PUT', _authUri('user'))
        ..headers.addAll({
          ..._headers,
          'Authorization': 'Bearer ${credentials.accessToken}',
        })
        ..body = jsonEncode({'password': newPassword});
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service de compte ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de mettre à jour le mot de passe.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = _decodeError(response.bodyBytes);
      throw SupabaseAuthException(error.message, statusCode: response.statusCode, code: error.code);
    }
  }

  /// Returns a valid access token, refreshing it before expiry.
  /// Transient network errors preserve the current refresh token for retry.
  Future<String> requireAccessToken({DateTime? now}) async {
    final credentials = await _tokenStore.read();
    if (credentials == null) {
      throw const SupabaseAuthException('Connexion requise.');
    }
    if (!credentials.isAccessTokenExpired(now: now)) {
      return credentials.accessToken;
    }

    try {
      final payload = await _send(
        'token',
        query: {'grant_type': 'refresh_token'},
        body: {'refresh_token': credentials.refreshToken},
      );
      final refreshed = _credentialsFrom(payload);
      if (refreshed == null) {
        throw const SupabaseAuthException('Réponse de renouvellement invalide.');
      }
      await _tokenStore.save(refreshed);
      return refreshed.accessToken;
    } on SupabaseAuthException catch (error) {
      if (error.statusCode == 400 ||
          error.statusCode == 401 ||
          error.statusCode == 403) {
        await _tokenStore.clear();
      }
      rethrow;
    }
  }

  /// Clears local credentials even if the device is offline. The return value
  /// indicates whether Supabase also confirmed remote revocation.
  Future<bool> signOut() async {
    final credentials = await _tokenStore.read();
    if (credentials == null) return true;

    var revokedRemotely = false;
    try {
      await _send(
        'logout',
        bearerToken: credentials.accessToken,
      );
      revokedRemotely = true;
    } on Exception {
      // Local sign-out must remain possible while offline.
    } finally {
      await _tokenStore.clear();
    }
    return revokedRemotely;
  }

  Future<Map<String, dynamic>> _send(
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{..._headers};
    if (bearerToken != null) {
      headers['Authorization'] = 'Bearer $bearerToken';
    }

    late final http.Response response;
    try {
      final request = http.Request('POST', _authUri(path, query))
        ..headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final streamed = await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw const SupabaseAuthException('Le service d’authentification ne répond pas.');
    } on Exception {
      throw const SupabaseAuthException('Impossible de joindre le service d’authentification.');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = _decodeError(response.bodyBytes);
      throw SupabaseAuthException(
        error.message,
        statusCode: response.statusCode,
        code: error.code,
      );
    }
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('Expected JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      throw const SupabaseAuthException('Réponse Supabase invalide.');
    } on TypeError {
      throw const SupabaseAuthException('Structure de réponse Supabase invalide.');
    }
  }

  ({String message, String? code}) _decodeError(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        final message = map['msg'] ?? map['message'] ?? map['error_description'];
        final code = map['code'] ?? map['error'];
        if (message is String && message.trim().isNotEmpty) {
          return (
            message: _safeMessage(message),
            code: code is String ? code : null,
          );
        }
      }
    } on Object {
      // Use a generic error when the response cannot be parsed safely.
    }
    return (message: 'Échec de l’authentification.', code: null);
  }

  String _safeMessage(String value) {
    final normalized = value.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    if (normalized.length > 180) return 'Échec de l’authentification.';
    return normalized;
  }

  AuthCredentials? _credentialsFrom(Map<String, dynamic> payload) {
    final accessToken = payload['access_token'];
    final refreshToken = payload['refresh_token'];
    if (accessToken == null && refreshToken == null) return null;
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      throw const SupabaseAuthException('Identifiants de session incomplets.');
    }

    final expiresAtEpoch = payload['expires_at'];
    final expiresIn = payload['expires_in'];
    DateTime? expiresAt;
    if (expiresAtEpoch is num) {
      expiresAt = DateTime.fromMillisecondsSinceEpoch(
        expiresAtEpoch.toInt() * 1000,
        isUtc: true,
      );
    } else if (expiresIn is num && expiresIn.isFinite && expiresIn > 0) {
      expiresAt = DateTime.now().toUtc().add(
            Duration(seconds: expiresIn.toInt()),
          );
    }
    if (expiresAt == null) {
      throw const SupabaseAuthException('Expiration de session invalide.');
    }

    return AuthCredentials(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
    );
  }

  void _validateCredentials(String email, String password) {
    final normalizedEmail = email.trim();
    if (!normalizedEmail.contains('@') ||
        normalizedEmail.startsWith('@') ||
        normalizedEmail.endsWith('@')) {
      throw const SupabaseAuthException('Adresse e-mail invalide.');
    }
    if (password.length < 8) {
      throw const SupabaseAuthException('Le mot de passe doit contenir au moins 8 caractères.');
    }
  }

  void close() => _client.close();
}
