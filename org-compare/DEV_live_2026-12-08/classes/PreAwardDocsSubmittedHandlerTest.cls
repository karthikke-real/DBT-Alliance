@IsTest
private class PreAwardDocsSubmittedHandlerTest {

    private static Proposal__c createProposal(Boolean markPrimary) {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Grants_Team_Members__c member = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = UserInfo.getUserId());
        insert member;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        List<Grants_Team_Response__c> responses = [SELECT Id FROM Grants_Team_Response__c WHERE Proposal__c = :proposal.Id];
        Grants_Team_Response__c response = responses.isEmpty()
            ? new Grants_Team_Response__c(Proposal__c = proposal.Id)
            : responses[0];
        response.Grants_Team_Members__c = member.Id;
        response.Primary_GT__c = markPrimary;
        upsert response;
        return proposal;
    }

    private static void setStatus(Id proposalId, String status) {
        update new Proposal__c(Id = proposalId, Pre_Award_Docs_Verification_Status__c = status);
    }

    private static Integer taskCount(Id proposalId) {
        return [SELECT COUNT() FROM Task WHERE WhatId = :proposalId AND Subject LIKE 'Pre-Award documents submitted%'];
    }

    @IsTest
    static void submittingCreatesTaskAndNotificationForThePrimaryGt() {
        Proposal__c proposal = createProposal(true);
        PreAwardDocsSubmittedHandler.sentCount = 0;

        Test.startTest();
        setStatus(proposal.Id, 'Submitted');
        Test.stopTest();

        Assert.areEqual(1, taskCount(proposal.Id));
        Assert.areEqual(UserInfo.getUserId(), [SELECT OwnerId FROM Task WHERE WhatId = :proposal.Id LIMIT 1].OwnerId);
        Assert.areEqual(1, PreAwardDocsSubmittedHandler.sentCount);
    }

    @IsTest
    static void withoutAPrimaryGtTheFirstGrantsTeamMemberIsUsed() {
        Proposal__c proposal = createProposal(false);
        PreAwardDocsSubmittedHandler.sentCount = 0;

        Test.startTest();
        setStatus(proposal.Id, 'Submitted');
        Test.stopTest();

        Assert.areEqual(1, taskCount(proposal.Id));
        Assert.areEqual(1, PreAwardDocsSubmittedHandler.sentCount);
    }

    @IsTest
    static void otherStatusChangesDoNothing() {
        Proposal__c proposal = createProposal(true);
        PreAwardDocsSubmittedHandler.sentCount = 0;

        Test.startTest();
        setStatus(proposal.Id, 'Draft');
        setStatus(proposal.Id, 'Verified');
        Test.stopTest();

        Assert.areEqual(0, taskCount(proposal.Id));
        Assert.areEqual(0, PreAwardDocsSubmittedHandler.sentCount);
    }

    @IsTest
    static void resubmittingDoesNotDuplicateTheOpenTask() {
        Proposal__c proposal = createProposal(true);
        setStatus(proposal.Id, 'Submitted');
        setStatus(proposal.Id, 'Return');

        Test.startTest();
        setStatus(proposal.Id, 'Submitted');
        Test.stopTest();

        Assert.areEqual(1, taskCount(proposal.Id));
    }
}