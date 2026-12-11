import 'contribution_models.dart';

/// Explicit, auditable state transitions for an audio clip.
class AudioContributionWorkflow {
  const AudioContributionWorkflow._();

  static const Map<AudioContributionStatus, Set<AudioContributionStatus>>
      allowedTransitions = {
    AudioContributionStatus.pendingUpload: {
      AudioContributionStatus.uploaded,
      AudioContributionStatus.quarantined,
    },
    AudioContributionStatus.uploaded: {
      AudioContributionStatus.underReview,
      AudioContributionStatus.rejected,
      AudioContributionStatus.quarantined,
    },
    AudioContributionStatus.underReview: {
      AudioContributionStatus.communityVerified,
      AudioContributionStatus.rejected,
      AudioContributionStatus.needsRerecording,
      AudioContributionStatus.quarantined,
    },
    AudioContributionStatus.communityVerified: {
      AudioContributionStatus.alignmentPending,
    },
    AudioContributionStatus.alignmentPending: {
      AudioContributionStatus.textAligned,
      AudioContributionStatus.needsRerecording,
    },
    AudioContributionStatus.textAligned: {
      AudioContributionStatus.readyForExport,
      AudioContributionStatus.needsRerecording,
    },
    AudioContributionStatus.needsRerecording: {
      AudioContributionStatus.pendingUpload,
    },
    AudioContributionStatus.readyForExport: {},
    AudioContributionStatus.rejected: {},
    AudioContributionStatus.quarantined: {},
  };

  static bool canTransition(
    AudioContributionStatus from,
    AudioContributionStatus to,
  ) =>
      allowedTransitions[from]?.contains(to) ?? false;

  static AudioContributionStatus transition(
    AudioContributionStatus from,
    AudioContributionStatus to,
  ) {
    if (!canTransition(from, to)) {
      throw StateError('Invalid audio transition: $from -> $to');
    }
    return to;
  }
}

class ReviewTally {
  const ReviewTally({
    required this.approvals,
    required this.rejections,
    required this.revisionRequests,
    required this.requiredVotes,
  });

  final int approvals;
  final int rejections;
  final int revisionRequests;
  final int requiredVotes;

  int get totalVotes => approvals + rejections + revisionRequests;

  bool get hasQuorum => totalVotes >= requiredVotes;

  ReviewTaskStatus get outcome {
    if (!hasQuorum) return ReviewTaskStatus.inProgress;
    if (approvals > rejections && approvals > revisionRequests) {
      return ReviewTaskStatus.accepted;
    }
    if (rejections > approvals && rejections > revisionRequests) {
      return ReviewTaskStatus.rejected;
    }
    return ReviewTaskStatus.inProgress;
  }

  factory ReviewTally.fromVotes({
    required Iterable<ReviewVote> votes,
    required String contributorId,
    required int requiredVotes,
  }) {
    if (requiredVotes < 1 || requiredVotes > 20) {
      throw ArgumentError.value(requiredVotes, 'requiredVotes');
    }

    final reviewers = <String>{};
    var approvals = 0;
    var rejections = 0;
    var revisionRequests = 0;

    for (final vote in votes) {
      if (vote.contributorId != contributorId) {
        throw ArgumentError('Vote contributor does not match review task.');
      }
      if (vote.reviewerId == contributorId) {
        throw ArgumentError('Self-review is forbidden.');
      }
      if (!reviewers.add(vote.reviewerId)) {
        throw ArgumentError('A reviewer may vote only once per task.');
      }

      switch (vote.decision) {
        case ReviewDecision.approve:
          approvals++;
          break;
        case ReviewDecision.reject:
          rejections++;
          break;
        case ReviewDecision.needsRevision:
          revisionRequests++;
          break;
      }
    }

    return ReviewTally(
      approvals: approvals,
      rejections: rejections,
      revisionRequests: revisionRequests,
      requiredVotes: requiredVotes,
    );
  }
}
