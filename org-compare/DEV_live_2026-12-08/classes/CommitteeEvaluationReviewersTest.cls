@IsTest
private class CommitteeEvaluationReviewersTest {

    private static Proposal_Committee__c createCommittee(Id proposalId, String type, String status, Boolean committeeReviewer) {
        Proposal_Committee__c member = new Proposal_Committee__c(
            Proposal__c = proposalId,
            Type__c = type,
            Status__c = status,
            Committee_Reviewer__c = committeeReviewer
        );
        insert member;
        return member;
    }

    @IsTest static void committeeReviewListAlsoIncludesSubmittedCommitteeReviewersOfAnyType() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;

        Proposal_Committee__c member = createCommittee(proposal.Id, 'Member', 'Submitted', false);
        Proposal_Committee__c chairReviewer = createCommittee(proposal.Id, 'Chair', 'Submitted', true);
        Proposal_Committee__c coChairReviewer = createCommittee(proposal.Id, 'Co-chair', 'Submitted', true);
        createCommittee(proposal.Id, 'Chair', 'Submitted', false);          // plain chair - not a committee reviewer
        createCommittee(proposal.Id, 'Co-chair', 'Accepted', true);          // reviewer but not Submitted
        createCommittee(proposal.Id, 'Member', 'Assigned', false);           // member but not Submitted

        // Committee Review list on the Chair/Co-Chair screen
        List<CommitteeEvaluationMatrixController.MemberEvaluationWrapper> committeeList =
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(proposal.Id, 'Member');
        Set<Id> committeeIds = new Set<Id>();
        for (CommitteeEvaluationMatrixController.MemberEvaluationWrapper row : committeeList) {
            committeeIds.add(row.committeeId);
        }
        System.assertEquals(3, committeeIds.size());
        System.assert(committeeIds.contains(member.Id));
        System.assert(committeeIds.contains(chairReviewer.Id));
        System.assert(committeeIds.contains(coChairReviewer.Id));

        // Chair/Co-Chair Review list is unchanged: Chair and Co-chair rows only (Submitted)
        List<CommitteeEvaluationMatrixController.MemberEvaluationWrapper> chairList =
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(proposal.Id, 'Chair');
        System.assertEquals(3, chairList.size());

        // The other variant ('All') does not change either: Chair, Co-chair and Member rows, Submitted only
        System.assertEquals(4, CommitteeEvaluationMatrixController.getCommitteeEvaluations(proposal.Id, 'All').size());
    }

    @IsTest static void answersAndValidationsAndGateStatus() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        Proposal_Committee__c reviewer = createCommittee(proposal.Id, 'Chair', 'Submitted', true);
        insert new Committee_Member_Evaluation__c(
            Proposal_Committee__c = reviewer.Id, Section_Detail__c = 'Impact', Question__c = 'Outcome?', Answer__c = 'Strong'
        );

        List<CommitteeEvaluationMatrixController.MemberEvaluationWrapper> rows =
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(proposal.Id, 'Member');
        System.assertEquals(1, rows.size());
        System.assertEquals(1, rows[0].answers.size());
        System.assertEquals('Strong', rows[0].answers[0].answer);

        System.assertEquals(false, CommitteeEvaluationMatrixController.getDecisionGateStatus(proposal.Id).committeeReviewSubmitted);
        System.assertEquals(false, CommitteeEvaluationMatrixController.getDecisionGateStatus(null).committeeReviewSubmitted);
        System.assertEquals(null, CommitteeEvaluationMatrixController.getFeedbackSummary(null, false));

        Integer errors = 0;
        try {
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(null, 'Member');
        } catch (AuraHandledException e) {
            errors++;
        }
        try {
            CommitteeEvaluationMatrixController.saveCommitteeDecision(proposal.Id, 'Nope', null, null, false);
        } catch (AuraHandledException e) {
            errors++;
        }
        try {
            CommitteeEvaluationMatrixController.saveCommitteeDecision(proposal.Id, 'Reject', null, ' ', false);
        } catch (AuraHandledException e) {
            errors++;
        }
        try {
            CommitteeEvaluationMatrixController.saveCommitteeDecision(proposal.Id, 'Proceed', ' ', null, false);
        } catch (AuraHandledException e) {
            errors++;
        }
        System.assertEquals(4, errors);
    }

    @IsTest static void savesEachDecisionAndBlocksPreInterviewUntilChairsSubmitted() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c rejected = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        Proposal__c proceeding = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        Proposal__c blocked = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        Proposal__c preInterview = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert new List<Proposal__c>{ rejected, proceeding, blocked, preInterview };

        System.assertEquals(null, CommitteeEvaluationMatrixController.saveCommitteeDecision(rejected.Id, 'Reject', null, 'Not suitable', false));
        System.assertEquals(null, CommitteeEvaluationMatrixController.saveCommitteeDecision(proceeding.Id, 'Proceed', 'Committee summary', null, false));

        createCommittee(blocked.Id, 'Chair', 'Rejected', false);
        createCommittee(blocked.Id, 'Co-chair', 'Assigned', false);
        String blockedMessage = CommitteeEvaluationMatrixController.saveCommitteeDecision(blocked.Id, 'Pre-Interview', 'Chair summary', null, true);
        System.assert(blockedMessage.contains('has rejected'), blockedMessage);
        System.assert(blockedMessage.contains('has not submitted'), blockedMessage);

        createCommittee(preInterview.Id, 'Chair', 'Submitted', false);
        System.assertEquals(null, CommitteeEvaluationMatrixController.saveCommitteeDecision(preInterview.Id, 'Pre-Interview', 'Chair summary', null, true));

        Map<Id, Proposal__c> saved = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Status__c, Reason_for_Rejection__c, Committee_Feedback_Summary__c,
                   Chair_Co_Chair_Feedback_Summary__c, Interview_Stage__c
            FROM Proposal__c WHERE Id IN :new Set<Id>{ rejected.Id, proceeding.Id, blocked.Id, preInterview.Id }
        ]);
        System.assertEquals('Rejected', saved.get(rejected.Id).Proposal_Status__c);
        System.assertEquals('Chair/Co-Chair', saved.get(proceeding.Id).Proposal_Status__c);
        System.assertEquals('Committee summary', saved.get(proceeding.Id).Committee_Feedback_Summary__c);
        System.assertEquals('Interview', saved.get(preInterview.Id).Proposal_Status__c);
        System.assertEquals('Chair summary', saved.get(preInterview.Id).Chair_Co_Chair_Feedback_Summary__c);
        System.assertNotEquals('Interview', saved.get(blocked.Id).Proposal_Status__c, 'Blocked proposals are not moved.');
        System.assertEquals('Committee summary', CommitteeEvaluationMatrixController.getFeedbackSummary(proceeding.Id, false));
        System.assertEquals('Chair summary', CommitteeEvaluationMatrixController.getFeedbackSummary(preInterview.Id, true));
    }
}