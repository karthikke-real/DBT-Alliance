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

    // Final Committee Review / Chair/Co-Chair Review decision, taken from the Committee Evaluation
    // Responses screen. The two tabs are separate functionality and write separate decision fields:
    //  - Committee Review tab (isChairStage = false): writes GT_Committee_Evaluation_Response__c -
    //    'Reject' -> 'Reject', else ("Release to chair and co-chair") -> 'Eligible for Chair/Co-Chiar'
    //    (the org's own picklist API name) + Recommended_for_Chair_Co_Chair_Stage__c = 'Yes'.
    //    Proposal_Status__c is NOT set by "Release to chair and co-chair" - moving to the
    //    Chair/Co-Chair tab is a separate bulk action. Feedback text -> Committee_Feedback_Summary__c.
    //  - Chair/Co-Chair Review tab (isChairStage = true): writes GT_Chair_Co_Chair_Decision__c -
    //    'Reject' -> 'Reject', 'Pre-Interview' ("Eligible for Interview" button) -> 'Eligible for
    //    Interview', 'Undecided' -> 'Undecided'. None of these three change Proposal_Status__c /
    //    Interview_Stage__c except Reject (status 'Rejected'), and none apply the Chair/Co-chair
    //    submission gate. Feedback text -> Chair_Co_Chair_Feedback_Summary__c.
    //  - 'Reject' on either tab also sets Reason_for_Rejection__c (required) + status 'Rejected'.
    @AuraEnabled
    public static String saveCommitteeDecision(Id proposalId, String decision, String feedbackSummary, String reasonForRejection, Boolean isChairStage) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }
        if (decision != 'Reject' && decision != 'Proceed' && decision != 'Pre-Interview' && decision != 'Undecided') {
            throw new AuraHandledException('Decision must be Reject, Proceed, Pre-Interview or Undecided.');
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
            // Proposal_Committee__c carries its own Application_Stages__c (set to the Proposal's
            // stage when it was created) - a proposal that has moved stages (e.g. Prelims -> Full)
            // has a separate committee row set per stage. Scope to the Proposal's CURRENT stage only,
            // or Chair/Co-chair members from an earlier stage show up as duplicates here.
            Proposal__c currentProposal = [SELECT Application_Stages__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
            List<String> pending = new List<String>();
            for (Proposal_Committee__c pc : [
                SELECT Commitee_Member_Name__c, Type__c, Status__c
                FROM Proposal_Committee__c
                WHERE Proposal__c = :proposalId
                AND Type__c IN ('Chair', 'Co-chair')
                AND Application_Stages__c = :currentProposal.Application_Stages__c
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
            // Chair/Co-Chair Review tab writes its own decision field - Committee Review's Reject
            // still writes the original field, same as the Release/Undecided split below.
            if (isChairStage == true) {
                toUpdate.GT_Chair_Co_Chair_Decision__c = 'Reject';
            } else {
                toUpdate.GT_Committee_Evaluation_Response__c = 'Reject';
            }
        } else if (decision == 'Pre-Interview') {
            // Chair/Co-Chair Review tab only (filterChairCoChairOnly) - its own decision field,
            // kept separate from the Committee Review tab's GT_Committee_Evaluation_Response__c.
            toUpdate.GT_Chair_Co_Chair_Decision__c = 'Eligible for Interview';
        } else if (decision == 'Undecided') {
            // Available on both tabs now - same field split as Reject above.
            if (isChairStage == true) {
                toUpdate.GT_Chair_Co_Chair_Decision__c = 'Undecided';
            } else {
                toUpdate.GT_Committee_Evaluation_Response__c = 'Undecided';
            }
        } else {
            // API value kept as the org's actual restricted picklist entry (its own typo, not ours) -
            // label shows "Eligible for Chair/Co-Chair". Distinct functionality from the Chair/Co-Chair
            // Review tab's own "Eligible for Interview" decision above - not to be merged with it.
            // Proposal_Status__c is deliberately NOT set here - moving to the Chair/Co-Chair tab is
            // done separately via a bulk action, so single-proposal "Release to chair and co-chair"
            // doesn't move the proposal out of Committee Review on its own.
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

    // Chair/Co-Chair tab -> bulk "Proceed to Schedule Interview": same gate as the single-proposal
    // Pre-Interview decision above (every Chair/Co-chair on the proposal's CURRENT stage must have
    // Submitted first) - a proposal that fails the gate is skipped and reported back, nothing else
    // is touched. Only sets Proposal_Status__c = 'Interview' and Interview_Stage__c = 'Schedule
    // Interview' - GT_Chair_Co_Chair_Decision__c is set separately by the single-proposal
    // "Eligible for Interview" decision above, not by this bulk action.
    @AuraEnabled
    public static BulkProceedResult bulkProceedToScheduleInterview(List<Id> proposalIds) {
        BulkProceedResult result = new BulkProceedResult();
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }

        Map<Id, String> proposalIdDisplayById = new Map<Id, String>();
        for (Proposal__c p : [SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id IN :proposalIds]) {
            proposalIdDisplayById.put(p.Id, p.Proposal_Id__c);
        }

        Map<Id, List<String>> pendingByProposal = new Map<Id, List<String>>();
        for (Proposal_Committee__c pc : [
            SELECT Proposal__c, Commitee_Member_Name__c, Type__c, Status__c,
                   Application_Stages__c, Proposal__r.Application_Stages__c
            FROM Proposal_Committee__c
            WHERE Proposal__c IN :proposalIds
            AND Type__c IN ('Chair', 'Co-chair')
            AND (Status__c != 'Submitted' OR Status__c = null)
        ]) {
            if (pc.Application_Stages__c != pc.Proposal__r.Application_Stages__c) {
                continue; // a committee row from an earlier stage - not relevant to the current gate
            }
            String who = (String.isBlank(pc.Commitee_Member_Name__c) ? 'Unnamed member' : pc.Commitee_Member_Name__c)
                + ' (' + pc.Type__c + ')';
            List<String> pending = pendingByProposal.get(pc.Proposal__c);
            if (pending == null) {
                pending = new List<String>();
                pendingByProposal.put(pc.Proposal__c, pending);
            }
            pending.add(pc.Status__c == 'Rejected' ? who + ' has rejected.' : who + ' has not submitted the review.');
        }

        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id proposalId : proposalIds) {
            List<String> pending = pendingByProposal.get(proposalId);
            if (pending != null && !pending.isEmpty()) {
                BlockedProposal blocked = new BlockedProposal();
                blocked.proposalId = proposalId;
                blocked.proposalIdDisplay = proposalIdDisplayById.get(proposalId);
                blocked.message = String.join(pending, ' ');
                result.blocked.add(blocked);
                continue;
            }
            toUpdate.add(new Proposal__c(
                Id = proposalId,
                Proposal_Status__c = 'Interview',
                Interview_Stage__c = 'Schedule Interview'
            ));
        }

        if (!toUpdate.isEmpty()) {
            try {
                update toUpdate;
            } catch (DmlException e) {
                throw new AuraHandledException('Unable to save: ' + e.getDmlMessage(0));
            }
        }
        result.updatedCount = toUpdate.size();
        return result;
    }

    public class BulkProceedResult {
        @AuraEnabled public Integer updatedCount = 0;
        @AuraEnabled public List<BlockedProposal> blocked = new List<BlockedProposal>();
    }

    // Committee Pack -> bulk "Proceed to Pre-Award": only sets Interview_Stage__c = 'Post-Interview'.
    // The UI only allows selecting proposals already Eligible_For_Post_Interview_Pre_Award__c =
    // 'Approved' (the Pre-Award Eligibility column), so no further gate is applied here.
    @AuraEnabled
    public static Integer bulkProceedToPreAward(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id proposalId : proposalIds) {
            toUpdate.add(new Proposal__c(Id = proposalId, Interview_Stage__c = 'Post-Interview'));
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save: ' + e.getDmlMessage(0));
        }
        return toUpdate.size();
    }

    // Committee Review tab -> bulk "Move to Chair/Co-Chair": only sets Proposal_Status__c =
    // 'Chair/Co-Chair'. The UI only allows selecting proposals already
    // GT_Committee_Evaluation_Response__c = 'Eligible for Chair/Co-Chiar' (the "Eligible for
    // Chair/Co-Chair" decision), so no further gate is applied here.
    @AuraEnabled
    public static Integer bulkMoveToChairCoChair(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id proposalId : proposalIds) {
            toUpdate.add(new Proposal__c(Id = proposalId, Proposal_Status__c = 'Chair/Co-Chair'));
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save: ' + e.getDmlMessage(0));
        }
        return toUpdate.size();
    }

    public class BlockedProposal {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalIdDisplay;
        @AuraEnabled public String message;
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