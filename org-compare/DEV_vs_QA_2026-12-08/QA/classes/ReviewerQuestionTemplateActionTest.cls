@isTest
private class ReviewerQuestionTemplateActionTest {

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

        List<Scheme_Questionnaire__c> questionnaires = new List<Scheme_Questionnaire__c>{
            new Scheme_Questionnaire__c(
                Scheme_Items__c = schemeItem.Id,
                Display_Name__c = 'Questionnaire 1',
                Section__c = 'Basic Details',
                SL_No__c = 1,
                Stage__c = 'Prelims'
            ),
            new Scheme_Questionnaire__c(
                Scheme_Items__c = schemeItem.Id,
                Display_Name__c = 'Questionnaire 2',
                Section__c = 'Project Proposal',
                SL_No__c = 2,
                Stage__c = 'Full'
            )
        };
        insert questionnaires;

        Reviewer_Question_Template__c template = new Reviewer_Question_Template__c(
            Yearly_Schemes__c = yearlyScheme.Id,
            Scheme_Questionnaire__c = questionnaires[0].Id,
            Question__c = 'Sample Question 1',
            Section__c = 'Basic Details',
            SL_No__c = 1,
            Stage__c = 'Prelims',
            Is_Visible_To_Peer_Reviewer__c = true
        );
        insert template;
    }

    @isTest
    static void testGetYearlySchemeInfo_Success() {
        Yearly_Schemes__c ys = [SELECT Id FROM Yearly_Schemes__c LIMIT 1];

        Test.startTest();
        Yearly_Schemes__c result = ReviewerQuestionTemplateActionController.getYearlySchemeInfo(ys.Id);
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
            ReviewerQuestionTemplateActionController.getYearlySchemeInfo(fakeId);
            Assert.fail('Expected AuraHandledException when record is not found');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException to be thrown');
        }
        Test.stopTest();
    }

    @isTest
    static void testGetQuestionnairesByItem_NullSchemeItemId() {
        Test.startTest();
        List<Scheme_Questionnaire__c> result = ReviewerQuestionTemplateActionController.getQuestionnairesByItem(null);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected result to be non-null');
        Assert.areEqual(0, result.size(), 'Expected empty list for null schemeItemId');
    }

    @isTest
    static void testGetQuestionnairesByItem_ValidSchemeItemId() {
        Scheme_Items__c item = [SELECT Id FROM Scheme_Items__c LIMIT 1];

        Test.startTest();
        List<Scheme_Questionnaire__c> results = ReviewerQuestionTemplateActionController.getQuestionnairesByItem(item.Id);
        Test.stopTest();

        Assert.isNotNull(results, 'Expected result to be non-null');
        Assert.areEqual(2, results.size(), 'Expected 2 questionnaires for this scheme item');
    }

    @isTest
    static void testGetExistingReviewerTemplates_Success() {
        Yearly_Schemes__c ys = [SELECT Id FROM Yearly_Schemes__c LIMIT 1];

        Test.startTest();
        List<Reviewer_Question_Template__c> results = ReviewerQuestionTemplateActionController.getExistingReviewerTemplates(ys.Id);
        Test.stopTest();

        Assert.isNotNull(results, 'Expected result to be non-null');
        Assert.areEqual(1, results.size(), 'Expected 1 existing reviewer question template');
        Assert.areEqual('Sample Question 1', results[0].Question__c, 'Question should match setup record');
    }

    @isTest
    static void testSaveReviewerQuestionTemplates_Success() {
        Yearly_Schemes__c ys = [SELECT Id FROM Yearly_Schemes__c LIMIT 1];
        List<Scheme_Questionnaire__c> questionnaires = [SELECT Id FROM Scheme_Questionnaire__c WHERE Stage__c = 'Full' LIMIT 1];

        List<Reviewer_Question_Template__c> templatesToSave = new List<Reviewer_Question_Template__c>{
            new Reviewer_Question_Template__c(
                Scheme_Questionnaire__c = questionnaires[0].Id,
                Question__c = 'Newly Saved Question',
                Section__c = 'Project Proposal',
                SL_No__c = 2,
                Stage__c = 'Full',
                Is_Visible_To_Peer_Reviewer__c = false
            )
        };

        Test.startTest();
        Integer savedCount = ReviewerQuestionTemplateActionController.saveReviewerQuestionTemplates(ys.Id, templatesToSave);
        Test.stopTest();

        Assert.areEqual(1, savedCount, 'Expected 1 template to be saved');

        List<Reviewer_Question_Template__c> insertedRecords = [
            SELECT Id, Question__c, Section__c, Stage__c, Yearly_Schemes__c, Is_Visible_To_Peer_Reviewer__c
            FROM Reviewer_Question_Template__c
            WHERE Yearly_Schemes__c = :ys.Id AND Scheme_Questionnaire__c = :questionnaires[0].Id
        ];
        Assert.areEqual(1, insertedRecords.size(), 'Expected record to be committed in the database');
        Assert.areEqual('Newly Saved Question', insertedRecords[0].Question__c);
        Assert.areEqual('Project Proposal', insertedRecords[0].Section__c);
        Assert.areEqual('Full', insertedRecords[0].Stage__c);
        Assert.areEqual(false, insertedRecords[0].Is_Visible_To_Peer_Reviewer__c);
    }

    @isTest
    static void testSaveReviewerQuestionTemplates_NullAndEmptyException() {
        Yearly_Schemes__c ys = [SELECT Id FROM Yearly_Schemes__c LIMIT 1];

        Test.startTest();
        try {
            ReviewerQuestionTemplateActionController.saveReviewerQuestionTemplates(ys.Id, null);
            Assert.fail('Expected AuraHandledException for null template list');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException to be thrown');
        }

        try {
            ReviewerQuestionTemplateActionController.saveReviewerQuestionTemplates(ys.Id, new List<Reviewer_Question_Template__c>());
            Assert.fail('Expected AuraHandledException for empty template list');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException to be thrown');
        }
        Test.stopTest();
    }

    @isTest
    static void testSaveReviewerQuestionTemplates_DmlException() {
        Yearly_Schemes__c ys = [SELECT Id FROM Yearly_Schemes__c LIMIT 1];

        // Trigger DmlException with an invalid restricted picklist value for Stage__c
        List<Reviewer_Question_Template__c> invalidTemplates = new List<Reviewer_Question_Template__c>{
            new Reviewer_Question_Template__c(
                Question__c = 'Invalid Stage Question',
                Stage__c = 'InvalidStageValue'
            )
        };

        Test.startTest();
        try {
            ReviewerQuestionTemplateActionController.saveReviewerQuestionTemplates(ys.Id, invalidTemplates);
            Assert.fail('Expected AuraHandledException when DML fails');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e, 'Expected AuraHandledException on DmlException');
        }
        Test.stopTest();
    }
}