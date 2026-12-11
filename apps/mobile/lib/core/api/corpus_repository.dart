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
    } on CorpusApiException {
      if (query.trim().isNotEmpty) rethrow;
      final cached = await _readCache(languageCode);
      if (cached == null) rethrow;
      return CorpusLoadResult(items: cached, isFromCache: true);
    }
  }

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
