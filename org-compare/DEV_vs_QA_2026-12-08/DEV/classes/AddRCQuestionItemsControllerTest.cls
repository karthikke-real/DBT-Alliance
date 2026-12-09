@isTest
private class AddRCQuestionItemsControllerTest {

    @testSetup
    static void setupData() {
        Scheme__c scheme = new Scheme__c();
        insert scheme;

        Scheme_Items__c schemeItem = new Scheme_Items__c(
            Scheme__c = scheme.Id
        );
        insert schemeItem;

        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert yearlyScheme;

        List<Peer_Reviewers_Committee_Questions__c> questions = new List<Peer_Reviewers_Committee_Questions__c>{
            new Peer_Reviewers_Committee_Questions__c(
                Sub_Scheme__c = schemeItem.Id,
                Question__c = 'Active Question 1',
                Section_Name__c = 'Basic Details',
                Section_Number__c = '1',
                Status__c = 'Active',
                Type__c = 'Reviewer',
                Required__c = true
            ),
            new Peer_Reviewers_Committee_Questions__c(
                Sub_Scheme__c = schemeItem.Id,
                Question__c = 'Active Question 2',
                Section_Name__c = 'Project Proposal',
                Section_Number__c = '2',
                Status__c = 'Active',
                Type__c = 'Committee',
                Required__c = false
            ),
            new Peer_Reviewers_Committee_Questions__c(
                Sub_Scheme__c = schemeItem.Id,
                Question__c = 'Inactive Question',
                Section_Name__c = 'Basic Details',
                Section_Number__c = '3',
                Status__c = 'In-Active',
                Type__c = 'Reviewer',
                Required__c = false
            )
        };
        insert questions;
    }

    @isTest
    static void testGetYearlySchemeInfo_Success() {
        Yearly_Schemes__c ys = [SELECT Id FROM Yearly_Schemes__c LIMIT 1];

        Test.startTest();
        Yearly_Schemes__c result = AddRCQuestionItemsController.getYearlySchemeInfo(ys.Id);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected yearly scheme record to be returned');
        Assert.areEqual(ys.Id, result.Id, 'Expected matching yearly scheme ID');
        Assert.isNotNull(result.Scheme_Items__c, 'Expected Scheme_Items__c relationship to be populated');
    }

    @isTest
    static void testGetYearlySchemeInfo_NotFoundException() {
        Id fakeId = Yearly_Schemes__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';

        Test.startTest();
        try {
            AddRCQuestionItemsController.getYearlySchemeInfo(fakeId);
            Assert.fail('Expected AuraHandledException when record is not found');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException to be thrown');
        }
        Test.stopTest();
    }

    @isTest
    static void testGetQuestionsBySchemeItem_NullSchemeItemId() {
        Test.startTest();
        List<Peer_Reviewers_Committee_Questions__c> result = AddRCQuestionItemsController.getQuestionsBySchemeItem(null);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected result to be non-null');
        Assert.areEqual(0, result.size(), 'Expected empty list for null schemeItemId');
    }

    @isTest
    static void testGetQuestionsBySchemeItem_OnlyReturnsActive() {
        Scheme_Items__c item = [SELECT Id FROM Scheme_Items__c LIMIT 1];

        Test.startTest();
        List<Peer_Reviewers_Committee_Questions__c> results = AddRCQuestionItemsController.getQuestionsBySchemeItem(item.Id);
        Test.stopTest();

        Assert.areEqual(2, results.size(), 'Expected only the 2 Active questions for this scheme item');
        for (Peer_Reviewers_Committee_Questions__c q : results) {
            Assert.areEqual('Active', q.Status__c, 'Expected only Active questions to be returned');
        }
    }

    @isTest
    static void testSaveQuestionItems_Success() {
        List<Peer_Reviewers_Committee_Questions__c> sourceQuestions = [
            SELECT Id, Name, Question__c, Required__c, Section_Name__c, Section_Number__c, Status__c, Type__c, Sub_Scheme__c
            FROM Peer_Reviewers_Committee_Questions__c
            WHERE Status__c = 'Active'
        ];

        List<Peer_Reviewer_Committee_Question_Items__c> payload = new List<Peer_Reviewer_Committee_Question_Items__c>();
        for (Peer_Reviewers_Committee_Questions__c src : sourceQuestions) {
            payload.add(new Peer_Reviewer_Committee_Question_Items__c(
                Name = src.Name,
                Question__c = src.Question__c,
                Required__c = src.Required__c,
                Section_Name__c = src.Section_Name__c,
                Section_Number__c = src.Section_Number__c,
                Status__c = src.Status__c,
                Type__c = src.Type__c,
                Sub_Scheme__c = src.Sub_Scheme__c
            ));
        }

        Test.startTest();
        Integer savedCount = AddRCQuestionItemsController.saveQuestionItems(payload);
        Test.stopTest();

        Assert.areEqual(2, savedCount, 'Expected 2 question items to be saved');

        List<Peer_Reviewer_Committee_Question_Items__c> insertedRecords = [
            SELECT Id, Question__c, Section_Name__c, Status__c, Type__c, Required__c
            FROM Peer_Reviewer_Committee_Question_Items__c
        ];
        Assert.areEqual(2, insertedRecords.size(), 'Expected records to be committed in the database');
    }

    @isTest
    static void testSaveQuestionItems_NullAndEmptyException() {
        Test.startTest();
        try {
            AddRCQuestionItemsController.saveQuestionItems(null);
            Assert.fail('Expected AuraHandledException for null list');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException to be thrown');
        }

        try {
            AddRCQuestionItemsController.saveQuestionItems(new List<Peer_Reviewer_Committee_Question_Items__c>());
            Assert.fail('Expected AuraHandledException for empty list');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException to be thrown');
        }
        Test.stopTest();
    }

    @isTest
    static void testSaveQuestionItems_DmlException() {
        // Trigger DmlException with an invalid restricted picklist value for Status__c
        List<Peer_Reviewer_Committee_Question_Items__c> invalidPayload = new List<Peer_Reviewer_Committee_Question_Items__c>{
            new Peer_Reviewer_Committee_Question_Items__c(
                Name = 'Invalid',
                Question__c = 'Invalid Status Question',
                Status__c = 'InvalidStatusValue'
            )
        };

        Test.startTest();
        try {
            AddRCQuestionItemsController.saveQuestionItems(invalidPayload);
            Assert.fail('Expected AuraHandledException when DML fails');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException on DmlException');
        }
        Test.stopTest();
    }
}