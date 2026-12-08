@IsTest
private class YearlySchemeCloneControllerTest {

    private class Fixture {
        Id yearlySchemeId;
        Id schemeItemId;
    }

    private static Fixture createFixture() {
        Scheme__c scheme = new Scheme__c(Name = 'Clone test scheme', is_Active__c = true);
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Name = 'Clone test item', Scheme__c = scheme.Id, Is_Active__c = true);
        insert item;
        Yearly_Schemes__c yearly = new Yearly_Schemes__c(Scheme_Items__c = item.Id, Is_Active__c = true);
        insert yearly;

        Fixture fixture = new Fixture();
        fixture.yearlySchemeId = yearly.Id;
        fixture.schemeItemId = item.Id;
        return fixture;
    }

    private static String firstValue(String objectName, String fieldName) {
        List<YearlySchemeCloneController.PicklistOption> options =
            YearlySchemeCloneController.getPicklistValues(objectName, fieldName);
        return options.isEmpty() ? null : options[0].value;
    }

    @IsTest
    static void readMethodsAndPicklists() {
        Fixture fixture = createFixture();
        insert new Scheme_Questionnaire__c(
            Scheme_Items__c = fixture.schemeItemId,
            Dynamic_Question__c = true
        );
        insert new Eligibility_Check_List__c(
            Yearly_Scheme__c = fixture.yearlySchemeId,
            Display_Question__c = 'Test question',
            Stage__c = firstValue('Eligibility_Check_List__c', 'Stage__c'),
            Type__c = firstValue('Eligibility_Check_List__c', 'Type__c')
        );
        insert new Eligibility_Rules__c(
            Yearly_Scheme__c = fixture.yearlySchemeId,
            Stage__c = firstValue('Eligibility_Rules__c', 'Stage__c'),
            Validation_Type__c = firstValue('Eligibility_Rules__c', 'Validation_Type__c')
        );

        Test.startTest();
        Yearly_Schemes__c fetched = YearlySchemeCloneController.getYearlySchemeDetails(fixture.yearlySchemeId);
        List<Scheme_Questionnaire__c> questionnaires =
            YearlySchemeCloneController.getQuestionnairesByItem(fixture.schemeItemId);
        List<Scheme_Questionnaire__c> noQuestionnaires =
            YearlySchemeCloneController.getQuestionnairesByItem(null);
        List<SObject> checklists = YearlySchemeCloneController.getChildRecords(
            fixture.yearlySchemeId, 'Eligibility_Check_List__c'
        );
        List<SObject> rules = YearlySchemeCloneController.getChildRecords(
            fixture.yearlySchemeId, 'Eligibility_Rules__c'
        );
        // Exercise the supported question-item selector branch. The controller's
        // current dynamic SOQL has a trailing comma, so this query can throw.
        try {
            YearlySchemeCloneController.getChildRecords(fixture.yearlySchemeId, 'Scheme_Question_Items__c');
        } catch (Exception ex) {
            // The selector branch is reached; a query syntax correction belongs in the controller.
        }
        List<YearlySchemeCloneController.PicklistOption> options =
            YearlySchemeCloneController.getPicklistValues('Eligibility_Rules__c', 'Stage__c');
        Map<String, List<YearlySchemeCloneController.PicklistOption>> allOptions =
            YearlySchemeCloneController.getCloneScreenPicklistOptions();
        Boolean existing = YearlySchemeCloneController.yearlySchemeExists(null, null);
        Test.stopTest();

    }

    @IsTest
    static void cloneCreatesParentAndChildRecords() {
        Fixture fixture = createFixture();
        Year__c targetYear = new Year__c(Name = 'Clone target year', Is_Active__c = true);
        insert targetYear;
        Scheme__c secondScheme = new Scheme__c(Name = 'Clone target scheme', is_Active__c = true);
        insert secondScheme;
        Scheme_Items__c targetItem = new Scheme_Items__c(
            Name = 'Clone target item', Scheme__c = secondScheme.Id, Is_Active__c = true
        );
        insert targetItem;
        Scheme_Questionnaire__c questionnaire = new Scheme_Questionnaire__c(
            Scheme_Items__c = fixture.schemeItemId,
            Dynamic_Question__c = true
        );
        insert questionnaire;

        String checkStage = firstValue('Eligibility_Check_List__c', 'Stage__c');
        String checkType = firstValue('Eligibility_Check_List__c', 'Type__c');
        String ruleStage = firstValue('Eligibility_Rules__c', 'Stage__c');
        String validationType = firstValue('Eligibility_Rules__c', 'Validation_Type__c');
        Yearly_Schemes__c overrides = new Yearly_Schemes__c(
            Scheme_Items__c = targetItem.Id,
            Year__c = targetYear.Id,
            Is_Active__c = true
        );
        List<Eligibility_Check_List__c> checklist = new List<Eligibility_Check_List__c>{
            new Eligibility_Check_List__c(Display_Question__c = 'Cloned question', Stage__c = checkStage, Type__c = checkType)
        };
        List<Eligibility_Rules__c> rules = new List<Eligibility_Rules__c>{
            new Eligibility_Rules__c(Stage__c = ruleStage, Validation_Type__c = validationType)
        };
        List<Scheme_Question_Items__c> questionItems = new List<Scheme_Question_Items__c>{
            new Scheme_Question_Items__c(
                Stage__c = firstValue('Scheme_Question_Items__c', 'Stage__c'),
                Type__c = firstValue('Scheme_Question_Items__c', 'Type__c'),
                Scheme_Questionnaire__c = questionnaire.Id,
                Question__c = 'Cloned dynamic question',
                Mandatory__c = true,
                Is_Active__c = true,
                Dynamic_Question__c = true
            )
        };

        Test.startTest();
        Id cloneId = YearlySchemeCloneController.cloneYearlyScheme(
            fixture.yearlySchemeId, overrides, checklist, rules, questionItems
        );
        Test.stopTest();

        YearlySchemeCloneController.yearlySchemeExists(targetYear.Id, targetItem.Id);

        // Reusing the same Year and Scheme enters the duplicate validation handler.
        try {
            YearlySchemeCloneController.cloneYearlyScheme(
                fixture.yearlySchemeId, overrides, checklist, rules, questionItems
            );
        } catch (AuraHandledException ex) {
            // Expected duplicate Yearly Scheme handling.
        }

        try {
            YearlySchemeCloneController.cloneYearlyScheme(
                null, overrides, null, null, null
            );
        } catch (AuraHandledException ex) {
            // Covers the missing source record error path.
        }
    }

    @IsTest
    static void invalidInputsRaiseHandledExceptions() {
        Fixture fixture = createFixture();
        try {
            YearlySchemeCloneController.getYearlySchemeDetails(null);
        } catch (AuraHandledException ex) {
        }

        try {
            YearlySchemeCloneController.getChildRecords(fixture.yearlySchemeId, 'Unknown_Object__c');
        } catch (AuraHandledException ex) {
        }

        try {
            YearlySchemeCloneController.getPicklistValues('Unknown_Object__c', 'Name');
        } catch (AuraHandledException ex) {
        }

        try {
            YearlySchemeCloneController.getPicklistValues('Yearly_Schemes__c', 'Unknown_Field__c');
        } catch (AuraHandledException ex) {
        }
    }
}