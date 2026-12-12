import 'package:flutter_test/flutter_test.dart';
import 'package:continuum_drafts/continuum_drafts.dart';
import 'package:continuum_persistence/continuum_persistence.dart';

void main() {
  group('Hlang contribution draft', () {
    late InMemoryContinuumStore store;
    late DraftRepository repository;
    late DraftAutosaveController autosave;

    DraftSession createSession() => DraftSession(
          repository: repository,
          formId: 'hlang.contribution.v1',
          schema: DraftSchema(version: 1),
          fields: {
            'sourceText': DraftFieldDefinition(id: 'sourceText'),
            'targetText': DraftFieldDefinition(id: 'targetText'),
            'context': DraftFieldDefinition(id: 'context'),
            'exampleSource': DraftFieldDefinition(id: 'exampleSource'),
            'exampleTarget': DraftFieldDefinition(id: 'exampleTarget'),
            'lexicalSubmissionRequestId': DraftFieldDefinition(id: 'lexicalSubmissionRequestId'),
            'lexicalSubmissionPending': DraftFieldDefinition(id: 'lexicalSubmissionPending'),
            'lexicalSubmitted': DraftFieldDefinition(id: 'lexicalSubmitted'),
            'audioUploadId': DraftFieldDefinition(id: 'audioUploadId'),
            'audioUploadState': DraftFieldDefinition(id: 'audioUploadState'),
            'audioContributionId': DraftFieldDefinition(id: 'audioContributionId'),
            'audioConsentCommunityPlayback': DraftFieldDefinition(id: 'audioConsentCommunityPlayback'),
            'audioConsentResearch': DraftFieldDefinition(id: 'audioConsentResearch'),
            'audioConsentModelTraining': DraftFieldDefinition(id: 'audioConsentModelTraining'),
            'audioConsentPublicDistribution': DraftFieldDefinition(id: 'audioConsentPublicDistribution'),
            'audioConsentVersion': DraftFieldDefinition(id: 'audioConsentVersion'),
            'audioConsentUpdatedAt': DraftFieldDefinition(id: 'audioConsentUpdatedAt'),
          },
        );

    setUp(() {
      store = InMemoryContinuumStore();
      repository = DraftRepository(store: store);
      autosave = DraftAutosaveController(
        debounce: Duration.zero,
        minimumInterval: Duration.zero,
      );
    });

    tearDown(() async {
      await autosave.dispose(flushPending: false);
    });

    test('restores the latest contribution fields after a new session', () async {
      final firstSession = createSession();
      autosave.register(firstSession);

      await firstSession.updateFields({
        'sourceText': 'eau',
        'targetText': 'proposition du locuteur',
        'context': 'Utilisé pour parler de l’eau potable.',
        'exampleSource': 'Je bois de l’eau.',
        'exampleTarget': 'Exemple dans la langue cible.',
        'lexicalSubmissionRequestId': 'request-123',
        'lexicalSubmissionPending': true,
        'lexicalSubmitted': false,
        'audioUploadId': 'upload-456',
        'audioUploadState': 'uploaded',
        'audioContributionId': 'audio-contribution-456',
        'audioConsentCommunityPlayback': true,
        'audioConsentResearch': false,
        'audioConsentModelTraining': true,
        'audioConsentPublicDistribution': false,
        'audioConsentVersion': 'audio-consent-v1',
        'audioConsentUpdatedAt': '2026-12-12T00:00:00.000Z',
      });

      final checkpoint = await autosave.checkpointNow();
      expect(checkpoint.failed, isEmpty);
      expect(firstSession.isDirty, isFalse);

      final restoredSession = createSession();
      final snapshot = await restoredSession.restore();

      expect(snapshot, isNotNull);
      expect(restoredSession.values['sourceText'], 'eau');
      expect(restoredSession.values['targetText'], 'proposition du locuteur');
      expect(restoredSession.values['context'], 'Utilisé pour parler de l’eau potable.');
      expect(restoredSession.values['exampleSource'], 'Je bois de l’eau.');
      expect(restoredSession.values['exampleTarget'], 'Exemple dans la langue cible.');
      expect(restoredSession.values['lexicalSubmissionRequestId'], 'request-123');
      expect(restoredSession.values['lexicalSubmissionPending'], isTrue);
      expect(restoredSession.values['lexicalSubmitted'], isFalse);
      expect(restoredSession.values['audioUploadId'], 'upload-456');
      expect(restoredSession.values['audioUploadState'], 'uploaded');
      expect(restoredSession.values['audioContributionId'], 'audio-contribution-456');
      expect(restoredSession.values['audioConsentCommunityPlayback'], isTrue);
      expect(restoredSession.values['audioConsentResearch'], isFalse);
      expect(restoredSession.values['audioConsentModelTraining'], isTrue);
      expect(restoredSession.values['audioConsentPublicDistribution'], isFalse);
      expect(restoredSession.values['audioConsentVersion'], 'audio-consent-v1');
      expect(restoredSession.values['audioConsentUpdatedAt'], '2026-12-12T00:00:00.000Z');
    });

    test('does not persist a draft before any field has been edited', () async {
      final session = createSession();
      autosave.register(session);

      final result = await autosave.checkpointNow();

      expect(result.failed, isEmpty);
      expect(result.saved, isEmpty);
      expect(await repository.load(
        formId: session.formId,
        schema: session.schema,
      ), isNull);
    });

    test('rejects unknown fields without changing the draft', () async {
      final session = createSession();
      autosave.register(session);

      expect(
        () => session.updateField('unknown', 'value'),
        throwsArgumentError,
      );
      expect(session.values, isEmpty);
      expect(session.isDirty, isFalse);
    });
  });
  group('Hlang Explore Continuum draft', () {
    test('restores language, search and category after a fresh session', () async {
      final store = InMemoryContinuumStore();
      final repository = DraftRepository(store: store);
      DraftSession createSession() => DraftSession(
            repository: repository,
            formId: 'hlang.explore.v1',
            schema: DraftSchema(version: 1),
            fields: {
              'languageCode': DraftFieldDefinition(id: 'languageCode'),
              'searchQuery': DraftFieldDefinition(id: 'searchQuery'),
              'categoryFilter': DraftFieldDefinition(id: 'categoryFilter'),
            },
          );

      final first = createSession();
      final autosave = DraftAutosaveController(
        debounce: Duration.zero,
        minimumInterval: Duration.zero,
      )..register(first);
      await first.updateFields({
        'languageCode': 'bba',
        'searchQuery': 'eau',
        'categoryFilter': 'Nature',
      });
      final checkpoint = await autosave.checkpointNow();
      expect(checkpoint.failed, isEmpty);
      await autosave.dispose(flushPending: false);

      final restored = createSession();
      await restored.restore();
      expect(restored.values['languageCode'], 'bba');
      expect(restored.values['searchQuery'], 'eau');
      expect(restored.values['categoryFilter'], 'Nature');
    });
  });

}
