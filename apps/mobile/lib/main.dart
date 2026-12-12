import 'dart:async';

import 'package:flutter/material.dart';
import 'package:continuum_drafts/continuum_drafts.dart';

import 'app/hlang_app.dart';
import 'core/auth/auth_session_controller.dart';
import 'core/auth/auth_token_store.dart';
import 'core/auth/profile_api.dart';
import 'core/auth/supabase_auth_api.dart';
import 'core/persistence/shared_preferences_store.dart';

DraftSession _createContributionDraft(DraftRepository repository) => DraftSession(
      repository: repository,
      formId: 'hlang.contribution.v1',
      schema: DraftSchema(version: 1),
      fields: {
        'sourceText': DraftFieldDefinition(id: 'sourceText'),
        'lexicalSubmissionRequestId': DraftFieldDefinition(id: 'lexicalSubmissionRequestId'),
        'lexicalSubmissionPending': DraftFieldDefinition(id: 'lexicalSubmissionPending'),
        'lexicalSubmitted': DraftFieldDefinition(id: 'lexicalSubmitted'),
        'targetText': DraftFieldDefinition(id: 'targetText'),
        'context': DraftFieldDefinition(id: 'context'),
        'exampleSource': DraftFieldDefinition(id: 'exampleSource'),
        'exampleTarget': DraftFieldDefinition(id: 'exampleTarget'),
        'audioPath': DraftFieldDefinition(id: 'audioPath'),
        'audioDurationMs': DraftFieldDefinition(id: 'audioDurationMs'),
        'audioSizeBytes': DraftFieldDefinition(id: 'audioSizeBytes'),
        'audioChecksumSha256': DraftFieldDefinition(id: 'audioChecksumSha256'),
        'audioSampleRateHz': DraftFieldDefinition(id: 'audioSampleRateHz'),
        'audioChannels': DraftFieldDefinition(id: 'audioChannels'),
        'audioMimeType': DraftFieldDefinition(id: 'audioMimeType'),
        'audioConsentCommunityPlayback': DraftFieldDefinition(id: 'audioConsentCommunityPlayback'),
        'audioConsentResearch': DraftFieldDefinition(id: 'audioConsentResearch'),
        'audioConsentModelTraining': DraftFieldDefinition(id: 'audioConsentModelTraining'),
        'audioConsentPublicDistribution': DraftFieldDefinition(id: 'audioConsentPublicDistribution'),
        'audioConsentVersion': DraftFieldDefinition(id: 'audioConsentVersion'),
        'audioConsentUpdatedAt': DraftFieldDefinition(id: 'audioConsentUpdatedAt'),
        'audioConsentSyncQueue': DraftFieldDefinition(id: 'audioConsentSyncQueue'),
        'audioUploadId': DraftFieldDefinition(id: 'audioUploadId'),
        'audioUploadState': DraftFieldDefinition(id: 'audioUploadState'),
        'audioContributionId': DraftFieldDefinition(id: 'audioContributionId'),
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

  for (final draft in [contributionDraft, exploreDraft]) {
    try {
      await draft.restore();
    } catch (_) {
      // A damaged snapshot must not prevent the app from opening.
    }
  }

  final tokenStore = AuthTokenStore(
    secureStore: FlutterSecureValueStore(),
  );
  final authApi = SupabaseAuthApi(tokenStore: tokenStore);
  final profileApi = AuthProfileApi(
    tokenStore: tokenStore,
    authApi: authApi,
  );
  final authSession = AuthSessionController(
    authApi: authApi,
    profileApi: profileApi,
    tokenStore: tokenStore,
  );

  // Session restoration is isolated from app startup; an offline Go API must
  // never prevent users from opening the public corpus.
  unawaited(authSession.restore());

  runApp(HlangApp(
    contributionDraft: contributionDraft,
    exploreDraft: exploreDraft,
    autosaveController: autosave,
    authSession: authSession,
  ));
}
