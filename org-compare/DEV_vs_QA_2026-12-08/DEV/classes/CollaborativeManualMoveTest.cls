@IsTest
private class CollaborativeManualMoveTest {

    private class Fixture {
        Proposal__c proposal;
        Grants_Team_Response__c response;
    }

    private static Fixture build(String recordTypeDeveloperName, String proposalStatus, String eligibleForFull, String myVerdict) {
        Scheme__c scheme = new Scheme__c(Name = 'Collaborative Grants');
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id);
        insert item;
        Yearly_Schemes__c yearly = new Yearly_Schemes__c(Scheme_Items__c = item.Id, Is_Active__c = true);
        insert yearly;
        Committee_Master__c master = new Committee_Master__c(First_Name__c = 'Asha', Last_Name__c = 'Rao');
        insert master;
        insert new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = yearly.Id);

        Fixture f = new Fixture();
        f.proposal = new Proposal__c(
            Yearly_Scheme__c = yearly.Id,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordTypeDeveloperName).getRecordTypeId(),
            Proposal_Status__c = proposalStatus,
            Application_Stages__c = 'Full');
        insert f.proposal;
        if (eligibleForFull != null) {
            update new Proposal__c(Id = f.proposal.Id, Eligible_For_Full__c = eligibleForFull);
        }
        Grants_Team_Members__c member = new Grants_Team_Members__c(User__c = UserInfo.getUserId(), Yearly_Scheme__c = yearly.Id);
        insert member;
        f.response = new Grants_Team_Response__c(
            Proposal__c = f.proposal.Id, Grants_Team_Members__c = member.Id,
            Status__c = 'Submitted', Stage__c = 'Full', Eligible_For_Full__c = myVerdict);
        insert f.response;
        return f;
    }

    private static String statusOf(Id proposalId) {
        return [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposalId].Proposal_Status__c;
    }

    @IsTest
    static void eligibleProposalDoesNotMoveByItself() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Peer_Eligibility_Check', 'Eligible', 'Eligible');
        System.assertEquals('Peer_Eligibility_Check', statusOf(f.proposal.Id), 'Eligible must not move the proposal automatically.');
        System.assertEquals(0, [SELECT COUNT() FROM Proposal_Committee__c WHERE Proposal__c = :f.proposal.Id]);
    }

    @IsTest
    static void eligibleProposalMovesToCommitteeReviewManually() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Peer_Eligibility_Check', 'Eligible', 'Eligible');
        Test.startTest();
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToCommitteeReview(new List<Id>{ f.proposal.Id });
        Test.stopTest();
        System.assertEquals(1, result.movedCount, String.join(result.errors, ' | '));
        System.assertEquals('Committee Review', statusOf(f.proposal.Id));
        System.assertEquals(1, [SELECT COUNT() FROM Proposal_Committee__c WHERE Proposal__c = :f.proposal.Id],
            'Moving to Committee Review still creates the committee records.');
    }

    @IsTest
    static void myEligibleVerdictWithEveryoneSubmittedIsEnough() {
        Fixture f = build('Multi_institutional_Collaborative_Grants_MCG', 'Peer_Eligibility_Check', null, 'Eligible');
        Test.startTest();
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToCommitteeReview(new List<Id>{ f.proposal.Id });
        Test.stopTest();
        System.assertEquals(1, result.movedCount, String.join(result.errors, ' | '));
        System.assertEquals('Committee Review', statusOf(f.proposal.Id));
    }

    @IsTest
    static void notEligibleProposalIsNotMoved() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Peer_Eligibility_Check', null, 'Not Eligible');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToCommitteeReview(new List<Id>{ f.proposal.Id });
        System.assertEquals(0, result.movedCount);
        System.assertEquals(1, result.errors.size());
        System.assertEquals('Peer_Eligibility_Check', statusOf(f.proposal.Id));
    }

    @IsTest
    static void conflictedMemberCannotMove() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Peer_Eligibility_Check', 'Eligible', 'Conflict');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToCommitteeReview(new List<Id>{ f.proposal.Id });
        System.assertEquals(0, result.movedCount);
        System.assert(result.errors[0].contains('without a conflict'), result.errors[0]);
        System.assertEquals('Peer_Eligibility_Check', statusOf(f.proposal.Id));
    }

    @IsTest
    static void proposalOutsideFaEligibilityIsNotMoved() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Draft', 'Eligible', 'Eligible');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToCommitteeReview(new List<Id>{ f.proposal.Id });
        System.assertEquals(0, result.movedCount);
        System.assert(result.errors[0].contains('no longer at FA Eligibility'), result.errors[0]);
    }

    @IsTest
    static void nonCollaborativeProposalIsRejected() {
        Fixture f = build('Early_Career_Fellowship_Basic_ECF', 'Peer_Eligibility_Check', 'Eligible', 'Eligible');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToCommitteeReview(new List<Id>{ f.proposal.Id });
        System.assertEquals(0, result.movedCount);
        System.assert(result.errors[0].contains('not found'), result.errors[0]);
        System.assertEquals('Peer_Eligibility_Check', statusOf(f.proposal.Id));
    }

    @IsTest
    static void emptySelectionIsRejected() {
        try {
            CollaborativeApplicationsController.bulkMoveToCommitteeReview(new List<Id>());
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void dashboardRowsCarrySubTabFields() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Peer_Eligibility_Check', 'Eligible', 'Eligible');
        List<CollaborativeApplicationsController.EligibilityCheckWrapper> rows = CollaborativeApplicationsController.getMyEligibilityChecks();
        System.assertEquals(1, rows.size());
        System.assertEquals(1, rows[0].submittedNonConflictCount);
        System.assertEquals(false, rows[0].eligibleFromOthers);
        System.assertEquals(true, rows[0].allMembersSubmitted);
        System.assertEquals(2, rows[0].requiredResponses);
        System.assertEquals('Eligible', rows[0].proposalEligibility);
    }

    @IsTest
    static void markedProposalMovesToChairCoChairManually() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Committee Review', 'Eligible', 'Eligible');
        update new Proposal__c(Id = f.proposal.Id, Recommended_for_Chair_Co_Chair_Stage__c = 'Yes');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToChairCoChair(new List<Id>{ f.proposal.Id });
        System.assertEquals(1, result.movedCount, String.join(result.errors, ' | '));
        System.assertEquals('Chair/Co-Chair', statusOf(f.proposal.Id));
    }

    @IsTest
    static void unmarkedOrWrongStageProposalIsNotMovedToChairCoChair() {
        Fixture unmarked = build('Catalytic_Collaborative_Grants_CCG', 'Committee Review', 'Eligible', 'Eligible');
        CollaborativeApplicationsController.BulkMoveResult r1 =
            CollaborativeApplicationsController.bulkMoveToChairCoChair(new List<Id>{ unmarked.proposal.Id });
        System.assertEquals(0, r1.movedCount);
        System.assert(r1.errors[0].contains('not marked Eligible'), r1.errors[0]);
        System.assertEquals('Committee Review', statusOf(unmarked.proposal.Id));

        Fixture wrongStage = build('Catalytic_Collaborative_Grants_CCG', 'Peer_Eligibility_Check', 'Eligible', 'Eligible');
        update new Proposal__c(Id = wrongStage.proposal.Id, Recommended_for_Chair_Co_Chair_Stage__c = 'Yes');
        CollaborativeApplicationsController.BulkMoveResult r2 =
            CollaborativeApplicationsController.bulkMoveToChairCoChair(new List<Id>{ wrongStage.proposal.Id });
        System.assertEquals(0, r2.movedCount);
        System.assert(r2.errors[0].contains('no longer at Committee Review'), r2.errors[0]);
    }

    @IsTest
    static void emptyChairCoChairSelectionIsRejected() {
        try {
            CollaborativeApplicationsController.bulkMoveToChairCoChair(new List<Id>());
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void markedChairProposalMovesToPeerReviewManually() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Chair/Co-Chair', 'Eligible', 'Eligible');
        update new Proposal__c(Id = f.proposal.Id, GT_Chair_Co_Chair_Decision__c = 'Eligible for Interview');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToPeerReviewFromChair(new List<Id>{ f.proposal.Id });
        System.assertEquals(1, result.movedCount, String.join(result.errors, ' | '));
        System.assertEquals('Peer Review', statusOf(f.proposal.Id));
    }

    @IsTest
    static void unmarkedChairProposalIsNotMovedToPeerReview() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Chair/Co-Chair', 'Eligible', 'Eligible');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToPeerReviewFromChair(new List<Id>{ f.proposal.Id });
        System.assertEquals(0, result.movedCount);
        System.assert(result.errors[0].contains('not marked Eligible for Peer Review'), result.errors[0]);
        System.assertEquals('Chair/Co-Chair', statusOf(f.proposal.Id));
        try {
            CollaborativeApplicationsController.bulkMoveToPeerReviewFromChair(new List<Id>());
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void markedPeerReviewProposalMovesToInterviewManually() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Peer Review', 'Eligible', 'Eligible');
        update new Proposal__c(Id = f.proposal.Id, Recommended_for_Committee_Review__c = 'Yes');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToInterview(new List<Id>{ f.proposal.Id });
        System.assertEquals(1, result.movedCount, String.join(result.errors, ' | '));
        Proposal__c saved = [SELECT Proposal_Status__c, Interview_Stage__c FROM Proposal__c WHERE Id = :f.proposal.Id];
        System.assertEquals('Interview', saved.Proposal_Status__c);
        System.assertEquals('Schedule Interview', saved.Interview_Stage__c);
    }

    @IsTest
    static void unmarkedPeerReviewProposalIsNotMovedToInterview() {
        Fixture f = build('Catalytic_Collaborative_Grants_CCG', 'Peer Review', 'Eligible', 'Eligible');
        CollaborativeApplicationsController.BulkMoveResult result =
            CollaborativeApplicationsController.bulkMoveToInterview(new List<Id>{ f.proposal.Id });
        System.assertEquals(0, result.movedCount);
        System.assert(result.errors[0].contains('not marked Eligible for Interview'), result.errors[0]);
        System.assertEquals('Peer Review', statusOf(f.proposal.Id));
        try {
            CollaborativeApplicationsController.bulkMoveToInterview(new List<Id>());
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }
}