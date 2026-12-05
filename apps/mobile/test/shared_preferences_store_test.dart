import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hlang_mobile/core/persistence/shared_preferences_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SharedPreferencesContinuumStore', () {
    late SharedPreferencesContinuumStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = SharedPreferencesContinuumStore();
    });

    test('writes, reads and deletes a draft value', () async {
      await store.write('draft.one', '{"value":"saved"}');

      expect(await store.read('draft.one'), '{"value":"saved"}');

      await store.delete('draft.one');
      expect(await store.read('draft.one'), isNull);
    });

    test('delete is idempotent for missing keys', () async {
      await expectLater(store.delete('draft.missing'), completes);
    });

    test('deleteAll only removes keys in the requested namespace', () async {
      await store.write('draft.one', 'one');
      await store.write('draft.two', 'two');
      await store.write('other.one', 'other');

      await store.deleteAll(namespace: 'draft');

      expect(await store.read('draft.one'), isNull);
      expect(await store.read('draft.two'), isNull);
      expect(await store.read('other.one'), 'other');
    });

    test('rejects invalid storage keys', () async {
      await expectLater(
        store.write('  ', 'value'),
        throwsArgumentError,
      );
    });
  });
}
