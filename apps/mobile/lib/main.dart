import 'package:flutter/material.dart';
import 'package:continuum_drafts/continuum_drafts.dart';

import 'app/hlang_app.dart';
import 'core/persistence/shared_preferences_store.dart';

DraftSession _createContributionDraft(DraftRepository repository) => DraftSession(
      repository: repository,
      formId: 'hlang.contribution.v1',
      schema: DraftSchema(version: 1),
      fields: {
        'sourceText': DraftFieldDefinition(id: 'sourceText'),
        'targetText': DraftFieldDefinition(id: 'targetText'),
        'context': DraftFieldDefinition(id: 'context'),
        'exampleSource': DraftFieldDefinition(id: 'exampleSource'),
        'exampleTarget': DraftFieldDefinition(id: 'exampleTarget'),
      },
    );

DraftSession _createExploreDraft(DraftRepository repository) => DraftSession(
      repository: repository,
      formId: 'hlang.explore.v1',
      schema: DraftSchema(version: 1),
      fields: {
        'languageCode': DraftFieldDefinition(id: 'languageCode'),
        'searchQuery': DraftFieldDefinition(id: 'searchQuery'),
        'categoryFilter': DraftFieldDefinition(id: 'categoryFilter'),
      },
    );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final store = SharedPreferencesContinuumStore();
  final repository = DraftRepository(store: store);
  final contributionDraft = _createContributionDraft(repository);
  final exploreDraft = _createExploreDraft(repository);
  final autosave = DraftAutosaveController()
    ..register(contributionDraft)
    ..register(exploreDraft);

  // Each feature restores independently: a damaged Explore snapshot must not
  // discard a valid contribution draft (or prevent the app from opening).
  for (final draft in [contributionDraft, exploreDraft]) {
    try {
      await draft.restore();
    } catch (_) {
      // Continuum keeps incompatible/corrupt snapshots isolated to that form.
    }
  }

  runApp(HlangApp(
    contributionDraft: contributionDraft,
    exploreDraft: exploreDraft,
    autosaveController: autosave,
  ));
}
