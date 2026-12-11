import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'corpus_api.dart';

typedef PreferencesLoader = Future<SharedPreferences> Function();

class CorpusLoadResult {
  const CorpusLoadResult({
    required this.items,
    required this.isFromCache,
  });

  final List<CorpusItem> items;
  final bool isFromCache;
}

/// Loads public corpus entries from the API and keeps the last successful
/// response locally so exploration remains available without connectivity.
class CorpusRepository {
  CorpusRepository({
    required CorpusApi api,
    PreferencesLoader? preferencesLoader,
  })  : _api = api,
        _preferencesLoader =
            preferencesLoader ?? SharedPreferences.getInstance;

  final CorpusApi _api;
  final PreferencesLoader _preferencesLoader;

  Future<List<CorpusLanguage>> listLanguages() async {
    try {
      final languages = await _api.listLanguages();
      try {
        final preferences = await _preferencesLoader();
        await preferences.setString(
          'hlang.corpus.languages.v1',
          jsonEncode(languages.map((language) => language.toJson()).toList()),
        );
      } on Object {
        // The live catalogue remains usable if local persistence fails.
      }
      return languages;
    } on CorpusApiException catch (error) {
      if (error.statusCode != null && error.statusCode! < 500) rethrow;
      final cached = await _readLanguagesCache();
      if (cached == null || cached.isEmpty) rethrow;
      return cached;
    }
  }

  Future<List<CorpusLanguage>?> _readLanguagesCache() async {
    try {
      final preferences = await _preferencesLoader();
      final payload = preferences.getString('hlang.corpus.languages.v1');
      if (payload == null) return null;
      final decoded = jsonDecode(payload);
      if (decoded is! List) return null;
      return decoded
          .map((entry) => CorpusLanguage.fromJson(Map<String, dynamic>.from(entry as Map)))
          .where((language) => language.isActive)
          .toList(growable: false);
    } on Object {
      return null;
    }
  }

  Future<CorpusLoadResult> listItems({
    required String languageCode,
    String query = '',
    int limit = 100,
  }) async {
    try {
      final items = await _api.listItems(
        languageCode: languageCode,
        query: query,
        limit: limit,
      );
      if (query.trim().isEmpty) {
        try {
          await _saveCache(languageCode, items);
        } on Object {
          // A cache write failure must not hide a successful network response.
        }
      }
      return CorpusLoadResult(items: items, isFromCache: false);
    } on CorpusApiException catch (error) {
      final statusCode = error.statusCode;
      if (query.trim().isNotEmpty ||
          (statusCode != null && statusCode < 500)) {
        rethrow;
      }
      final cached = await _readCache(languageCode);
      if (cached == null) rethrow;
      return CorpusLoadResult(items: cached, isFromCache: true);
    }
  }

  
  Future<CorpusItemDetail> getItem(String id) async {
    try {
      final detail = await _api.getItem(id);
      try {
        final preferences = await _preferencesLoader();
        await preferences.setString(
          _detailCacheKey(id),
          jsonEncode(detail.toJson()),
        );
      } on Object {
        // A failed cache write must not hide a successful detail response.
      }
      return detail;
    } on CorpusApiException catch (error) {
      final statusCode = error.statusCode;
      if (statusCode != null && statusCode < 500) rethrow;
      final cached = await _readDetailCache(id);
      if (cached == null) rethrow;
      return cached;
    }
  }

  Future<CorpusItemDetail?> _readDetailCache(String id) async {
    try {
      final preferences = await _preferencesLoader();
      final payload = preferences.getString(_detailCacheKey(id));
      if (payload == null) return null;
      final decoded = jsonDecode(payload);
      return CorpusItemDetail.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
    } on Object {
      return null;
    }
  }

  String _detailCacheKey(String id) => 'hlang.corpus.detail.v1.$id';

  Future<void> _saveCache(
    String languageCode,
    List<CorpusItem> items,
  ) async {
    final preferences = await _preferencesLoader();
    final payload = jsonEncode(items.map((item) => item.toJson()).toList());
    await preferences.setString(_cacheKey(languageCode), payload);
  }

  Future<List<CorpusItem>?> _readCache(String languageCode) async {
    try {
      final preferences = await _preferencesLoader();
      final payload = preferences.getString(_cacheKey(languageCode));
      if (payload == null) return null;
      final decoded = jsonDecode(payload);
      if (decoded is! List) return null;
      return decoded
          .map((entry) => CorpusItem.fromJson(
                Map<String, dynamic>.from(entry as Map),
              ))
          .toList(growable: false);
    } on Object {
      return null;
    }
  }

  String _cacheKey(String languageCode) =>
      'hlang.corpus.cache.v1.$languageCode';

  void close() => _api.close();
}
