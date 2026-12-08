@IsTest
private class AddSchemeQuestionItemsControllerTest {

    private class TestData {
        Id schemeItemId;
        Id yearlySchemeId;
        Id questionnaireId;
    }

    private static TestData createTestData() {
        TestData data = new TestData();

        Scheme__c scheme = new Scheme__c();
        insert scheme;

        Scheme_Items__c schemeItem = new Scheme_Items__c(Scheme__c = scheme.Id);
        insert schemeItem;
        data.schemeItemId = schemeItem.Id;

        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert yearlyScheme;
        data.yearlySchemeId = yearlyScheme.Id;

        Scheme_Questionnaire__c questionnaire = new Scheme_Questionnaire__c(
            Scheme_Items__c = schemeItem.Id,
            Dynamic_Question__c = true
        );
        insert questionnaire;
        data.questionnaireId = questionnaire.Id;
        return data;
    }

    private static String firstPicklistValue(String fieldName) {
        List<AddSchemeQuestionItemsController.PicklistOption> options =
            AddSchemeQuestionItemsController.getPicklistValues(
                'Scheme_Question_Items__c',
                fieldName
            );
        return options.isEmpty() ? null : options[0].value;
    }

    @IsTest
    static void getYearlySchemeInfo_returnsSchemeAndRejectsMissingId() {
        TestData data = createTestData();

        Yearly_Schemes__c result =
            AddSchemeQuestionItemsController.getYearlySchemeInfo(data.yearlySchemeId);
        System.assertEquals(data.yearlySchemeId, result.Id);
        System.assertEquals(data.schemeItemId, result.Scheme_Items__c);

        Boolean threw = false;
        try {
            AddSchemeQuestionItemsController.getYearlySchemeInfo(null);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assert(threw, 'Missing scheme should be reported.');
    }

    @IsTest
    static void getQuestionnairesByItem_filtersDynamicQuestions() {
        TestData data = createTestData();
        Scheme_Questionnaire__c staticQuestion = new Scheme_Questionnaire__c(
            Scheme_Items__c = data.schemeItemId,
            Dynamic_Question__c = false
        );
        insert staticQuestion;

        System.assertEquals(
            0,
            AddSchemeQuestionItemsController.getQuestionnairesByItem(null).size()
        );
        List<Scheme_Questionnaire__c> results =
            AddSchemeQuestionItemsController.getQuestionnairesByItem(data.schemeItemId);
        System.assertEquals(1, results.size());
        System.assertEquals(data.questionnaireId, results[0].Id);
    }

    @IsTest
    static void getExistingQuestionItems_returnsOnlyLinkedQuestions() {
        TestData data = createTestData();
        String stageValue = firstPicklistValue('Stage__c');
        String typeValue = firstPicklistValue('Type__c');

        Scheme_Question_Items__c linkedItem = new Scheme_Question_Items__c(
            Yearly_Scheme__c = data.yearlySchemeId,
            Scheme_Questionnaire__c = data.questionnaireId,
            Stage__c = stageValue,
            Type__c = typeValue,
            Question__c = 'Linked question',
            Dynamic_Question__c = true
        );
        Scheme_Question_Items__c unlinkedItem = new Scheme_Question_Items__c(
            Yearly_Scheme__c = data.yearlySchemeId,
            Stage__c = stageValue,
            Type__c = typeValue,
            Question__c = 'Unlinked question',
            Dynamic_Question__c = true
        );
        insert new List<Scheme_Question_Items__c>{ linkedItem, unlinkedItem };

        List<Scheme_Question_Items__c> results =
            AddSchemeQuestionItemsController.getExistingQuestionItems(data.yearlySchemeId);
        System.assertEquals(1, results.size());
        System.assertEquals(linkedItem.Id, results[0].Id);
    }

    @IsTest
    static void picklistMethods_returnValuesAndValidateNames() {
        List<AddSchemeQuestionItemsController.PicklistOption> options =
            AddSchemeQuestionItemsController.getPicklistValues(
                'Scheme_Question_Items__c',
                'Stage__c'
            );
        System.assert(!options.isEmpty());

        Map<String, List<AddSchemeQuestionItemsController.PicklistOption>> screenOptions =
            AddSchemeQuestionItemsController.getScreenPicklistOptions();
        System.assert(screenOptions.containsKey('stage'));
        System.assert(screenOptions.containsKey('type'));
        System.assert(screenOptions.containsKey('questionItemAttachments'));

        Boolean invalidObjectThrown = false;
        try {
            AddSchemeQuestionItemsController.getPicklistValues('No_Such_Object__c', 'Stage__c');
        } catch (AuraHandledException ex) {
            invalidObjectThrown = true;
        }
        System.assert(invalidObjectThrown);

        Boolean invalidFieldThrown = false;
        try {
            AddSchemeQuestionItemsController.getPicklistValues('Scheme_Question_Items__c', 'No_Such_Field__c');
        } catch (AuraHandledException ex) {
            invalidFieldThrown = true;
        }
        System.assert(invalidFieldThrown);
    }

    @IsTest
    static void saveQuestionItems_savesRecordsAndRejectsEmptyInput() {
        TestData data = createTestData();
        String stageValue = firstPicklistValue('Stage__c');
        String typeValue = firstPicklistValue('Type__c');

        Integer exceptions = 0;
        try {
            AddSchemeQuestionItemsController.saveQuestionItems(data.yearlySchemeId, null);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            AddSchemeQuestionItemsController.saveQuestionItems(
                data.yearlySchemeId,
                new List<Scheme_Question_Items__c>()
            );
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        System.assertEquals(2, exceptions);

        Integer insertedCount = AddSchemeQuestionItemsController.saveQuestionItems(
            data.yearlySchemeId,
            new List<Scheme_Question_Items__c>{
                new Scheme_Question_Items__c(
                    Stage__c = stageValue,
                    Scheme_Questionnaire__c = data.questionnaireId,
                    Question__c = 'New dynamic question',
                    Mandatory__c = true,
                    Type__c = typeValue,
                    Is_Active__c = true,
                    Dynamic_Question__c = false
                )
            }
        );

        Scheme_Question_Items__c savedItem = [
            SELECT Yearly_Scheme__c, Scheme_Questionnaire__c, Question__c,
                   Mandatory__c, Type__c, Is_Active__c, Dynamic_Question__c
            FROM Scheme_Question_Items__c
            WHERE Yearly_Scheme__c = :data.yearlySchemeId
            AND Scheme_Questionnaire__c = :data.questionnaireId
            LIMIT 1
        ];
        System.assertEquals(1, insertedCount);
        System.assertEquals(data.questionnaireId, savedItem.Scheme_Questionnaire__c);
        System.assertEquals(true, savedItem.Mandatory__c);
        System.assertEquals(true, savedItem.Is_Active__c);
        System.assertEquals(true, savedItem.Dynamic_Question__c);
    }

    @IsTest
    static void saveQuestionItems_wrapsDmlAndUnexpectedErrors() {
        TestData data = createTestData();

        Boolean dmlExceptionWrapped = false;
        try {
            AddSchemeQuestionItemsController.saveQuestionItems(
                data.yearlySchemeId,
                new List<Scheme_Question_Items__c>{
                    new Scheme_Question_Items__c(Stage__c = 'Not a valid stage')
                }
            );
        } catch (AuraHandledException ex) {
            dmlExceptionWrapped = true;
        }
        System.assert(dmlExceptionWrapped);

        Boolean unexpectedExceptionWrapped = false;
        try {
            AddSchemeQuestionItemsController.saveQuestionItems(
                data.yearlySchemeId,
                new List<Scheme_Question_Items__c>{ null }
            );
        } catch (AuraHandledException ex) {
            unexpectedExceptionWrapped = true;
        }
        System.assert(unexpectedExceptionWrapped);
    }
}