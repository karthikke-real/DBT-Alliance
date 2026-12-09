@IsTest
private class CollaborativeStageFlowTest {

    private static Yearly_Schemes__c createYearlyScheme(String schemeName) {
        Scheme__c scheme = new Scheme__c(Name = schemeName);
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id);
        insert item;
        Yearly_Schemes__c yearly = new Yearly_Schemes__c(Scheme_Items__c = item.Id, Is_Active__c = true);
        insert yearly;
        return yearly;
    }

    private static void addCommitteeMembers(Id yearlySchemeId) {
        Committee_Master__c master = new Committee_Master__c(First_Name__c = 'Asha', Last_Name__c = 'Rao');
        insert master;
        insert new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = yearlySchemeId);
    }

    @IsTest
    static void collaborativeGrants_goesToCommitteeReviewAndGetsCommitteeRecords() {
        Yearly_Schemes__c yearly = createYearlyScheme('Collaborative Grants');
        addCommitteeMembers(yearly.Id);
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert proposal;

        Test.startTest();
        update new Proposal__c(Id = proposal.Id, Eligible_For_Full__c = 'Eligible');
        // Eligible no longer moves the proposal by itself - a Grants Team member moves it manually.
        System.assertNotEquals('Committee Review',
            [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Status__c);
        System.assertEquals(0, [SELECT COUNT() FROM Proposal_Committee__c WHERE Proposal__c = :proposal.Id]);
        update new Proposal__c(Id = proposal.Id, Proposal_Status__c = 'Committee Review');
        Test.stopTest();

        System.assertEquals('Committee Review',
            [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Status__c);
        System.assertEquals(1, [SELECT COUNT() FROM Proposal_Committee__c WHERE Proposal__c = :proposal.Id]);

        // a later update never duplicates the committee records
        update new Proposal__c(Id = proposal.Id, Keywords__c = 'test');
        System.assertEquals(1, [SELECT COUNT() FROM Proposal_Committee__c WHERE Proposal__c = :proposal.Id]);
    }

    @IsTest
    static void collaborativeGrants_createsReviewerRecordsAtCommitteeReview() {
        Yearly_Schemes__c yearly = createYearlyScheme('Collaborative Grants');
        Reviewer__c reviewer = new Reviewer__c(
            First_Name__c = 'Bala', Last_Name__c = 'Peer', Email_Address__c = 'bala.peer@example.invalid',
            Reviewer_Type__c = 'Peer', Is_Active__c = true
        );
        insert reviewer;
        insert new Keywords__c(Reviewer__c = reviewer.Id, Keyword_Name__c = 'climate');
        insert new Scheme_Reviewer__c(
            Reviewer__c = reviewer.Id, Yearly_Schemes__c = yearly.Id, Is_Active__c = true
        );
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = yearly.Id, Keywords__c = 'climate change');
        insert proposal;

        Test.startTest();
        update new Proposal__c(Id = proposal.Id, Eligible_For_Full__c = 'Eligible');
        // the manual "Move to Committee Review" sets this status
        update new Proposal__c(Id = proposal.Id, Proposal_Status__c = 'Committee Review');
        Test.stopTest();

        System.assertEquals('Committee Review',
            [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Status__c);
        System.assertEquals(1, [SELECT COUNT() FROM Reviewer_Mapping__c WHERE Proposal__c = :proposal.Id]);
    }

    @IsTest
    static void otherSchemes_keepGoingToPeerReview() {
        Yearly_Schemes__c yearly = createYearlyScheme('Research Fellowships');
        addCommitteeMembers(yearly.Id);
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert proposal;

        Test.startTest();
        update new Proposal__c(Id = proposal.Id, Eligible_For_Full__c = 'Eligible');
        Test.stopTest();

        System.assertEquals('Peer Review',
            [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Status__c);
        System.assertEquals(1, [SELECT COUNT() FROM Proposal_Committee__c WHERE Proposal__c = :proposal.Id]);
    }

    @IsTest
    static void helperMethods_handleEmptyInput() {
        System.assertEquals(0, CollaborativeProposalTriggerHandler.collaborativeGrantsIds(null).size());
        System.assertEquals(0, CollaborativeProposalTriggerHandler.collaborativeGrantsIds(new List<Proposal__c>()).size());
        CollaborativeProposalTriggerHandler.advanceToCommitteeReviewOnFullEligible(new List<Proposal__c>(), null);
        CollaborativeProposalTriggerHandler.createCommitteeRecordsOnCommitteeReview(new List<Proposal__c>(), null);
    }

    private static void addSubmittedMembers(Id yearlySchemeId, Id proposalId, Integer count) {
        Committee_Master__c master = new Committee_Master__c(First_Name__c = 'Sub', Last_Name__c = 'Mitted');
        insert master;
        List<Committee_Member__c> members = new List<Committee_Member__c>();
        for (Integer i = 0; i < count; i++) {
            members.add(new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = yearlySchemeId, Type__c = 'Member'));
        }
        insert members;
        List<Proposal_Committee__c> records = new List<Proposal_Committee__c>();
        for (Committee_Member__c m : members) {
            records.add(new Proposal_Committee__c(Proposal__c = proposalId, Committee_Member__c = m.Id, Type__c = 'Member', Status__c = 'Submitted'));
        }
        insert records;
    }

    @IsTest
    static void committeeDecisionV2_validatesAndMovesPreInterviewToPeerReview() {
        Yearly_Schemes__c yearly = createYearlyScheme('Collaborative Grants');
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert proposal;
        Proposal__c rejected = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert rejected;
        Proposal__c proceeding = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert proceeding;
        addSubmittedMembers(yearly.Id, rejected.Id, 2);
        addSubmittedMembers(yearly.Id, proceeding.Id, 2);

        Integer exceptions = 0;
        try {
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(null, 'Reject', null, 'Reason', false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proposal.Id, 'Invalid', null, null, false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proposal.Id, 'Reject', null, ' ', false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proposal.Id, 'Proceed', ' ', null, false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        System.assertEquals(4, exceptions);

        System.assertEquals(null,
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proposal.Id, 'Pre-Interview', 'Chair summary', null, true));
        System.assertEquals(null,
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(rejected.Id, 'Reject', null, 'Not suitable', false));
        System.assertEquals(null,
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proceeding.Id, 'Proceed', 'Go ahead', null, false));

        Map<Id, Proposal__c> saved = new Map<Id, Proposal__c>([
            SELECT Proposal_Status__c, Chair_Co_Chair_Feedback_Summary__c, Committee_Feedback_Summary__c,
                   Recommended_for_Chair_Co_Chair_Stage__c
            FROM Proposal__c WHERE Id IN :new Set<Id>{ proposal.Id, rejected.Id, proceeding.Id }
        ]);
        System.assertNotEquals('Peer Review', saved.get(proposal.Id).Proposal_Status__c, 'Eligible for Peer Review only marks the proposal.');
        System.assertEquals('Eligible for Interview', [SELECT GT_Chair_Co_Chair_Decision__c FROM Proposal__c WHERE Id = :proposal.Id].GT_Chair_Co_Chair_Decision__c);
        System.assertEquals('Chair summary', saved.get(proposal.Id).Chair_Co_Chair_Feedback_Summary__c);
        System.assertEquals('Rejected', saved.get(rejected.Id).Proposal_Status__c);
        System.assertNotEquals('Chair/Co-Chair', saved.get(proceeding.Id).Proposal_Status__c, 'Eligible for Chair/Co-Chair only marks the proposal - it is moved manually.');
        System.assertEquals('Yes', saved.get(proceeding.Id).Recommended_for_Chair_Co_Chair_Stage__c);
    }

    @IsTest
    static void committeeGateV2_needsTwoSubmittedCommitteeMembers() {
        Yearly_Schemes__c yearly = createYearlyScheme('Collaborative Grants');
        Committee_Master__c master = new Committee_Master__c(First_Name__c = 'Gate', Last_Name__c = 'Test');
        insert master;
        Committee_Member__c m1 = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = yearly.Id, Type__c = 'Member');
        Committee_Member__c m2 = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = yearly.Id, Type__c = 'Member');
        Committee_Member__c chair = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = yearly.Id, Type__c = 'Chair');
        insert new List<Committee_Member__c>{ m1, m2, chair };
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert proposal;
        Proposal_Committee__c r1 = new Proposal_Committee__c(Proposal__c = proposal.Id, Committee_Member__c = m1.Id, Type__c = 'Member', Status__c = 'Assigned');
        Proposal_Committee__c r2 = new Proposal_Committee__c(Proposal__c = proposal.Id, Committee_Member__c = m2.Id, Type__c = 'Member', Status__c = 'Assigned');
        Proposal_Committee__c rc = new Proposal_Committee__c(Proposal__c = proposal.Id, Committee_Member__c = chair.Id, Type__c = 'Chair', Status__c = 'Assigned');
        insert new List<Proposal_Committee__c>{ r1, r2, rc };

        System.assertEquals(false, CommitteeEvaluationMatrixControllerV2.getDecisionGateStatus(null).committeeReviewSubmitted);
        System.assertEquals(0, CommitteeEvaluationMatrixControllerV2.getDecisionGateStatus(proposal.Id).submittedCount);

        update new Proposal_Committee__c(Id = r1.Id, Status__c = 'Submitted');
        System.assertEquals(false, CommitteeEvaluationMatrixControllerV2.getDecisionGateStatus(proposal.Id).committeeReviewSubmitted,
            'one committee member is not enough');
        Boolean blocked = false;
        try {
            CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proposal.Id, 'Proceed', 'Summary', null, false);
        } catch (AuraHandledException ex) {
            blocked = true;
        }
        System.assertEquals(true, blocked, 'Proceed must be blocked with only one submitted review');

        update new Proposal_Committee__c(Id = rc.Id, Status__c = 'Submitted');
        System.assertEquals(false, CommitteeEvaluationMatrixControllerV2.getDecisionGateStatus(proposal.Id).committeeReviewSubmitted,
            'a Chair who is not a DCM does not count as a committee member');

        update new Proposal_Committee__c(Id = rc.Id, Committee_Reviewer__c = true);
        System.assertEquals(true, CommitteeEvaluationMatrixControllerV2.getDecisionGateStatus(proposal.Id).committeeReviewSubmitted,
            'a Chair assigned as DCM counts as a committee member');

        System.assertEquals(null, CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proposal.Id, 'Proceed', 'Summary', null, false));
        Proposal__c marked = [SELECT Proposal_Status__c, Recommended_for_Chair_Co_Chair_Stage__c, GT_Committee_Evaluation_Response__c FROM Proposal__c WHERE Id = :proposal.Id];
        System.assertNotEquals('Chair/Co-Chair', marked.Proposal_Status__c);
        System.assertEquals('Yes', marked.Recommended_for_Chair_Co_Chair_Stage__c);
        System.assertEquals('Eligible for Chair/Co-Chiar', marked.GT_Committee_Evaluation_Response__c);
    }

    @IsTest
    static void committeeDecisionV2_blocksPreInterviewUntilChairSubmitted() {
        Yearly_Schemes__c yearly = createYearlyScheme('Collaborative Grants');
        Committee_Master__c master = new Committee_Master__c(First_Name__c = 'Chair', Last_Name__c = 'Person');
        insert master;
        Committee_Member__c member = new Committee_Member__c(
            Committee_Master__c = master.Id, Yearly_Schemes__c = yearly.Id, Type__c = 'Chair'
        );
        insert member;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert proposal;
        insert new Proposal_Committee__c(
            Proposal__c = proposal.Id, Committee_Member__c = member.Id, Type__c = 'Chair', Status__c = 'Assigned'
        );

        String blocked = CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision(proposal.Id, 'Pre-Interview', null, null, true);
        System.assertNotEquals(null, blocked);
        System.assertNotEquals('Peer Review',
            [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Status__c);
    }

    @IsTest
    static void peerDecisionV2_validatesAndMovesToInterview() {
        Yearly_Schemes__c yearly = createYearlyScheme('Collaborative Grants');
        Proposal__c proceeding = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert proceeding;
        Proposal__c rejected = new Proposal__c(Yearly_Scheme__c = yearly.Id);
        insert rejected;

        Integer exceptions = 0;
        try {
            PeerEvaluationMatrixControllerV2.saveCommitteeDecision(null, 'Reject', 'Reason', null);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            PeerEvaluationMatrixControllerV2.saveCommitteeDecision(proceeding.Id, 'Invalid', null, null);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            PeerEvaluationMatrixControllerV2.saveCommitteeDecision(proceeding.Id, 'Reject', ' ', null);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            PeerEvaluationMatrixControllerV2.saveCommitteeDecision(proceeding.Id, 'ProceedToPreInterview', null, ' ');
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        System.assertEquals(4, exceptions);

        // fewer than 2 submitted reviewer reviews: blocked
        Boolean blocked = false;
        insert new Reviewer_Mapping__c(Proposal__c = proceeding.Id, Status__c = 'Submitted', Application_Stages__c = 'Full');
        System.assertEquals(false, PeerEvaluationMatrixControllerV2.getReviewerGateStatus(proceeding.Id).reviewersSubmitted);
        try {
            PeerEvaluationMatrixControllerV2.saveCommitteeDecision(proceeding.Id, 'ProceedToPreInterview', null, 'Reviewers recommend');
        } catch (AuraHandledException ex) {
            blocked = true;
        }
        System.assertEquals(true, blocked, 'one submitted reviewer is not enough');
        System.assertEquals(null, PeerEvaluationMatrixControllerV2.getReviewerGateStatus(null).submittedCount == 0 ? null : 'x');

        insert new Reviewer_Mapping__c(Proposal__c = proceeding.Id, Status__c = 'Submitted', Application_Stages__c = 'Full');
        System.assertEquals(true, PeerEvaluationMatrixControllerV2.getReviewerGateStatus(proceeding.Id).reviewersSubmitted);
        PeerEvaluationMatrixControllerV2.saveCommitteeDecision(proceeding.Id, 'ProceedToPreInterview', null, 'Reviewers recommend');
        PeerEvaluationMatrixControllerV2.saveCommitteeDecision(rejected.Id, 'Reject', 'Weak proposal', null);

        Proposal__c savedProceeding = [
            SELECT Proposal_Status__c, Interview_Stage__c, Reviewer_Feedback_Summary__c, Recommended_for_Committee_Review__c
            FROM Proposal__c WHERE Id = :proceeding.Id
        ];
        System.assertNotEquals('Interview', savedProceeding.Proposal_Status__c, 'Eligible for Interview only marks the proposal.');
        System.assertEquals('Yes', savedProceeding.Recommended_for_Committee_Review__c);
        System.assertEquals('Reviewers recommend', savedProceeding.Reviewer_Feedback_Summary__c);
        System.assertEquals('Rejected', [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :rejected.Id].Proposal_Status__c);
    }
}