import 'package:flutter/material.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import 'package:continuum_persistence/continuum_persistence.dart';

import 'app/hlang_app.dart';
import 'core/persistence/shared_preferences_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final store = SharedPreferencesContinuumStore();
  final repository = DraftRepository(store: store);
  final contributionDraft = DraftSession(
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
  final autosave = DraftAutosaveController()..register(contributionDraft);

  try {
    await contributionDraft.restore();
  } catch (_) {
    // A damaged or incompatible draft must not prevent the app from opening.
    // The contribution screen will start with an empty session.
  }

  runApp(HlangApp(
    contributionDraft: contributionDraft,
    autosaveController: autosave,
  ));
}
