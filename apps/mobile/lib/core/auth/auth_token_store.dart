import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal secure key/value boundary, injectable for deterministic tests.
abstract interface class SecureValueStore {
  Future<String?> read({required String key});
  Future<void> write({required String key, required String value});
  Future<void> delete({required String key});
}

/// Production implementation backed by Android Keystore / iOS Keychain.
class FlutterSecureValueStore implements SecureValueStore {
  FlutterSecureValueStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read({required String key}) => _storage.read(key: key);

  @override
  Future<void> write({required String key, required String value}) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete({required String key}) => _storage.delete(key: key);
}

class AuthCredentials {
  const AuthCredentials({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  bool isAccessTokenExpired({DateTime? now, Duration clockSkew = const Duration(seconds: 30)}) {
    final currentTime = (now ?? DateTime.now()).toUtc();
    return !expiresAt.toUtc().isAfter(currentTime.add(clockSkew));
  }

  Map<String, Object> toJson() => {
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'expires_at': expiresAt.toUtc().toIso8601String(),
      };

  factory AuthCredentials.fromJson(Map<String, dynamic> json) {
    final accessToken = json['access_token'];
    final refreshToken = json['refresh_token'];
    final expiresAt = json['expires_at'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        expiresAt is! String) {
      throw const FormatException('Invalid authentication credentials');
    }
    final parsedExpiry = DateTime.tryParse(expiresAt);
    if (parsedExpiry == null) {
      throw const FormatException('Invalid authentication expiry');
    }
    return AuthCredentials(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: parsedExpiry.toUtc(),
    );
  }
}

/// Stores the complete credential set under one secure-storage key.
///
/// Never pass this data to Continuum drafts, logs, analytics, or ordinary
/// preferences. A single serialized value avoids partially updated token pairs.
class AuthTokenStore {
  AuthTokenStore({required SecureValueStore secureStore})
      : _secureStore = secureStore;

  static const storageKey = 'hlang.auth.credentials.v1';

  final SecureValueStore _secureStore;

  Future<void> save(AuthCredentials credentials) async {
    if (credentials.accessToken.isEmpty ||
        credentials.refreshToken.isEmpty) {
      throw ArgumentError('Authentication tokens must not be empty');
    }
    final payload = jsonEncode(credentials.toJson());
    await _secureStore.write(key: storageKey, value: payload);
  }

  Future<AuthCredentials?> read() async {
    final payload = await _secureStore.read(key: storageKey);
    if (payload == null) return null;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid credential payload');
      }
      return AuthCredentials.fromJson(decoded);
    } on FormatException {
      // Fail closed: malformed credentials are unusable and are discarded.
      await clear();
      return null;
    }
  }

  /// Namespaced secure values for resumable transfers and other ephemeral secrets.
  Future<String?> readSecureValue(String key) =>
      _secureStore.read(key: 'hlang.secure.$key');

  Future<void> writeSecureValue(String key, String value) =>
      _secureStore.write(key: 'hlang.secure.$key', value: value);

  Future<void> deleteSecureValue(String key) =>
      _secureStore.delete(key: 'hlang.secure.$key');

  Future<void> clear() => _secureStore.delete(key: storageKey);
}
