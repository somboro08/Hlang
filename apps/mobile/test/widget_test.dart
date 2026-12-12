import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/app/hlang_app.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import 'package:continuum_persistence/continuum_persistence.dart';
import 'package:hlang_mobile/core/auth/auth_session_controller.dart';
import 'package:hlang_mobile/core/auth/auth_token_store.dart';
import 'package:hlang_mobile/core/auth/profile_api.dart';
import 'package:hlang_mobile/core/auth/supabase_auth_api.dart';

class _MemorySecureStore implements SecureValueStore {
  @override
  Future<String?> read({required String key}) async => null;
  @override
  Future<void> write({required String key, required String value}) async {}
  @override
  Future<void> delete({required String key}) async {}
}

void main() {
  testWidgets('Hlang opens on its discovery home', (tester) async {
    final repository = DraftRepository(store: InMemoryContinuumStore());
    final draft = DraftSession(
      repository: repository,
      formId: 'test.contribution',
      schema: DraftSchema(version: 1),
      fields: {
        'sourceText': DraftFieldDefinition(id: 'sourceText'),
        'targetText': DraftFieldDefinition(id: 'targetText'),
        'context': DraftFieldDefinition(id: 'context'),
        'exampleSource': DraftFieldDefinition(id: 'exampleSource'),
        'exampleTarget': DraftFieldDefinition(id: 'exampleTarget'),
      },
    );
    final exploreDraft = DraftSession(
      repository: repository,
      formId: 'test.explore',
      schema: DraftSchema(version: 1),
      fields: {
        'languageCode': DraftFieldDefinition(id: 'languageCode'),
        'searchQuery': DraftFieldDefinition(id: 'searchQuery'),
        'categoryFilter': DraftFieldDefinition(id: 'categoryFilter'),
      },
    );
    final autosave = DraftAutosaveController()..register(draft)..register(exploreDraft);
    final tokenStore = AuthTokenStore(secureStore: _MemorySecureStore());
    final authApi = SupabaseAuthApi(
      tokenStore: tokenStore,
      projectUrl: 'https://example.supabase.co',
      publishableKey: 'test-publishable-key',
    );
    final authSession = AuthSessionController(
      authApi: authApi,
      profileApi: AuthProfileApi(tokenStore: tokenStore),
      tokenStore: tokenStore,
    );

    await tester.pumpWidget(HlangApp(
      contributionDraft: draft,
      exploreDraft: exploreDraft,
      autosaveController: autosave,
      authSession: authSession,
    ));
    // The inactive review tab contains a deliberately animated loading indicator.
    // Pump one frame instead of waiting for every ticker in the IndexedStack.
    await tester.pump();

    expect(find.text('Une langue,\nune richesse à découvrir.'), findsOneWidget);
    expect(find.text('Explorer par univers'), findsOneWidget);

    await autosave.dispose(flushPending: false);
  });
}
