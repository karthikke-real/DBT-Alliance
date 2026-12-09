// Collaborative Applications > Pre-Award tab: Pre Award Email and Move to Award (CollaborativeApplicationsController's own copies)
@IsTest
private class CollaborativePreAwardTest {

    private static Proposal__c createProposal(String budgetStatus, String docsStatus, String recordTypeName) {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordTypeName).getRecordTypeId(),
            Yearly_Scheme__c = scheme.Id,
            Project_Title__c = 'Collaborative pre-award test');
        insert proposal;
        update new Proposal__c(
            Id = proposal.Id,
            Proposal_Status__c = 'Interview',
            Interview_Stage__c = 'Post-Interview',
            Eligible_For_Post_Interview_Pre_Award__c = 'Approved',
            Budget_Revision_Status__c = budgetStatus,
            Pre_Award_Docs_Verification_Status__c = docsStatus
        );
        return proposal;
    }

    private static Proposal__c collaborative(String budgetStatus, String docsStatus) {
        return createProposal(budgetStatus, docsStatus, 'Multi_institutional_Collaborative_Grants_MCG');
    }

    private static String status(Id proposalId) {
        return [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :proposalId].Proposal_Status__c;
    }

    @IsTest
    static void moveToAwardMovesOnlyReadyProposals() {
        Proposal__c ready = collaborative('Submitted', 'Verified');
        Proposal__c budgetNotSubmitted = collaborative('Pending', 'Verified');
        Proposal__c docsNotVerified = collaborative('Submitted', 'Submitted');

        Test.startTest();
        Integer moved = CollaborativeApplicationsController.moveToAward(new List<Id>{ ready.Id, budgetNotSubmitted.Id, docsNotVerified.Id });
        Test.stopTest();

        Assert.areEqual(1, moved);
        Assert.areEqual('Award', status(ready.Id));
        Assert.areEqual('Interview', status(budgetNotSubmitted.Id));
        Assert.areEqual('Interview', status(docsNotVerified.Id));
    }

    @IsTest
    static void moveToAwardIgnoresProposalsThatAreNotCollaborative() {
        Proposal__c fellowship = createProposal('Submitted', 'Verified', 'Early_Career_Fellowship_Basic_ECF');
        try {
            CollaborativeApplicationsController.moveToAward(new List<Id>{ fellowship.Id });
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
        Assert.areEqual('Interview', status(fellowship.Id));
    }

    @IsTest
    static void nothingSelectedIsRejected() {
        try {
            CollaborativeApplicationsController.moveToAward(new List<Id>());
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
        try {
            CollaborativeApplicationsController.sendPreAwardTabEmails(new List<Id>());
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
    }

    // Pre Award Email: Budget Revision Status = Submitted and Pre-Award Docs Status not yet Verified; the status stays as it is.
    @IsTest
    static void preAwardEmailOnlyAcceptsProposalsWhoseDocsAreNotVerifiedYet() {
        Proposal__c notVerified = collaborative('Submitted', 'Submitted');
        Proposal__c verified = collaborative('Submitted', 'Verified');
        Proposal__c noBudget = collaborative('Pending', 'Submitted');
        Contact applicant = new Contact(LastName = 'Collab Applicant', Email = 'collab.applicant@example.invalid');
        insert applicant;
        insert new Applicant_Proposal_Association__c(
            Proposal__c = notVerified.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);

        Test.startTest();
        Integer sent = CollaborativeApplicationsController.sendPreAwardTabEmails(new List<Id>{ notVerified.Id, verified.Id, noBudget.Id });
        Test.stopTest();

        Assert.areEqual(1, sent);
        Assert.areEqual('Interview', status(notVerified.Id));
        Assert.isTrue([SELECT Invited_For_Post_Interview_Award__c FROM Proposal__c WHERE Id = :notVerified.Id].Invited_For_Post_Interview_Award__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Notification__c WHERE Contact__c = :applicant.Id AND Title__c = 'Eligible for Post-Interview']);
    }
}