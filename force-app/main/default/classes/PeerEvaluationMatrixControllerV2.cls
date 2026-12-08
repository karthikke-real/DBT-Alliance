// Collaborative Grants clone of PeerEvaluationMatrixController.saveCommitteeDecision, used only by
// peerEvaluationMatrixV2. Everything else the component needs (peer evaluations, reviewer feedback
// summary) is still read through the original controller, which is left untouched.
// Only difference: the proceed decision moves the proposal from 'Peer Review' to 'Interview'
// (Interview_Stage__c = 'Schedule Interview') instead of to 'Committee Review'.
public with sharing class PeerEvaluationMatrixControllerV2 {

    // Minimum number of Submitted reviewer reviews before the proposal can be processed to Interview.
    private static final Integer REVIEWER_REQUIRED_SUBMISSIONS = 2;

    public class ReviewerGateStatus {
        @AuraEnabled public Boolean reviewersSubmitted = false;
        @AuraEnabled public Integer submittedCount = 0;
        @AuraEnabled public Integer requiredCount = REVIEWER_REQUIRED_SUBMISSIONS;
    }

    // Same records the Peer Evaluation matrix lists: Reviewer_Mapping__c with Status__c = 'Submitted'
    // and Application_Stages__c = 'Full'. Not cacheable so it is always live.
    private static Integer submittedReviewerCount(Id proposalId) {
        return [
            SELECT COUNT() FROM Reviewer_Mapping__c
            WHERE Proposal__c = :proposalId
            AND Status__c = 'Submitted'
            AND Application_Stages__c = 'Full'
        ];
    }

    @AuraEnabled
    public static ReviewerGateStatus getReviewerGateStatus(Id proposalId) {
        ReviewerGateStatus status = new ReviewerGateStatus();
        if (proposalId == null) {
            return status;
        }
        status.submittedCount = submittedReviewerCount(proposalId);
        status.reviewersSubmitted = status.submittedCount >= REVIEWER_REQUIRED_SUBMISSIONS;
        return status;
    }

    @AuraEnabled
    public static void saveCommitteeDecision(Id proposalId, String decision, String rejectionReason, String reviewerFeedbackSummary) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }
        if (decision != 'Reject' && decision != 'ProceedToPreInterview') {
            throw new AuraHandledException('Decision must be Reject or ProceedToPreInterview.');
        }
        if (decision == 'Reject' && String.isBlank(rejectionReason)) {
            throw new AuraHandledException('Reason for Rejection is required.');
        }
        if (decision == 'ProceedToPreInterview' && String.isBlank(reviewerFeedbackSummary)) {
            throw new AuraHandledException('Reviewer Feedback Summary is required.');
        }

        if (decision == 'ProceedToPreInterview') {
            Integer submitted = submittedReviewerCount(proposalId);
            if (submitted < REVIEWER_REQUIRED_SUBMISSIONS) {
                throw new AuraHandledException('At least ' + REVIEWER_REQUIRED_SUBMISSIONS
                    + ' reviewers must submit their review first (submitted so far: ' + submitted + ').');
            }
        }

        Proposal__c toUpdate = new Proposal__c(Id = proposalId);
        if (decision == 'Reject') {
            toUpdate.Proposal_Status__c = 'Rejected';
            toUpdate.Recommended_for_Committee_Review__c = 'No';
            toUpdate.Reason_for_Rejection_before_Committee__c = rejectionReason;
            toUpdate.Reason_for_Rejection__c = rejectionReason;
            if (!String.isBlank(reviewerFeedbackSummary)) {
                toUpdate.Reviewer_Feedback_Summary__c = reviewerFeedbackSummary;
            }
        } else {
            // Peer Review screen: only MARKS the proposal Eligible for Interview (Recommended_for_Committee_Review__c = 'Yes', the same
            // flag the Reject decision sets to 'No'); it no longer moves by itself. A Grants Team member moves it with the bulk
            // 'Move to Interview' button on the Peer Review tab (CollaborativeApplicationsController.bulkMoveToInterview).
            toUpdate.Recommended_for_Committee_Review__c = 'Yes';
            toUpdate.Reviewer_Feedback_Summary__c = reviewerFeedbackSummary;
        }

        try {
            update toUpdate;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save decision: ' + e.getDmlMessage(0));
        }
    }
}