@IsTest
private class ProposalAwardStatusTest {

    @IsTest
    static void awardSetsAwardDateAndAwardStatusActive() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        System.assertEquals(null, [SELECT Award_Status__c FROM Proposal__c WHERE Id = :prop.Id].Award_Status__c);

        prop.Proposal_Status__c = 'Award';
        update prop;

        Proposal__c saved = [SELECT Award_Date__c, Award_Status__c FROM Proposal__c WHERE Id = :prop.Id];
        System.assertEquals(Date.today(), saved.Award_Date__c);
        System.assertEquals('Active', saved.Award_Status__c);
    }

    @IsTest
    static void awardStatusIsNotSetBeforeAward() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        prop.Proposal_Status__c = 'Interview';
        update prop;
        System.assertEquals(null, [SELECT Award_Status__c FROM Proposal__c WHERE Id = :prop.Id].Award_Status__c);
    }

    @IsTest
    static void editingAnAwardedProposalLeavesAwardStatusAlone() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        prop.Proposal_Status__c = 'Award';
        update prop;

        update new Proposal__c(Id = prop.Id, Award_Status__c = 'On Hold');
        System.assertEquals('On Hold', [SELECT Award_Status__c FROM Proposal__c WHERE Id = :prop.Id].Award_Status__c);
    }
}