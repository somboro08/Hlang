import 'package:continuum_persistence/continuum_persistence.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Durable key/value adapter for Continuum draft snapshots.
///
/// SharedPreferences is appropriate for small, non-secret drafts. Audio files
/// and large linguistic corpora must use dedicated local/object storage.
class SharedPreferencesContinuumStore implements ContinuumStore {
  static const _prefix = 'hlang.continuum.';
  Future<SharedPreferences> get _preferences => SharedPreferences.getInstance();

  String _key(String key) {
    validateStorageKey(key);
    return '$_prefix$key';
  }

  @override
  Future<String?> read(String key) async {
    return (await _preferences).getString(_key(key));
  }

  @override
  Future<void> write(String key, String value) async {
    final saved = await (await _preferences).setString(_key(key), value);
    if (!saved) {
      throw StateError('SharedPreferences refused to persist the draft.');
    }
  }

  @override
  Future<void> delete(String key) async {
    final removed = await (await _preferences).remove(_key(key));
    if (!removed) {
      // Removing an absent key is already a successful idempotent operation.
      return;
    }
  }

  @override
  Future<void> deleteAll({String? namespace}) async {
    final preferences = await _preferences;
    final prefix = namespace == null ? _prefix : _key(namespace);
    final keys = preferences.getKeys()
        .where((key) => key.startsWith(prefix))
        .toList(growable: false);
    for (final key in keys) {
      await preferences.remove(key);
    }
  }
}
