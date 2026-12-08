@IsTest
private class CommitteeRatingsCompletedHandlerTest {

    private class Fixture {
        Proposal__c proposal;
        List<Proposal_Committee__c> members = new List<Proposal_Committee__c>();
    }

    // conflictStatuses: one committee member per entry
    private static Fixture createFixture(List<String> conflictStatuses, Boolean primaryGt) {
        Fixture f = new Fixture();
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Grants_Team_Members__c gt = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = UserInfo.getUserId());
        insert gt;
        f.proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert f.proposal;
        List<Grants_Team_Response__c> responses = [SELECT Id FROM Grants_Team_Response__c WHERE Proposal__c = :f.proposal.Id];
        Grants_Team_Response__c response = responses.isEmpty()
            ? new Grants_Team_Response__c(Proposal__c = f.proposal.Id)
            : responses[0];
        response.Grants_Team_Members__c = gt.Id;
        response.Primary_GT__c = primaryGt;
        upsert response;
        for (String conflict : conflictStatuses) {
            f.members.add(new Proposal_Committee__c(Proposal__c = f.proposal.Id, Conflict_Status__c = conflict));
        }
        insert f.members;
        return f;
    }

    private static void rate(Proposal_Committee__c member) {
        update new Proposal_Committee__c(Id = member.Id, Committee_Interview_Rating_Submitted__c = true);
    }

    private static Boolean allRated(Id proposalId) {
        return [SELECT All_Committee_Rating_Submitted__c FROM Proposal__c WHERE Id = :proposalId].All_Committee_Rating_Submitted__c == true;
    }

    private static Integer taskCount(Id proposalId) {
        return [SELECT COUNT() FROM Task WHERE WhatId = :proposalId AND Subject LIKE 'Committee interview ratings submitted%'];
    }

    @IsTest
    static void lastNoConflictMemberRatingSetsTheFlagAndAlertsThePrimaryGt() {
        Fixture f = createFixture(new List<String>{ 'No Conflict', 'No Conflict', 'Conflict Exists' }, true);
        CommitteeRatingsCompletedHandler.sentCount = 0;

        Test.startTest();
        rate(f.members[0]);
        Assert.isFalse(allRated(f.proposal.Id), 'One No Conflict member is still pending.');
        Assert.areEqual(0, taskCount(f.proposal.Id));
        rate(f.members[1]); // the member with a conflict never rates
        Test.stopTest();

        Assert.isTrue(allRated(f.proposal.Id));
        Assert.areEqual(1, taskCount(f.proposal.Id));
        Assert.areEqual(UserInfo.getUserId(), [SELECT OwnerId FROM Task WHERE WhatId = :f.proposal.Id LIMIT 1].OwnerId);
        Assert.areEqual(1, CommitteeRatingsCompletedHandler.sentCount);
    }

    @IsTest
    static void withoutAPrimaryGtTheFirstGrantsTeamMemberIsUsed() {
        Fixture f = createFixture(new List<String>{ 'No Conflict' }, false);
        CommitteeRatingsCompletedHandler.sentCount = 0;

        Test.startTest();
        rate(f.members[0]);
        Test.stopTest();

        Assert.isTrue(allRated(f.proposal.Id));
        Assert.areEqual(1, taskCount(f.proposal.Id));
        Assert.areEqual(1, CommitteeRatingsCompletedHandler.sentCount);
    }

    @IsTest
    static void membersWithoutANoConflictAnswerAreNotCounted() {
        Fixture f = createFixture(new List<String>{ 'Conflict Exists', null }, true);
        CommitteeRatingsCompletedHandler.sentCount = 0;

        Test.startTest();
        rate(f.members[0]);
        Test.stopTest();

        Assert.isFalse(allRated(f.proposal.Id), 'No member has No Conflict, so there is nothing to complete.');
        Assert.areEqual(0, taskCount(f.proposal.Id));
        Assert.areEqual(0, CommitteeRatingsCompletedHandler.sentCount);
    }

    @IsTest
    static void aLaterRatingDoesNotAlertAgain() {
        Fixture f = createFixture(new List<String>{ 'No Conflict', 'Conflict Exists' }, true);
        rate(f.members[0]);
        CommitteeRatingsCompletedHandler.sentCount = 0;

        Test.startTest();
        rate(f.members[1]); // flag is already true
        Test.stopTest();

        Assert.areEqual(1, taskCount(f.proposal.Id));
        Assert.areEqual(0, CommitteeRatingsCompletedHandler.sentCount);
    }
}