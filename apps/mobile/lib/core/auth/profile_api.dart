import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api_config.dart';
import 'auth_token_store.dart';
import 'supabase_auth_api.dart';

class AuthenticatedUserProfile {
  const AuthenticatedUserProfile({
    required this.id,
    required this.displayName,
    required this.preferredLocale,
    required this.createdAt,
    this.bio,
    this.avatarUrl,
  });

  final String id;
  final String displayName;
  final String preferredLocale;
  final DateTime createdAt;
  final String? bio;
  final String? avatarUrl;

  factory AuthenticatedUserProfile.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final displayName = json['display_name'];
    final locale = json['preferred_locale'];
    final createdAt = json['created_at'];
    if (id is! String || displayName is! String || locale is! String || createdAt is! String) {
      throw const FormatException('Invalid user profile payload');
    }
    final parsedDate = DateTime.tryParse(createdAt);
    if (parsedDate == null) throw const FormatException('Invalid profile creation date');
    return AuthenticatedUserProfile(
      id: id,
      displayName: displayName,
      preferredLocale: locale,
      createdAt: parsedDate.toUtc(),
      bio: json['bio'] as String?,
      avatarUrl: json['avatar_url'] as String?,
    );
  }
}

class AuthProfileApiException implements Exception {
  const AuthProfileApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class AuthProfileApi {
  AuthProfileApi({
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

  Future<AuthenticatedUserProfile> currentProfile({DateTime? now}) async {
    final credentials = await _tokenStore.read();
    if (credentials == null) {
      throw const AuthProfileApiException('Connexion requise.');
    }
    late final String accessToken;
    try {
      if (_authApi != null) {
        accessToken = await _authApi.requireAccessToken(now: now);
      } else {
        if (credentials.isAccessTokenExpired(now: now)) {
          throw const AuthProfileApiException('Session expirée. Reconnectez-vous.');
        }
        accessToken = credentials.accessToken;
      }
    } on SupabaseAuthException catch (error) {
      throw AuthProfileApiException(error.message, statusCode: error.statusCode);
    }

    late final http.Response response;
    try {
      response = await _client.get(
        _baseUri.resolve('/v1/me'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
      ).timeout(const Duration(seconds: 8));
    } on Exception {
      throw const AuthProfileApiException('Impossible de joindre le serveur Hlang.');
    }

    if (response.statusCode == 401) {
      await _tokenStore.clear();
      throw const AuthProfileApiException('Session invalide. Reconnectez-vous.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const AuthProfileApiException('Ce compte ne peut pas accéder à Hlang.', statusCode: 403);
    }
    if (response.statusCode != 200) {
      throw AuthProfileApiException('Impossible de charger le profil (HTTP ${response.statusCode}).', statusCode: response.statusCode);
    }

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return AuthenticatedUserProfile.fromJson(Map<String, dynamic>.from(decoded as Map));
    } on FormatException {
      throw const AuthProfileApiException('Réponse du profil invalide.');
    } on TypeError {
      throw const AuthProfileApiException('Structure du profil invalide.');
    }
  }

  Future<AuthenticatedUserProfile> updateProfile({
    required String displayName,
    required String bio,
    required String preferredLocale,
  }) async {
    final credentials = await _tokenStore.read();
    if (credentials == null) throw const AuthProfileApiException('Connexion requise.');
    late final String accessToken;
    try {
      if (_authApi != null) {
        accessToken = await _authApi.requireAccessToken();
      } else {
        if (credentials.isAccessTokenExpired()) {
          throw const AuthProfileApiException('Session expirée. Reconnectez-vous.');
        }
        accessToken = credentials.accessToken;
      }
    } on SupabaseAuthException catch (error) {
      throw AuthProfileApiException(error.message, statusCode: error.statusCode);
    }
    late final http.Response response;
    try {
      response = await _client.patch(
        _baseUri.resolve('/v1/me'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $accessToken',
        },
        body: jsonEncode({
          'display_name': displayName.trim(),
          'bio': bio.trim(),
          'preferred_locale': preferredLocale.trim(),
        }),
      ).timeout(const Duration(seconds: 10));
    } on Exception {
      throw const AuthProfileApiException('Impossible de joindre le serveur Hlang.');
    }
    if (response.statusCode == 401) {
      await _tokenStore.clear();
      throw const AuthProfileApiException('Session invalide. Reconnectez-vous.', statusCode: 401);
    }
    if (response.statusCode == 403) {
      throw const AuthProfileApiException('Ce compte ne peut pas modifier son profil.', statusCode: 403);
    }
    if (response.statusCode != 200) {
      throw AuthProfileApiException('Impossible d’enregistrer le profil (HTTP ${response.statusCode}).', statusCode: response.statusCode);
    }
    try {
      return AuthenticatedUserProfile.fromJson(
        Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map),
      );
    } on Object {
      throw const AuthProfileApiException('Réponse du profil invalide.');
    }
  }

  void close() => _client.close();
}
