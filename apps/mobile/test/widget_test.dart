import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/app/hlang_app.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import 'package:continuum_persistence/continuum_persistence.dart';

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

    await tester.pumpWidget(HlangApp(contributionDraft: draft, exploreDraft: exploreDraft, autosaveController: autosave));
    await tester.pumpAndSettle();

    expect(find.text('Une langue,\nune richesse à découvrir.'), findsOneWidget);
    expect(find.text('Explorer par univers'), findsOneWidget);

    await autosave.dispose(flushPending: false);
  });
}
