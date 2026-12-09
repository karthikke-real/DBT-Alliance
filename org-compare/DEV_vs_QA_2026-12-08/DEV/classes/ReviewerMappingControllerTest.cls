@isTest
private class ReviewerMappingControllerTest {

    @TestSetup
    static void setup() {
        Proposal__c prop = new Proposal__c();
        insert prop;

        Reviewer__c rev = new Reviewer__c(
            First_Name__c = 'Test',
            Last_Name__c = 'Reviewer',
            Email_Address__c = 'testreviewer@example.com',
            Reviewer_Type__c = 'Peer'
        );
        insert rev;

        List<Reviewer_Mapping__c> mappings = new List<Reviewer_Mapping__c>{
            new Reviewer_Mapping__c(
                Proposal__c = prop.Id,
                Reviewer__c = rev.Id,
                Application_Stages__c = 'Prelims'
            ),
            new Reviewer_Mapping__c(
                Proposal__c = prop.Id,
                Reviewer__c = rev.Id,
                Application_Stages__c = 'Full'
            )
        };
        insert mappings;
    }

    @isTest
    static void testBlankProposalId_returnsEmptyList() {
        Test.startTest();
        List<Reviewer_Mapping__c> result =
            ReviewerMappingController.getReviewerMappingsForProposal(null, 'Prelims');
        Test.stopTest();

        Assert.areEqual(0, result.size(), 'Blank proposalId should return an empty list');
    }

    @isTest
    static void testWithApplicationStage_returnsFilteredRecords() {
        Proposal__c prop = [SELECT Id FROM Proposal__c LIMIT 1];

        Test.startTest();
        List<Reviewer_Mapping__c> result =
            ReviewerMappingController.getReviewerMappingsForProposal(prop.Id, 'Prelims');
        Test.stopTest();

        Assert.areEqual(1, result.size(), 'Only Prelims mapping should be returned');
        Assert.areEqual('Prelims', result[0].Application_Stages__c, 'Stage should match Prelims');
    }

    @isTest
    static void testWithoutApplicationStage_returnsAllRecords() {
        Proposal__c prop = [SELECT Id FROM Proposal__c LIMIT 1];

        Test.startTest();
        List<Reviewer_Mapping__c> noStage =
            ReviewerMappingController.getReviewerMappingsForProposal(prop.Id, null);
        List<Reviewer_Mapping__c> blankStage =
            ReviewerMappingController.getReviewerMappingsForProposal(prop.Id, '');
        Test.stopTest();

        Assert.areEqual(2, noStage.size(), 'All mappings should be returned when stage is null');
        Assert.areEqual(2, blankStage.size(), 'All mappings should be returned when stage is blank');
    }
}