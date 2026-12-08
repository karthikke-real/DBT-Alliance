public with sharing class CommitteeEvaluationMatrixController {

    // Only Proposal_Committee__c records whose own Status__c is 'Submitted' are included -
    // mirrors PeerEvaluationMatrixController's "Status__c = 'Submitted'" filter on
    // Reviewer_Mapping__c, applied here to the committee member's own submission status
    // instead.
    // memberGroup 'Chair' -> Proposal_Committee__c.Type__c of Chair or Co-chair (Chair/Co-Chair Review tab).
    // Any other value -> Type__c = Member (Committee Review tab); 'Member' also includes Committee_Reviewer__c = true.
    @AuraEnabled(cacheable=true)
    public static List<MemberEvaluationWrapper> getCommitteeEvaluations(Id proposalId, String memberGroup) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }

        List<String> allowedTypes;
        if (memberGroup == 'Chair') {
            allowedTypes = new List<String>{ 'Chair', 'Co-chair' };
        } else if (memberGroup == 'Member') {
            allowedTypes = new List<String>{ 'Member' };
        } else {
            allowedTypes = new List<String>{ 'Chair', 'Co-chair', 'Member' };
        }

        // Committee Review list of the Chair/Co-Chair screen (memberGroup 'Member') also shows anyone
        // flagged Committee_Reviewer__c, whatever their Type (Chair / Co-chair included) - as long as
        // their evaluation is Submitted.
        List<Boolean> committeeReviewerFlags = memberGroup == 'Member' ? new List<Boolean>{ true } : new List<Boolean>();

        List<Proposal_Committee__c> committeeMembers = [
            SELECT Id, Commitee_Member_Name__c, Status__c, Shortlisted_for_Interview__c, Overall_Score__c, Feedback_to_Applicants__c
            FROM Proposal_Committee__c
            WHERE Proposal__c = :proposalId
            AND Status__c = 'Submitted'
            AND (Type__c IN :allowedTypes OR Committee_Reviewer__c IN :committeeReviewerFlags)
            ORDER BY CreatedDate ASC
        ];

        if (committeeMembers.isEmpty()) {
            return new List<MemberEvaluationWrapper>();
        }

        Set<Id> committeeIds = new Set<Id>();
        for (Proposal_Committee__c pc : committeeMembers) {
            committeeIds.add(pc.Id);
        }

        Map<Id, List<Committee_Member_Evaluation__c>> evaluationsByCommittee = new Map<Id, List<Committee_Member_Evaluation__c>>();
        for (Committee_Member_Evaluation__c cme : [
            SELECT Id, Section_Detail__c, Question__c, Answer__c, Proposal_Committee__c
            FROM Committee_Member_Evaluation__c
            WHERE Proposal_Committee__c IN :committeeIds
            ORDER BY CreatedDate ASC
        ]) {
            if (!evaluationsByCommittee.containsKey(cme.Proposal_Committee__c)) {
                evaluationsByCommittee.put(cme.Proposal_Committee__c, new List<Committee_Member_Evaluation__c>());
            }
            evaluationsByCommittee.get(cme.Proposal_Committee__c).add(cme);
        }

        List<MemberEvaluationWrapper> result = new List<MemberEvaluationWrapper>();
        for (Proposal_Committee__c pc : committeeMembers) {
            List<QuestionAnswerWrapper> answers = new List<QuestionAnswerWrapper>();
            List<Committee_Member_Evaluation__c> evaluations = evaluationsByCommittee.get(pc.Id);
            if (evaluations != null) {
                for (Committee_Member_Evaluation__c cme : evaluations) {
                    answers.add(new QuestionAnswerWrapper(cme.Section_Detail__c, cme.Question__c, cme.Answer__c));
                }
            }
            MemberEvaluationWrapper member = new MemberEvaluationWrapper(pc.Id, pc.Commitee_Member_Name__c, pc.Status__c, answers);
            member.shortlistedForInterview = pc.Shortlisted_for_Interview__c;
            member.overallScore = pc.Overall_Score__c;
            member.feedbackToApplicants = pc.Feedback_to_Applicants__c;
            result.add(member);
        }
        return result;
    }

    // Committee Review tab's Reject/Release buttons are gated on both of these being true -
    // see getDecisionGateStatus. Not used by the Chair/Co-Chair variant of this component.
    @AuraEnabled(cacheable=true)
    public static DecisionGateStatus getDecisionGateStatus(Id proposalId) {
        DecisionGateStatus status = new DecisionGateStatus();
        if (proposalId == null) {
            return status;
        }
        List<Proposal__c> proposals = [
            SELECT Committee_Review_Submitted__c, Peer_Reviewer_Eligibility_Status__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (!proposals.isEmpty()) {
            status.committeeReviewSubmitted = proposals[0].Committee_Review_Submitted__c;
            status.peerReviewerEligibilityStatus = proposals[0].Peer_Reviewer_Eligibility_Status__c;
        }
        return status;
    }

    // Saved summary shown (and overwritten on save) in the Committee Evaluation modal:
    // Committee_Feedback_Summary__c for the Committee Review variant,
    // Chair_Co_Chair_Feedback_Summary__c for the Chair/Co-Chair variant. Not cacheable so a
    // re-open right after a save never shows the stale value.
    @AuraEnabled
    public static String getFeedbackSummary(Id proposalId, Boolean isChairStage) {
        if (proposalId == null) {
            return null;
        }
        List<Proposal__c> proposals = [
            SELECT Committee_Feedback_Summary__c, Chair_Co_Chair_Feedback_Summary__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            return null;
        }
        return isChairStage == true
            ? proposals[0].Chair_Co_Chair_Feedback_Summary__c
            : proposals[0].Committee_Feedback_Summary__c;
    }

    public class DecisionGateStatus {
        @AuraEnabled public Boolean committeeReviewSubmitted = false;
        @AuraEnabled public String peerReviewerEligibilityStatus;
    }

    // Final Committee Review decision, taken from the Committee Evaluation Responses screen:
    //  - 'Reject'  -> Reason_for_Rejection__c (required) + status 'Rejected'.
    //  - Summary text -> Committee_Feedback_Summary__c, or Chair_Co_Chair_Feedback_Summary__c when isChairStage.
    //  - 'Proceed' -> Committee_Feedback_Summary__c (required) + Recommended_for_Chair_Co_Chair_Stage__c = 'Yes'
    //                 + status 'Chair/Co-Chair'.
    // Replaces the old "2 Submitted committee responses -> Chair/Co-Chair" automation.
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

        // Process for Pre-Interview: every Chair / Co-chair on the proposal must have Submitted
        // their review first. Not an error - the blocking reason is returned as a message the
        // UI shows as an information toast, and nothing is saved.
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
        } else if (decision == 'Pre-Interview') {
            toUpdate.Proposal_Status__c = 'Interview';
            toUpdate.Interview_Stage__c = 'Pre-Interview';
        } else {
            toUpdate.Recommended_for_Chair_Co_Chair_Stage__c = 'Yes';
            toUpdate.Proposal_Status__c = 'Chair/Co-Chair';
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save decision: ' + e.getDmlMessage(0));
        }
        return null;
    }

    public class MemberEvaluationWrapper {
        @AuraEnabled public Id committeeId;
        @AuraEnabled public String memberName;
        @AuraEnabled public String status;
        @AuraEnabled public List<QuestionAnswerWrapper> answers;
        @AuraEnabled public String shortlistedForInterview;
        @AuraEnabled public Decimal overallScore;
        @AuraEnabled public String feedbackToApplicants;

        public MemberEvaluationWrapper(Id committeeId, String memberName, String status, List<QuestionAnswerWrapper> answers) {
            this.committeeId = committeeId;
            this.memberName = memberName;
            this.status = status;
            this.answers = answers;
        }
    }

    public class QuestionAnswerWrapper {
        @AuraEnabled public String section;
        @AuraEnabled public String question;
        @AuraEnabled public String answer;

        public QuestionAnswerWrapper(String section, String question, String answer) {
            this.section = section;
            this.question = question;
            this.answer = answer;
        }
    }
}