// Pre-Award tab -> "Move to Award" button (MyEligibilityChecksController.moveToAward)
@IsTest
private class MoveToAwardTest {

    private static Proposal__c createProposal(String budgetStatus, String docsStatus) {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        update new Proposal__c(
            Id = proposal.Id,
            Proposal_Status__c = 'Interview',
            Budget_Revision_Status__c = budgetStatus,
            Pre_Award_Docs_Verification_Status__c = docsStatus
        );
        return proposal;
    }

    private static String status(Id proposalId) {
        return [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposalId].Proposal_Status__c;
    }

    @IsTest
    static void movesAProposalWhoseBudgetIsSubmittedAndDocsAreVerified() {
        Proposal__c proposal = createProposal('Submitted', 'Verified');

        Test.startTest();
        Integer moved = MyEligibilityChecksController.moveToAward(new List<Id>{ proposal.Id });
        Test.stopTest();

        Assert.areEqual(1, moved);
        Assert.areEqual('Award', status(proposal.Id));
    }

    @IsTest
    static void proposalsThatAreNotReadyAreLeftAlone() {
        Proposal__c budgetNotSubmitted = createProposal('Pending', 'Verified');
        Proposal__c docsNotVerified = createProposal('Submitted', 'Submitted');
        Proposal__c ready = createProposal('Submitted', 'Verified');

        Test.startTest();
        Integer moved = MyEligibilityChecksController.moveToAward(
            new List<Id>{ budgetNotSubmitted.Id, docsNotVerified.Id, ready.Id });
        Test.stopTest();

        Assert.areEqual(1, moved);
        Assert.areEqual('Interview', status(budgetNotSubmitted.Id));
        Assert.areEqual('Interview', status(docsNotVerified.Id));
        Assert.areEqual('Award', status(ready.Id));
    }

    @IsTest
    static void nothingReadyIsRejected() {
        Proposal__c proposal = createProposal('Pending', 'Draft');
        try {
            MyEligibilityChecksController.moveToAward(new List<Id>{ proposal.Id });
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
        Assert.areEqual('Interview', status(proposal.Id));
    }

    @IsTest
    static void nothingSelectedIsRejected() {
        try {
            MyEligibilityChecksController.moveToAward(new List<Id>());
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }

    // Pre Award Email: Budget Revision Status = Submitted and Pre-Award Docs Status not yet Verified; the status stays as it is.
    @IsTest
    static void preAwardEmailOnlyAcceptsProposalsWhoseDocsAreNotVerifiedYet() {
        Proposal__c notVerified = createProposal('Submitted', 'Submitted');
        Proposal__c verified = createProposal('Submitted', 'Verified');
        Proposal__c noBudget = createProposal('Pending', 'Submitted');
        update new List<Proposal__c>{
            new Proposal__c(Id = notVerified.Id, Interview_Stage__c = 'Post-Interview', Eligible_For_Post_Interview_Pre_Award__c = 'Approved'),
            new Proposal__c(Id = verified.Id, Interview_Stage__c = 'Post-Interview', Eligible_For_Post_Interview_Pre_Award__c = 'Approved'),
            new Proposal__c(Id = noBudget.Id, Interview_Stage__c = 'Post-Interview', Eligible_For_Post_Interview_Pre_Award__c = 'Approved')
        };

        Test.startTest();
        Integer sent = MyEligibilityChecksController.sendPreAwardTabEmails(new List<Id>{ notVerified.Id, verified.Id, noBudget.Id });
        Test.stopTest();

        Assert.areEqual(1, sent);
        Assert.areEqual('Interview', status(notVerified.Id));
    }
}