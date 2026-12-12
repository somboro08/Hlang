import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'learning_api.dart';

typedef LearningPreferencesLoader = Future<SharedPreferences> Function();

/// Keeps only successfully published, server-returned learning content for
/// offline reading. Client errors (notably 404) never fall back to stale data.
class LearningRepository {
  LearningRepository({
    required LearningApi api,
    LearningPreferencesLoader? preferencesLoader,
  }) : _api = api,
       _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance;

  final LearningApi _api;
  final LearningPreferencesLoader _preferencesLoader;

  Future<List<LearningUnit>> listUnits({
    required String languageCode,
    String? type,
    String? level,
  }) async {
    final key = 'hlang.learning.units.v1.$languageCode.${type ?? "all"}.${level ?? "all"}';
    try {
      final units = await _api.listUnits(
        languageCode: languageCode,
        type: type,
        level: level,
      );
      await _write(key, jsonEncode(units.map((unit) => unit.toJson()).toList()));
      return units;
    } on LearningApiException catch (error) {
      if (error.statusCode != null && error.statusCode! < 500) rethrow;
      final payload = await _read(key);
      if (payload == null) rethrow;
      final decoded = jsonDecode(payload);
      if (decoded is! List) rethrow;
      return decoded
          .map((entry) => LearningUnit.fromJson(Map<String, dynamic>.from(entry as Map)))
          .toList(growable: false);
    }
  }

  Future<LearningUnit> getUnit({
    required String languageCode,
    required String slug,
  }) async {
    final key = 'hlang.learning.unit.v1.$languageCode.$slug';
    try {
      final unit = await _api.getUnit(languageCode: languageCode, slug: slug);
      await _write(key, jsonEncode(unit.toJson()));
      return unit;
    } on LearningApiException catch (error) {
      if (error.statusCode != null && error.statusCode! < 500) rethrow;
      final payload = await _read(key);
      if (payload == null) rethrow;
      return LearningUnit.fromJson(Map<String, dynamic>.from(jsonDecode(payload) as Map));
    }
  }

  Future<LearningReference> getReference({required String languageCode}) async {
    final key = 'hlang.learning.reference.v1.$languageCode';
    try {
      final reference = await _api.getReference(languageCode: languageCode);
      await _write(key, jsonEncode(reference.toJson()));
      return reference;
    } on LearningApiException catch (error) {
      if (error.statusCode != null && error.statusCode! < 500) rethrow;
      final payload = await _read(key);
      if (payload == null) rethrow;
      return LearningReference.fromJson(Map<String, dynamic>.from(jsonDecode(payload) as Map));
    }
  }

  Future<void> _write(String key, String value) async {
    try {
      final preferences = await _preferencesLoader();
      await preferences.setString(key, value);
    } on Object {
      // Network content remains available even if the cache cannot be written.
    }
  }

  Future<String?> _read(String key) async {
    try {
      final preferences = await _preferencesLoader();
      return preferences.getString(key);
    } on Object {
      return null;
    }
  }

  void close() => _api.close();
}
