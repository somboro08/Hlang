/// Domain types for audio collection, peer review and temporal alignment.
///
/// Storage keys refer to object storage; audio bytes never belong in the
/// relational database or in these domain objects.
enum AudioContributionStatus {
  pendingUpload,
  uploaded,
  underReview,
  communityVerified,
  alignmentPending,
  textAligned,
  readyForExport,
  rejected,
  needsRerecording,
  quarantined,
}

enum ReviewDecision { approve, reject, needsRevision }

enum ReviewTaskStatus { open, inProgress, accepted, rejected, cancelled, expired }

enum AlignmentStatus { pending, aligned, needsReview, rejected }

enum ConsentPurpose {
  communityPlayback,
  research,
  modelTraining,
  publicDistribution,
}

enum ConsentStatus { pending, granted, withdrawn }

class SpeakerProfile {
  const SpeakerProfile({
    required this.id,
    this.displayName,
    this.preferredLanguageCode,
    this.region,
  });

  final String id;
  final String? displayName;
  final String? preferredLanguageCode;
  final String? region;
}

class SpeakerConsent {
  const SpeakerConsent({
    required this.id,
    required this.speakerId,
    required this.purpose,
    required this.status,
    required this.consentTextVersion,
    this.grantedAt,
    this.withdrawnAt,
  }) : assert(
          status != ConsentStatus.granted || grantedAt != null,
          'Granted consent must have a grant timestamp.',
        ),
       assert(
          status != ConsentStatus.withdrawn || withdrawnAt != null,
          'Withdrawn consent must have a withdrawal timestamp.',
        );

  final String id;
  final String speakerId;
  final ConsentPurpose purpose;
  final ConsentStatus status;
  final String consentTextVersion;
  final DateTime? grantedAt;
  final DateTime? withdrawnAt;
}

class AudioContribution {
  const AudioContribution({
    required this.id,
    required this.speakerId,
    required this.objectKey,
    required this.mimeType,
    required this.fileSizeBytes,
    required this.durationMs,
    this.itemId,
    this.translationId,
    this.contributorId,
    this.sampleRateHz,
    this.channels,
    this.checksumSha256,
    this.status = AudioContributionStatus.uploaded,
  })  : assert(itemId != null || translationId != null),
        assert(fileSizeBytes > 0),
        assert(durationMs > 0),
        assert(sampleRateHz == null || sampleRateHz >= 8000),
        assert(channels == null || (channels >= 1 && channels <= 8));

  final String id;
  final String speakerId;
  final String objectKey;
  final String mimeType;
  final int fileSizeBytes;
  final int durationMs;
  final String? itemId;
  final String? translationId;
  final String? contributorId;
  final int? sampleRateHz;
  final int? channels;
  final String? checksumSha256;
  final AudioContributionStatus status;
}

class ReviewTask {
  const ReviewTask({
    required this.id,
    required this.contributorId,
    required this.requiredVotes,
    this.translationId,
    this.audioContributionId,
    this.status = ReviewTaskStatus.open,
  })  : assert((translationId != null) != (audioContributionId != null)),
        assert(requiredVotes >= 1 && requiredVotes <= 20);

  final String id;
  final String contributorId;
  final int requiredVotes;
  final String? translationId;
  final String? audioContributionId;
  final ReviewTaskStatus status;
}

class ReviewVote {
  const ReviewVote({
    required this.id,
    required this.taskId,
    required this.reviewerId,
    required this.contributorId,
    required this.decision,
    this.comment,
  }) : assert(reviewerId != contributorId, 'Self-review is forbidden.');

  final String id;
  final String taskId;
  final String reviewerId;
  final String contributorId;
  final ReviewDecision decision;
  final String? comment;
}

class AudioSegment {
  const AudioSegment({
    required this.id,
    required this.audioContributionId,
    required this.segmentIndex,
    required this.startMs,
    required this.endMs,
    this.itemId,
    this.text,
    this.languageCode,
    this.alignmentStatus = AlignmentStatus.pending,
  })  : assert(segmentIndex >= 0),
        assert(startMs >= 0),
        assert(endMs > startMs);

  final String id;
  final String audioContributionId;
  final int segmentIndex;
  final int startMs;
  final int endMs;
  final String? itemId;
  final String? text;
  final String? languageCode;
  final AlignmentStatus alignmentStatus;
}
