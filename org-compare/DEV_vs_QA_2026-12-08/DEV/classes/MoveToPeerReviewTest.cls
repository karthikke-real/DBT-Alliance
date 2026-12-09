// Fellowship Applications > Eligibility Check: the move after the Grants Team marks a proposal Eligible is now a bulk
// button (MyEligibilityChecksController.bulkMoveToPeerReview), no longer automatic.
@IsTest
private class MoveToPeerReviewTest {

    private static Yearly_Schemes__c createScheme() {
        Scheme__c scheme = new Scheme__c(is_Active__c = true);
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id, Is_Active__c = true);
        insert item;
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(Scheme_Items__c = item.Id, Is_Active__c = true);
        insert yearlyScheme;
        return yearlyScheme;
    }

    private static Proposal__c createProposal(Yearly_Schemes__c scheme, String status, String eligibleForPrelim) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Yearly_Scheme__c = scheme.Id,
            Application_Stages__c = 'Prelims',
            Project_Title__c = 'Move to peer review test',
            Keywords__c = 'test');
        insert proposal;
        update new Proposal__c(Id = proposal.Id, Proposal_Status__c = status, Eligible_For_Prelim__c = eligibleForPrelim);
        return proposal;
    }

    // current user's own response on the proposal
    private static Grants_Team_Response__c myResponse(Grants_Team_Members__c member, Proposal__c proposal, String status, String verdict) {
        List<Grants_Team_Response__c> existing = [
            SELECT Id FROM Grants_Team_Response__c WHERE Proposal__c = :proposal.Id AND Grants_Team_Members__c = :member.Id
        ];
        Grants_Team_Response__c response = existing.isEmpty()
            ? new Grants_Team_Response__c(Proposal__c = proposal.Id, Grants_Team_Members__c = member.Id)
            : existing[0];
        response.Status__c = status;
        response.Stage__c = 'Prelims';
        response.Eligible_For_Prelim__c = verdict;
        upsert response;
        return response;
    }

    private static Grants_Team_Members__c currentUserMember(Yearly_Schemes__c scheme) {
        Grants_Team_Members__c member = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = UserInfo.getUserId());
        insert member;
        return member;
    }

    @IsTest
    static void markingEligibleNoLongerMovesTheProposalByItself() {
        Yearly_Schemes__c scheme = createScheme();
        Proposal__c proposal = createProposal(scheme, 'Eligibility Check', null);

        Test.startTest();
        update new Proposal__c(Id = proposal.Id, Eligible_For_Prelim__c = 'Eligible');
        Test.stopTest();

        Assert.areEqual('Eligibility Check', [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Reviewer_Assignment_Logs__c WHERE Proposal__c = :proposal.Id]);
    }

    @IsTest
    static void theButtonMovesSeveralProposalsAndRunsTheReviewerAssignment() {
        Yearly_Schemes__c scheme = createScheme();
        Grants_Team_Members__c member = currentUserMember(scheme);
        Proposal__c first = createProposal(scheme, 'Eligibility Check', 'Eligible');
        Proposal__c second = createProposal(scheme, 'Eligibility Check', 'Eligible');
        myResponse(member, first, 'Submitted', 'Eligible');
        myResponse(member, second, 'Submitted', 'Eligible');

        Test.startTest();
        MyEligibilityChecksController.BulkMoveResult result =
            MyEligibilityChecksController.bulkMoveToPeerReview(new List<Id>{ first.Id, second.Id });
        Test.stopTest();

        Assert.areEqual(2, result.movedCount, String.join(result.errors, ' | '));
        Assert.areEqual(0, result.errors.size());
        Assert.areEqual(2, [SELECT COUNT() FROM Proposal__c WHERE Id IN (:first.Id, :second.Id) AND Proposal_Status__c = 'Prelim Review']);
        // the existing reviewer automation ran for both (it logs every proposal it processes)
        Assert.areEqual(2, [SELECT COUNT() FROM Reviewer_Assignment_Logs__c WHERE Proposal__c IN (:first.Id, :second.Id)]);
    }

    @IsTest
    static void proposalsThatAreNotReadyAreReportedAndLeftAlone() {
        Yearly_Schemes__c scheme = createScheme();
        Grants_Team_Members__c member = currentUserMember(scheme);
        Proposal__c notEligible = createProposal(scheme, 'Eligibility Check', null);
        Proposal__c wrongStatus = createProposal(scheme, 'Shortlisting', 'Eligible');
        Proposal__c conflict = createProposal(scheme, 'Eligibility Check', 'Eligible');
        Proposal__c notMine = createProposal(scheme, 'Eligibility Check', 'Eligible');
        myResponse(member, notEligible, 'Submitted', 'Eligible');
        // another member has not submitted yet, so "all submitted + my verdict Eligible" does not apply
        User other = [SELECT Id FROM User WHERE IsActive = true AND Id != :UserInfo.getUserId() AND UserType = 'Standard' LIMIT 1];
        Grants_Team_Members__c otherMember = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = other.Id);
        insert otherMember;
        myResponse(otherMember, notEligible, 'Pending', 'Pending');
        myResponse(member, wrongStatus, 'Submitted', 'Eligible');
        myResponse(member, conflict, 'Submitted', 'Conflict');
        delete [SELECT Id FROM Grants_Team_Response__c WHERE Proposal__c = :notMine.Id];

        MyEligibilityChecksController.BulkMoveResult result = MyEligibilityChecksController.bulkMoveToPeerReview(
            new List<Id>{ notEligible.Id, wrongStatus.Id, conflict.Id, notMine.Id });

        Assert.areEqual(0, result.movedCount);
        Assert.areEqual(4, result.errors.size());
        Assert.areEqual(0, [SELECT COUNT() FROM Proposal__c WHERE Id IN :new List<Id>{ notEligible.Id, wrongStatus.Id, conflict.Id, notMine.Id }
            AND Proposal_Status__c = 'Prelim Review']);
    }

    // Check Eligibility pop-up: everyone submitted and MY verdict is Eligible - the other member's verdict does not matter
    @IsTest
    static void movesWhenEveryoneSubmittedAndMyVerdictIsEligible() {
        Yearly_Schemes__c scheme = createScheme();
        Grants_Team_Members__c member = currentUserMember(scheme);
        Proposal__c proposal = createProposal(scheme, 'Eligibility Check', null);
        myResponse(member, proposal, 'Submitted', 'Eligible');
        User other = [SELECT Id FROM User WHERE IsActive = true AND Id != :UserInfo.getUserId() AND UserType = 'Standard' LIMIT 1];
        Grants_Team_Members__c otherMember = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = other.Id);
        insert otherMember;
        myResponse(otherMember, proposal, 'Submitted', 'Not Eligible');

        List<MyEligibilityChecksController.EligibilityCheckWrapper> rows = MyEligibilityChecksController.getMyEligibilityChecks();
        Assert.isTrue(rows[0].allMembersSubmitted);

        MyEligibilityChecksController.BulkMoveResult result = MyEligibilityChecksController.bulkMoveToPeerReview(new List<Id>{ proposal.Id });
        Assert.areEqual(1, result.movedCount, String.join(result.errors, ' | '));
        Assert.areEqual('Prelim Review', [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Status__c);
    }

    @IsTest
    static void nothingSelectedIsRejected() {
        try {
            MyEligibilityChecksController.bulkMoveToPeerReview(new List<Id>());
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }

    @IsTest
    static void rowsCarryTheSubTabFigures() {
        Yearly_Schemes__c scheme = createScheme();
        Grants_Team_Members__c member = currentUserMember(scheme);
        Proposal__c proposal = createProposal(scheme, 'Eligibility Check', null);
        myResponse(member, proposal, 'Submitted', 'Eligible');
        // another member's submitted Eligible verdict
        User other = [SELECT Id FROM User WHERE IsActive = true AND Id != :UserInfo.getUserId() AND UserType = 'Standard' LIMIT 1];
        Grants_Team_Members__c otherMember = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = other.Id);
        insert otherMember;
        myResponse(otherMember, proposal, 'Submitted', 'Eligible');

        List<MyEligibilityChecksController.EligibilityCheckWrapper> rows = MyEligibilityChecksController.getMyEligibilityChecks();

        Assert.areEqual(1, rows.size());
        Assert.areEqual(2, rows[0].submittedNonConflictCount);
        Assert.isTrue(rows[0].eligibleFromOthers);
        Assert.areEqual(2, rows[0].requiredResponses);
        Assert.areEqual('Eligible', rows[0].eligibility);
    }
}