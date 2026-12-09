@IsTest
private class PreInterviewDocsSubmittedHandlerTest {

    private class Fixture {
        Proposal__c proposal;
        List<Applicant_Proposal_Association__c> apas = new List<Applicant_Proposal_Association__c>();
    }

    private static Fixture createFixture(Integer apaCount, Boolean markPrimary) {
        Fixture f = new Fixture();
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Grants_Team_Members__c member = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = UserInfo.getUserId());
        insert member;
        f.proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert f.proposal;
        // the proposal's own response record for the member (normally created on proposal insert)
        List<Grants_Team_Response__c> responses = [SELECT Id FROM Grants_Team_Response__c WHERE Proposal__c = :f.proposal.Id];
        Grants_Team_Response__c response = responses.isEmpty()
            ? new Grants_Team_Response__c(Proposal__c = f.proposal.Id)
            : responses[0];
        response.Grants_Team_Members__c = member.Id;
        response.Primary_GT__c = markPrimary;
        upsert response;
        for (Integer i = 0; i < apaCount; i++) {
            Contact applicant = new Contact(LastName = 'Applicant ' + i, Email = 'applicant' + i + '@example.com');
            insert applicant;
            f.apas.add(new Applicant_Proposal_Association__c(Proposal__c = f.proposal.Id, Contact__c = applicant.Id, Is_Coordinator__c = i == 0));
        }
        insert f.apas;
        return f;
    }

    private static void submit(Applicant_Proposal_Association__c apa) {
        update new Applicant_Proposal_Association__c(Id = apa.Id, Pre_Interview_Documentation_Submitted__c = true);
    }

    private static Integer taskCount(Id proposalId) {
        return [SELECT COUNT() FROM Task WHERE WhatId = :proposalId AND Subject LIKE 'Pre-Interview documents submitted%'];
    }

    @IsTest
    static void lastApaSubmittingCreatesTaskAndNotificationForThePrimaryGt() {
        Fixture f = createFixture(2, true);
        PreInterviewDocsSubmittedHandler.sentCount = 0;

        Test.startTest();
        submit(f.apas[0]);
        Assert.areEqual(0, taskCount(f.proposal.Id), 'One applicant is still pending.');
        submit(f.apas[1]);
        Test.stopTest();

        Assert.areEqual(1, taskCount(f.proposal.Id));
        Task created = [SELECT OwnerId FROM Task WHERE WhatId = :f.proposal.Id LIMIT 1];
        Assert.areEqual(UserInfo.getUserId(), created.OwnerId);
        Assert.areEqual(1, PreInterviewDocsSubmittedHandler.sentCount);
    }

    @IsTest
    static void withoutAPrimaryGtTheFirstGrantsTeamMemberIsUsed() {
        Fixture f = createFixture(1, false);
        PreInterviewDocsSubmittedHandler.sentCount = 0;

        Test.startTest();
        submit(f.apas[0]);
        Test.stopTest();

        Assert.areEqual(1, taskCount(f.proposal.Id));
        Assert.areEqual(1, PreInterviewDocsSubmittedHandler.sentCount);
    }

    @IsTest
    static void savingAgainDoesNotDuplicateTheOpenTask() {
        Fixture f = createFixture(1, true);
        submit(f.apas[0]);
        update new Applicant_Proposal_Association__c(Id = f.apas[0].Id, Pre_Interview_Documentation_Submitted__c = false);

        Test.startTest();
        submit(f.apas[0]);
        Test.stopTest();

        Assert.areEqual(1, taskCount(f.proposal.Id));
    }

    @IsTest
    static void nothingHappensWithoutAFlagChange() {
        Fixture f = createFixture(1, true);
        PreInterviewDocsSubmittedHandler.sentCount = 0;

        Test.startTest();
        update new Applicant_Proposal_Association__c(Id = f.apas[0].Id, Is_Coordinator__c = false); // flag untouched
        Test.stopTest();

        Assert.areEqual(0, taskCount(f.proposal.Id));
        Assert.areEqual(0, PreInterviewDocsSubmittedHandler.sentCount);
    }
}