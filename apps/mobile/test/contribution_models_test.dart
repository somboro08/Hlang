import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/linguistics/contribution_models.dart';

void main() {
  group('Hlang audio and review domain', () {
    test('audio can be attached to an item or a translation', () {
      const clip = AudioContribution(
        id: 'clip-1',
        speakerId: 'speaker-1',
        objectKey: 'audio/clip-1.m4a',
        mimeType: 'audio/mp4',
        fileSizeBytes: 2048,
        durationMs: 3200,
        translationId: 'translation-1',
        sampleRateHz: 16000,
        channels: 1,
      );

      expect(clip.translationId, 'translation-1');
      expect(clip.status, AudioContributionStatus.uploaded);
      expect(clip.durationMs, 3200);
    });

    test('consent is scoped to a specific use and can be withdrawn', () {
      final withdrawnAt = DateTime.utc(2026, 12, 11);
      final consent = SpeakerConsent(
        id: 'consent-1',
        speakerId: 'speaker-1',
        purpose: ConsentPurpose.modelTraining,
        status: ConsentStatus.withdrawn,
        consentTextVersion: 'v1',
        grantedAt: DateTime.utc(2026, 12, 1),
        withdrawnAt: withdrawnAt,
      );

      expect(consent.purpose, ConsentPurpose.modelTraining);
      expect(consent.status, ConsentStatus.withdrawn);
      expect(consent.withdrawnAt, withdrawnAt);
    });

    test('review task targets exactly one contribution type', () {
      const translationTask = ReviewTask(
        id: 'task-1',
        contributorId: 'author-1',
        requiredVotes: 2,
        translationId: 'translation-1',
      );
      const audioTask = ReviewTask(
        id: 'task-2',
        contributorId: 'author-2',
        requiredVotes: 3,
        audioContributionId: 'clip-1',
      );

      expect(translationTask.translationId, isNotNull);
      expect(translationTask.audioContributionId, isNull);
      expect(audioTask.audioContributionId, isNotNull);
      expect(audioTask.requiredVotes, 3);
    });

    test('rejects a vote from the contribution author', () {
      expect(
        () => ReviewVote(
          id: 'vote-1',
          taskId: 'task-1',
          reviewerId: 'author-1',
          contributorId: 'author-1',
          decision: ReviewDecision.approve,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('stores temporal alignment in milliseconds', () {
      const segment = AudioSegment(
        id: 'segment-1',
        audioContributionId: 'clip-1',
        segmentIndex: 0,
        startMs: 450,
        endMs: 1780,
        text: 'Exemple transcrit',
        languageCode: 'bba',
        alignmentStatus: AlignmentStatus.aligned,
      );

      expect(segment.endMs - segment.startMs, 1330);
      expect(segment.alignmentStatus, AlignmentStatus.aligned);
    });
  });
}
