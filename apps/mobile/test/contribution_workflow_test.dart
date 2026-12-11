import 'package:flutter_test/flutter_test.dart';
import 'package:hlang_mobile/core/linguistics/contribution_models.dart';
import 'package:hlang_mobile/core/linguistics/contribution_workflow.dart';

void main() {
  group('Audio contribution state machine', () {
    test('accepts the normal review and alignment path', () {
      var status = AudioContributionStatus.pendingUpload;
      status = AudioContributionWorkflow.transition(
        status,
        AudioContributionStatus.uploaded,
      );
      status = AudioContributionWorkflow.transition(
        status,
        AudioContributionStatus.underReview,
      );
      status = AudioContributionWorkflow.transition(
        status,
        AudioContributionStatus.communityVerified,
      );
      status = AudioContributionWorkflow.transition(
        status,
        AudioContributionStatus.alignmentPending,
      );
      status = AudioContributionWorkflow.transition(
        status,
        AudioContributionStatus.textAligned,
      );
      status = AudioContributionWorkflow.transition(
        status,
        AudioContributionStatus.readyForExport,
      );

      expect(status, AudioContributionStatus.readyForExport);
    });

    test('does not allow export before community verification', () {
      expect(
        AudioContributionWorkflow.canTransition(
          AudioContributionStatus.uploaded,
          AudioContributionStatus.readyForExport,
        ),
        isFalse,
      );
      expect(
        () => AudioContributionWorkflow.transition(
          AudioContributionStatus.uploaded,
          AudioContributionStatus.readyForExport,
        ),
        throwsStateError,
      );
    });

    test('allows a rejected recording to be rerecorded through the explicit state', () {
      expect(
        AudioContributionWorkflow.canTransition(
          AudioContributionStatus.needsRerecording,
          AudioContributionStatus.pendingUpload,
        ),
        isTrue,
      );
    });
  });

  group('Review quorum', () {
    const contributorId = 'author-1';

    ReviewVote vote(String reviewer, ReviewDecision decision) => ReviewVote(
          id: 'vote-$reviewer',
          taskId: 'task-1',
          reviewerId: reviewer,
          contributorId: contributorId,
          decision: decision,
        );

    test('requires the configured quorum before resolving', () {
      final tally = ReviewTally.fromVotes(
        votes: [vote('reviewer-1', ReviewDecision.approve)],
        contributorId: contributorId,
        requiredVotes: 2,
      );

      expect(tally.hasQuorum, isFalse);
      expect(tally.outcome, ReviewTaskStatus.inProgress);
    });

    test('accepts a contribution when approvals win the quorum', () {
      final tally = ReviewTally.fromVotes(
        votes: [
          vote('reviewer-1', ReviewDecision.approve),
          vote('reviewer-2', ReviewDecision.approve),
          vote('reviewer-3', ReviewDecision.reject),
        ],
        contributorId: contributorId,
        requiredVotes: 3,
      );

      expect(tally.hasQuorum, isTrue);
      expect(tally.outcome, ReviewTaskStatus.accepted);
    });

    test('rejects duplicate reviewers and mismatched task authors', () {
      expect(
        () => ReviewTally.fromVotes(
          votes: [
            vote('reviewer-1', ReviewDecision.approve),
            vote('reviewer-1', ReviewDecision.reject),
          ],
          contributorId: contributorId,
          requiredVotes: 2,
        ),
        throwsArgumentError,
      );

      expect(
        () => ReviewTally.fromVotes(
          votes: [vote('reviewer-1', ReviewDecision.approve)],
          contributorId: 'different-author',
          requiredVotes: 1,
        ),
        throwsArgumentError,
      );
    });
  });
}
