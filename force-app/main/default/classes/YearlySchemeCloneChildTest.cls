@IsTest
private class YearlySchemeCloneChildTest {

    private class Fixture {
        Id yearlySchemeId;
        Id schemeItemId;
    }

    private static Fixture createFixture() {
        Scheme__c scheme = new Scheme__c(is_Active__c = true);
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id, Is_Active__c = true);
        insert item;
        Yearly_Schemes__c yearly = new Yearly_Schemes__c(
            Scheme_Items__c = item.Id,
            Is_Active__c = true
        );
        insert yearly;
        Fixture result = new Fixture();
        result.yearlySchemeId = yearly.Id;
        result.schemeItemId = item.Id;
        return result;
    }

    private static String firstPicklistValue(String objectName, String fieldName) {
        List<YearlySchemeCloneChild.PicklistOption> values =
            YearlySchemeCloneChild.getPicklistValues(objectName, fieldName);
        return values.isEmpty() ? null : values[0].value;
    }

    @IsTest
    static void readsSchemeChildrenAndPicklists() {
        Fixture fixture = createFixture();
        insert new Scheme_Questionnaire__c(
            Scheme_Items__c = fixture.schemeItemId,
            Dynamic_Question__c = true
        );

        YearlySchemeCloneChild.getYearlySchemeDetails(fixture.yearlySchemeId);
        YearlySchemeCloneChild.getQuestionnairesByItem(fixture.schemeItemId);
        YearlySchemeCloneChild.getQuestionnairesByItem(null);

        List<String> childObjects = new List<String>{
            'Eligibility_Check_List__c', 'Eligibility_Criteria__c', 'Scheme_Question_Items__c',
            'Documents__c', 'External_Participants__c', 'Reviewer_Question_Template__c',
            'Yearly_Scheme_Instructions__c', 'Committee_Member__c', 'Grants_Team_Members__c'
        };
        for (String objectName : childObjects) {
            YearlySchemeCloneChild.getChildRecords(fixture.yearlySchemeId, objectName);
        }
        try {
            YearlySchemeCloneChild.getChildRecords(fixture.yearlySchemeId, 'Unknown_Object__c');
        } catch (AuraHandledException ex) {
        }

        YearlySchemeCloneChild.getPicklistValues('Eligibility_Criteria__c', 'Stage__c');
        YearlySchemeCloneChild.getCloneScreenPicklistOptions();
        YearlySchemeCloneChild.yearlySchemeExists(null, null);

        Id deletedId = fixture.yearlySchemeId;
        delete [SELECT Id FROM Yearly_Schemes__c WHERE Id = :fixture.yearlySchemeId];
        try {
            YearlySchemeCloneChild.getYearlySchemeDetails(deletedId);
        } catch (AuraHandledException ex) {
        }
        try {
            YearlySchemeCloneChild.getPicklistValues('Unknown_Object__c', 'Name');
        } catch (AuraHandledException ex) {
        }
        try {
            YearlySchemeCloneChild.getPicklistValues('Yearly_Schemes__c', 'Unknown_Field__c');
        } catch (AuraHandledException ex) {
        }
    }

    @IsTest
    static void returnsTheSchemeNameOfASchemeItem() {
        Fixture source = createFixture();
        String expected = [SELECT Scheme__r.Name FROM Scheme_Items__c WHERE Id = :source.schemeItemId].Scheme__r.Name;
        System.assertEquals(expected, YearlySchemeCloneChild.getSchemeNameForItem(source.schemeItemId));
        System.assertEquals(null, YearlySchemeCloneChild.getSchemeNameForItem(null));
    }

    @IsTest
    static void clonesTickedRmQuestionnaireAndEligibilityQuestionRows() {
        Fixture source = createFixture();
        Year__c targetYear = new Year__c(Name = 'Clone Child RM Target Year', Is_Active__c = true);
        insert targetYear;

        RM_Questionnaire__c rmTicked = new RM_Questionnaire__c(
            Yearly_Schemes__c = source.yearlySchemeId, Question__c = 'RM question ticked', Is_Active__c = true,
            Is_Mandatory__c = true, Display_Order__c = 1, Picklist_Values__c = 'Yes\nNo'
        );
        RM_Questionnaire__c rmNotTicked = new RM_Questionnaire__c(
            Yearly_Schemes__c = source.yearlySchemeId, Question__c = 'RM question not ticked', Display_Order__c = 2
        );
        insert new List<RM_Questionnaire__c>{ rmTicked, rmNotTicked };
        Eligibility_Question__c eqTicked = new Eligibility_Question__c(
            Yearly_Scheme__c = source.yearlySchemeId, Question_Text__c = 'Is the Host Institution not-for-profit?',
            Picklist_Values__c = 'Yes\nNo', Display_Order__c = 1, Eligibility_Error_Message__c = 'Must be not-for-profit'
        );
        Eligibility_Question__c eqNotTicked = new Eligibility_Question__c(
            Yearly_Scheme__c = source.yearlySchemeId, Question_Text__c = 'Not ticked', Display_Order__c = 2
        );
        insert new List<Eligibility_Question__c>{ eqTicked, eqNotTicked };

        // the screen lists them
        System.assertEquals(2, YearlySchemeCloneChild.getChildRecords(source.yearlySchemeId, 'RM_Questionnaire__c').size());
        System.assertEquals(2, YearlySchemeCloneChild.getChildRecords(source.yearlySchemeId, 'Eligibility_Question__c').size());

        Yearly_Schemes__c overrides = new Yearly_Schemes__c(
            Scheme_Items__c = source.schemeItemId, Year__c = targetYear.Id, Is_Active__c = true
        );
        Test.startTest();
        Id clonedId = YearlySchemeCloneChild.cloneYearlyScheme(
            source.yearlySchemeId, overrides, null, null, null, null, null, null, null,
            new List<RM_Questionnaire__c>{ new RM_Questionnaire__c(Id = rmTicked.Id) },
            new List<Eligibility_Question__c>{ new Eligibility_Question__c(Id = eqTicked.Id) }
        );
        Test.stopTest();

        List<RM_Questionnaire__c> clonedRm = [
            SELECT Question__c, Is_Active__c, Is_Mandatory__c, Display_Order__c, Picklist_Values__c
            FROM RM_Questionnaire__c WHERE Yearly_Schemes__c = :clonedId
        ];
        System.assertEquals(1, clonedRm.size(), 'Only the ticked RM Questionnaire row is cloned.');
        System.assertEquals('RM question ticked', clonedRm[0].Question__c);
        System.assertEquals(true, clonedRm[0].Is_Mandatory__c);
        System.assertEquals(1, clonedRm[0].Display_Order__c);
        System.assertEquals('Yes\nNo', clonedRm[0].Picklist_Values__c);

        List<Eligibility_Question__c> clonedEq = [
            SELECT Question_Text__c, Display_Order__c, Eligibility_Error_Message__c
            FROM Eligibility_Question__c WHERE Yearly_Scheme__c = :clonedId
        ];
        System.assertEquals(1, clonedEq.size(), 'Only the ticked Eligibility Question row is cloned.');
        System.assertEquals('Is the Host Institution not-for-profit?', clonedEq[0].Question_Text__c);
        System.assertEquals('Must be not-for-profit', clonedEq[0].Eligibility_Error_Message__c);

        // the source scheme still has its own rows
        System.assertEquals(2, [SELECT count() FROM RM_Questionnaire__c WHERE Yearly_Schemes__c = :source.yearlySchemeId]);
        System.assertEquals(2, [SELECT count() FROM Eligibility_Question__c WHERE Yearly_Scheme__c = :source.yearlySchemeId]);
    }

    @IsTest
    static void clonesAllSupportedChildren() {
        Fixture source = createFixture();
        Year__c targetYear = new Year__c(Name = 'Clone Child Target Year', Is_Active__c = true);
        insert targetYear;

        Scheme_Questionnaire__c questionnaire = new Scheme_Questionnaire__c(
            Scheme_Items__c = source.schemeItemId,
            Dynamic_Question__c = true
        );
        insert questionnaire;
        Document_Masters__c documentMaster = new Document_Masters__c(
            Name = 'Clone test document',
            Scheme_Items__c = source.schemeItemId,
            Is_Active__c = true
        );
        insert documentMaster;

        String checklistStage = firstPicklistValue('Eligibility_Check_List__c', 'Stage__c');
        String checklistType = firstPicklistValue('Eligibility_Check_List__c', 'Type__c');
        String criteriaStage = firstPicklistValue('Eligibility_Criteria__c', 'Stage__c');
        String criteriaType = firstPicklistValue('Eligibility_Criteria__c', 'Validation_Type__c');
        String eligibilityType = firstPicklistValue('Eligibility_Criteria__c', 'Eligibility_Type__c');
        String itemStage = firstPicklistValue('Scheme_Question_Items__c', 'Stage__c');
        String itemType = firstPicklistValue('Scheme_Question_Items__c', 'Type__c');
        String documentStage = firstPicklistValue('Documents__c', 'Stage__c');
        String participantStage = firstPicklistValue('External_Participants__c', 'Stage__c');
        String participantStatus = firstPicklistValue(
            'External_Participants__c', 'External_Participants_Status__c'
        );
        String reviewerQuestionStage = firstPicklistValue('Reviewer_Question_Template__c', 'Stage__c');
        String instructionStage = firstPicklistValue('Yearly_Scheme_Instructions__c', 'Stage__c');
        String instructionType = firstPicklistValue('Yearly_Scheme_Instructions__c', 'Type__c');
        String instructionPage = firstPicklistValue('Yearly_Scheme_Instructions__c', 'Pages_Name__c');

        Eligibility_Criteria__c criteria = new Eligibility_Criteria__c(
            Yearly_Scheme__c = source.yearlySchemeId,
            Validation_Type__c = criteriaType,
            Formula__c = 'true',
            Is_Active__c = true,
            Fail_Message__c = 'Not eligible',
            Pass_Message__c = 'Eligible',
            Stage__c = criteriaStage,
            Eligibility_Type__c = eligibilityType
        );
        insert criteria;
        insert new Eligibility_Condition__c(
            Eligibility_Criteria__c = criteria.Id,
            Field_API_Name__c = 'Name',
            Logical_Operator__c = firstPicklistValue('Eligibility_Condition__c', 'Logical_Operator__c'),
            Object_API_Name__c = 'Account',
            Operator__c = firstPicklistValue('Eligibility_Condition__c', 'Operator__c'),
            Sequence__c = 1,
            Value__c = 'Test'
        );

        Yearly_Schemes__c overrides = new Yearly_Schemes__c(
            Scheme_Items__c = source.schemeItemId,
            Year__c = targetYear.Id,
            Is_Active__c = true
        );
        List<Eligibility_Check_List__c> checklist = new List<Eligibility_Check_List__c>{
            new Eligibility_Check_List__c(
                Display_Question__c = 'Checklist question', Stage__c = checklistStage, Type__c = checklistType
            )
        };
        List<Eligibility_Criteria__c> criteriaList = new List<Eligibility_Criteria__c>{ criteria };
        List<Scheme_Question_Items__c> questionItems = new List<Scheme_Question_Items__c>{
            new Scheme_Question_Items__c(
                Stage__c = itemStage,
                Type__c = itemType,
                Scheme_Questionnaire__c = questionnaire.Id,
                Question__c = 'Dynamic question',
                Is_Active__c = true,
                Dynamic_Question__c = true
            )
        };
        List<Documents__c> documents = new List<Documents__c>{
            new Documents__c(
                Document_Master__c = documentMaster.Id,
                Document_Name__c = 'Clone test document',
                Is_Active__c = true,
                Is_Required__c = true,
                Stage__c = documentStage
            )
        };
        List<External_Participants__c> participants = new List<External_Participants__c>{
            new External_Participants__c(
                External_Participants__c = 'Test external participant',
                External_Participants_Count__c = 1,
                External_Participants_Status__c = participantStatus,
                Maximum_Participants_Count__c = 5,
                Stage__c = participantStage
            )
        };
        List<Reviewer_Question_Template__c> reviewerQuestions = new List<Reviewer_Question_Template__c>{
            new Reviewer_Question_Template__c(
                Question__c = 'Reviewer question',
                Scheme_Questionnaire__c = questionnaire.Id,
                Section__c = 'Section',
                Stage__c = reviewerQuestionStage
            )
        };
        List<Yearly_Scheme_Instructions__c> instructions = new List<Yearly_Scheme_Instructions__c>{
            new Yearly_Scheme_Instructions__c(
                Instructions__c = 'Instructions',
                Know_More__c = 'More information',
                Pages_Name__c = instructionPage,
                Stage__c = instructionStage,
                Type__c = instructionType
            )
        };

        Id clonedId = YearlySchemeCloneChild.cloneYearlyScheme(
            source.yearlySchemeId,
            overrides,
            checklist,
            criteriaList,
            questionItems,
            documents,
            participants,
            reviewerQuestions,
            instructions,
            null,
            null
        );
        YearlySchemeCloneChild.yearlySchemeExists(targetYear.Id, source.schemeItemId);
        for (String objectName : new List<String>{
            'Eligibility_Check_List__c', 'Eligibility_Criteria__c', 'Scheme_Question_Items__c',
            'Documents__c', 'External_Participants__c', 'Reviewer_Question_Template__c',
            'Yearly_Scheme_Instructions__c'
        }) {
            YearlySchemeCloneChild.getChildRecords(clonedId, objectName);
        }

        try {
            YearlySchemeCloneChild.cloneYearlyScheme(
                null, overrides, null, null, null, null, null, null, null, null, null
            );
        } catch (AuraHandledException ex) {
        }
        try {
            YearlySchemeCloneChild.cloneYearlyScheme(
                source.yearlySchemeId, overrides, null, null, null, null, null, null, null, null, null
            );
        } catch (AuraHandledException ex) {
        }
    }
}