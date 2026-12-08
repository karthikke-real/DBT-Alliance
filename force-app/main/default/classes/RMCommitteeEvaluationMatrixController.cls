public with sharing class RMCommitteeEvaluationMatrixController {

    // memberGroup 'Chair' -> Chair / Co-chair members (Chair/Co-Chair Review tab);
    // anything else -> Committee Reviewers, i.e. Committee_Reviewer__c = true (Committee Review tab).
    // Only Proposal_Committee__c records whose own Status__c is 'Submitted' are included.
    @AuraEnabled(cacheable=true)
    public static List<MemberEvaluationWrapper> getCommitteeEvaluations(Id proposalId, String memberGroup) {
        RMProposalStageService.getRMProposal(proposalId);

        List<Proposal_Committee__c> committeeMembers;
        if (memberGroup == 'Chair') {
            committeeMembers = [
                SELECT Id, Commitee_Member_Name__c, Status__c, Shortlisted_for_Interview__c, Overall_Score__c, Feedback_to_Applicants__c
                FROM Proposal_Committee__c
                WHERE Proposal__c = :proposalId
                AND Status__c = 'Submitted'
                AND Type__c IN ('Chair', 'Co-chair')
                ORDER BY CreatedDate ASC
            ];
        } else {
            committeeMembers = [
                SELECT Id, Commitee_Member_Name__c, Status__c, Shortlisted_for_Interview__c, Overall_Score__c, Feedback_to_Applicants__c
                FROM Proposal_Committee__c
                WHERE Proposal__c = :proposalId
                AND Status__c = 'Submitted'
                AND Committee_Reviewer__c = true
                ORDER BY CreatedDate ASC
            ];
        }
        if (committeeMembers.isEmpty()) {
            return new List<MemberEvaluationWrapper>();
        }

        Map<Id, List<Committee_Member_Evaluation__c>> evaluationsByCommittee = new Map<Id, List<Committee_Member_Evaluation__c>>();
        for (Committee_Member_Evaluation__c cme : [
            SELECT Id, Section_Detail__c, Question__c, Answer__c, Proposal_Committee__c
            FROM Committee_Member_Evaluation__c
            WHERE Proposal_Committee__c IN :new Map<Id, Proposal_Committee__c>(committeeMembers).keySet()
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

    // Committee decision, driven by where the proposal currently is:
    //  Committee Review -> 'Proceed' = Chair/Co-Chair (Committee Feedback Summary required)
    //  Chair/Co-Chair   -> 'Proceed' = Committee Shortlisting
    //  Committee Review -> 'Shortlist' = Committee Shortlisting directly, skipping Chair/Co-Chair
    //                      (Committee Feedback Summary required, saved like the Chair/Co-Chair one)
    //  either           -> 'Reject'  = Rejected (Reason for Rejection required)
    // There is no Interview branch for RM, unlike CommitteeEvaluationMatrixController.
    @AuraEnabled
    public static void saveCommitteeDecision(
        Id proposalId,
        String currentStatus,
        String decision,
        String feedbackSummary,
        String reasonForRejection
    ) {
        if (decision != 'Reject' && decision != 'Proceed' && decision != 'Shortlist') {
            throw new AuraHandledException('Decision must be Reject, Proceed or Shortlist.');
        }
        if (decision == 'Shortlist' && currentStatus != RMProposalStageService.STATUS_COMMITTEE_REVIEW) {
            throw new AuraHandledException('Move to Committee Shortlisting is only available from Committee Review.');
        }
        Proposal__c proposal = RMProposalStageService.getRMProposal(proposalId);
        if (proposal.Proposal_Status__c != currentStatus
            || (currentStatus != RMProposalStageService.STATUS_COMMITTEE_REVIEW
                && currentStatus != RMProposalStageService.STATUS_CHAIR_CO_CHAIR)) {
            throw new AuraHandledException(
                'This proposal is now at "' + proposal.Proposal_Status__c + '" - please refresh and try again.'
            );
        }

        if (decision == 'Reject') {
            RMProposalStageService.reject(proposalId, currentStatus, reasonForRejection);
            return;
        }

        Proposal__c toUpdate = new Proposal__c(Id = proposalId);
        if (decision == 'Shortlist') {
            if (String.isBlank(feedbackSummary)) {
                throw new AuraHandledException('Committee Feedback Summary is required.');
            }
            toUpdate.Chair_Co_Chair_Feedback_Summary__c = feedbackSummary;
            toUpdate.Proposal_Status__c = RMProposalStageService.STATUS_COMMITTEE_SHORTLISTING;
        } else if (currentStatus == RMProposalStageService.STATUS_COMMITTEE_REVIEW) {
            if (String.isBlank(feedbackSummary)) {
                throw new AuraHandledException('Committee Feedback Summary is required.');
            }
            toUpdate.Chair_Co_Chair_Feedback_Summary__c = feedbackSummary;
            toUpdate.Recommended_for_Chair_Co_Chair_Stage__c = 'Yes';
            toUpdate.Proposal_Status__c = RMProposalStageService.STATUS_CHAIR_CO_CHAIR;
        } else {
            if (String.isNotBlank(feedbackSummary)) {
                toUpdate.Chair_Co_Chair_Feedback_Summary__c = feedbackSummary;
            }
            toUpdate.Proposal_Status__c = RMProposalStageService.STATUS_COMMITTEE_SHORTLISTING;
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save decision: ' + e.getDmlMessage(0));
        }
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