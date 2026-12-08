// Collaborative Grants clone of CommitteeEvaluationMatrixController.saveCommitteeDecision, used only
// by committeeEvaluationMatrixV2. Everything else the component needs (evaluations, feedback summary,
// decision gate) is still read through the original controller, which is left untouched.
// Only difference: the Chair/Co-Chair 'Pre-Interview' decision moves the proposal to 'Peer Review'
// instead of 'Interview' (Collaborative Grants goes Chair/Co-Chair -> Peer Review -> Interview).
public with sharing class CommitteeEvaluationMatrixControllerV2 {

    // Same minimum as ProposalCommitteeTriggerHandler.COMMITTEE_REQUIRED_SUBMISSIONS.
    private static final Integer COMMITTEE_REQUIRED_SUBMISSIONS = 2;

    public class DecisionGateStatus {
        @AuraEnabled public Boolean committeeReviewSubmitted = false;
        @AuraEnabled public Integer submittedCount = 0;
        @AuraEnabled public Integer requiredCount = COMMITTEE_REQUIRED_SUBMISSIONS;
    }

    // Number of Submitted committee reviews that count as "Committee member" reviews: Type Member, or a
    // Chair / Co-chair that has been assigned as a Designated Committee Member (Committee_Reviewer__c).
    // A Chair / Co-chair who is not a DCM never counts here.
    private static Integer submittedCommitteeMemberCount(Id proposalId) {
        return [
            SELECT COUNT() FROM Proposal_Committee__c
            WHERE Proposal__c = :proposalId
            AND Status__c = 'Submitted'
            AND (Type__c = 'Member' OR Committee_Reviewer__c = true)
        ];
    }

    // Live gate for the Committee Review screen's Reject / Release buttons: at least 2 committee members
    // must have Submitted. Computed from the Proposal_Committee__c records themselves (not the
    // Proposal__c.Committee_Review_Submitted__c flag, which is never reset once true). Not cacheable.
    @AuraEnabled
    public static DecisionGateStatus getDecisionGateStatus(Id proposalId) {
        DecisionGateStatus status = new DecisionGateStatus();
        if (proposalId == null) {
            return status;
        }
        status.submittedCount = submittedCommitteeMemberCount(proposalId);
        status.committeeReviewSubmitted = status.submittedCount >= COMMITTEE_REQUIRED_SUBMISSIONS;
        return status;
    }

    @AuraEnabled
    public static String saveCommitteeDecision(Id proposalId, String decision, String feedbackSummary, String reasonForRejection, Boolean isChairStage) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }
        if (decision != 'Reject' && decision != 'Proceed' && decision != 'Pre-Interview') {
            throw new AuraHandledException('Decision must be Reject, Proceed or Pre-Interview.');
        }
        if (decision == 'Reject' && String.isBlank(reasonForRejection)) {
            throw new AuraHandledException('Reason for Rejection is required.');
        }
        if (decision == 'Proceed' && String.isBlank(feedbackSummary)) {
            throw new AuraHandledException('Committee Feedback Summary is required.');
        }

        // Committee Review screen (not the Chair/Co-Chair stage): Reject / Proceed need the minimum number
        // of submitted committee member reviews, enforced here as well as in the UI.
        if (isChairStage != true && (decision == 'Reject' || decision == 'Proceed')) {
            Integer submitted = submittedCommitteeMemberCount(proposalId);
            if (submitted < COMMITTEE_REQUIRED_SUBMISSIONS) {
                throw new AuraHandledException('At least ' + COMMITTEE_REQUIRED_SUBMISSIONS
                    + ' committee members must submit their review first (submitted so far: ' + submitted + ').');
            }
        }

        // Every Chair / Co-chair on the proposal must have Submitted their review first. Not an
        // error - the blocking reason is returned as a message the UI shows as an information
        // toast, and nothing is saved.
        if (decision == 'Pre-Interview') {
            List<String> pending = new List<String>();
            for (Proposal_Committee__c pc : [
                SELECT Commitee_Member_Name__c, Type__c, Status__c
                FROM Proposal_Committee__c
                WHERE Proposal__c = :proposalId
                AND Type__c IN ('Chair', 'Co-chair')
                AND (Status__c != 'Submitted' OR Status__c = null)
                ORDER BY CreatedDate ASC
            ]) {
                String who = (String.isBlank(pc.Commitee_Member_Name__c) ? 'Unnamed member' : pc.Commitee_Member_Name__c)
                    + ' (' + pc.Type__c + ')';
                pending.add(pc.Status__c == 'Rejected'
                    ? who + ' has rejected.'
                    : who + ' has not submitted the review.');
            }
            if (!pending.isEmpty()) {
                return String.join(pending, ' ');
            }
        }

        Proposal__c toUpdate = new Proposal__c(Id = proposalId);
        if (!String.isBlank(feedbackSummary)) {
            if (isChairStage == true) {
                toUpdate.Chair_Co_Chair_Feedback_Summary__c = feedbackSummary;
            } else {
                toUpdate.Committee_Feedback_Summary__c = feedbackSummary;
            }
        }
        if (decision == 'Reject') {
            toUpdate.Reason_for_Rejection__c = reasonForRejection;
            toUpdate.Proposal_Status__c = 'Rejected';
            if (isChairStage != true) {
                toUpdate.GT_Committee_Evaluation_Response__c = 'Reject';
            }
        } else if (decision == 'Pre-Interview') {
            // Chair/Co-Chair screen: only MARKS the proposal Eligible for Peer Review - it no longer moves by itself. A Grants Team
            // member moves it with the bulk 'Move to Peer Review' button on the Chair/Co-Chair tab
            // (CollaborativeApplicationsController.bulkMoveToPeerReviewFromChair). The org's restricted picklist has no 'Peer Review'
            // entry, so the existing 'Eligible for Interview' value is the mark; the Collaborative list shows it as 'Eligible for Peer Review'.
            toUpdate.GT_Chair_Co_Chair_Decision__c = 'Eligible for Interview';
        } else {
            // 'Eligible for Chair/Co-Chair' only MARKS the proposal (same as the Fellowship screen): it no longer moves by itself.
            // A Grants Team member moves it with the bulk 'Move to Chair/Co-Chair' button on the Committee Review tab
            // (CollaborativeApplicationsController.bulkMoveToChairCoChair).
            // API value is the org's own restricted picklist entry (its typo, not ours).
            toUpdate.GT_Committee_Evaluation_Response__c = 'Eligible for Chair/Co-Chiar';
            toUpdate.Recommended_for_Chair_Co_Chair_Stage__c = 'Yes';
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save decision: ' + e.getDmlMessage(0));
        }
        return null;
    }
}