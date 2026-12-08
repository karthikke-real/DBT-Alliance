@IsTest
private class EligibilityFormulaBuilderV2Test {

    private static Yearly_Schemes__c createScheme() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        return scheme;
    }

    private static String firstPicklistValue(String objectName, String fieldName) {
        Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectName);
        Schema.DescribeFieldResult field = objectType.getDescribe().fields.getMap().get(fieldName).getDescribe();
        for (Schema.PicklistEntry entry : field.getPicklistValues()) {
            if (entry.isActive()) {
                return entry.getValue();
            }
        }
        return null;
    }

    private static EligibilityFormulaBuilderV2.ConditionWrapper makeCondition(String formula) {
        EligibilityFormulaBuilderV2.ConditionWrapper condition =
            new EligibilityFormulaBuilderV2.ConditionWrapper();
        condition.ruleName = 'Test eligibility rule';
        condition.validationType = firstPicklistValue('Eligibility_Criteria__c', 'Validation_Type__c');
        condition.eligibilityType = firstPicklistValue('Eligibility_Criteria__c', 'Eligibility_Type__c');
        condition.stage = firstPicklistValue('Eligibility_Criteria__c', 'Stage__c');
        condition.formula = formula;
        condition.passMessage = 'Passed';
        condition.failMessage = 'Failed';
        return condition;
    }

    private static void seedFieldMasterData() {
        Object_Master__c activeObject = new Object_Master__c(
            Name = 'Contact Master',
            Object_Api_Name__c = 'Contact',
            Status__c = 'Active'
        );
        Object_Master__c inactiveObject = new Object_Master__c(
            Name = 'Inactive Object Master',
            Object_Api_Name__c = 'Account',
            Status__c = 'Inactive'
        );
        insert new List<Object_Master__c>{ activeObject, inactiveObject };
        insert new List<Fields_Master__c>{
            new Fields_Master__c(
                Object_Master__c = activeObject.Id,
                Field_Label_Name__c = 'Contact Name',
                Field_Api_Name__c = 'Name',
                Status__c = 'Active'
            ),
            new Fields_Master__c(
                Object_Master__c = inactiveObject.Id,
                Field_Label_Name__c = 'Account Name',
                Field_Api_Name__c = 'Name',
                Status__c = 'Active'
            )
        };
    }

    @IsTest
    static void fieldMastersAndEligibilityCheck() {
        seedFieldMasterData();
        EligibilityFormulaBuilderV2.getFieldMasterData();

        try {
            EligibilityFormulaBuilderV2.checkEligibility(null, null);
        } catch (AuraHandledException ex) {
        }

        Yearly_Schemes__c scheme = createScheme();
        Contact contact = new Contact(LastName = 'Formula applicant');
        insert contact;
        EligibilityFormulaBuilderV2.checkEligibility(String.valueOf(scheme.Id), String.valueOf(contact.Id));
        try {
            EligibilityFormulaBuilderV2.checkEligibility(String.valueOf(scheme.Id), null);
        } catch (AuraHandledException ex) {
        }

        try {
            EligibilityFormulaBuilderV2.checkEligibility(String.valueOf(scheme.Id), 'not-an-id');
        } catch (AuraHandledException ex) {
        }
    }

    @IsTest
    static void syntaxCheckerCoversValidAndInvalidFormulaShapes() {
        List<String> formulas = new List<String>{
            null,
            '   ',
            '!!!',
            'true',
            'Contact.Name',
            'Contact.Name =',
            'Contact.Name = Applicant',
            'Contact.Name = \'Applicant\' foo',
            'Contact.Name = \'Applicant\' + Contact.FirstName = \'A\'',
            'Contact.Name = "Applicant"',
            'Contact.Name AND Contact.FirstName = \'A\'',
            'Contact.Name = )',
            'Contact.Name = \'Applicant\' Contact.FirstName = \'A\'',
            'Contact.Name = \'Applicant\')',
            '(Contact.Name = \'Applicant\'',
            'Contact.Name = \'Applicant\' AND',
            'Contact.Name = \'Applicant\' AND Contact.FirstName',
            'Contact.Name = \'Applicant\' = Contact.FirstName',
            'UnknownObject.Name = \'Applicant\'',
            'Contact.Unknown_Field__c = \'Applicant\'',
            'Contact.Name = Contact.Unknown_Field__c',
            'Contact.Research_Experience_After_Viva_Date_Yrs__c > \'five\'',
            'Contact.HasOptedOutOfEmail = \'true\'',
            'Contact.HasOptedOutOfEmail = true',
            'Contact.Name = true',
            'Contact.Name = Contact.Research_Experience_After_Viva_Date_Yrs__c',
            'Contact.Name = Contact.FirstName',
            'contact.name = \'Applicant\'',
            'Contact.Birthdate = \'2000-01-01\'',
            'Contact.CreatedDate = \'2025-01-01\'',
            'Contact.OwnerId = \'005000000000000AAA\'',
            'Account.Industry = \'Technology\'',
            'Account.AnnualRevenue > 1000',
            'Contact.MailingAddress = \'Address\'',
            'Account.Website = \'https://example.invalid\'',
            'Account.Description = \'Description\'',
            'Contact.Research_Experience_After_Viva_Date_Yrs__c + 2',
            'Contact.Research_Experience_After_Viva_Date_Yrs__c >= -2',
            'Contact.Research_Experience_After_Viva_Date_Yrs__c >= 2 AND Contact.Research_Experience_After_Viva_Date_Yrs__c >= -2',
            '(Contact.Research_Experience_After_Viva_Date_Yrs__c >= -2) OR Contact.Name = \'Applicant\'',
            'Contact.Research_Experience_After_Viva_Date_Yrs__c = 2.5 AND Contact.Name = \'Applicant\''
        };
        for (String formula : formulas) {
            EligibilityFormulaBuilderV2.checkFormulaSyntax(formula);
        }
    }

    @IsTest
    static void saveCriteriaCoversValidationAndPersistence() {
        Yearly_Schemes__c scheme = createScheme();

        for (String invalidJson : new List<String>{ null, '', '[]', 'null' }) {
            try {
                EligibilityFormulaBuilderV2.saveEligibilityCriteria(invalidJson, String.valueOf(scheme.Id));
            } catch (AuraHandledException ex) {
            }
        }

        EligibilityFormulaBuilderV2.ConditionWrapper validCondition = makeCondition(
            'Contact.Name = \'Applicant\' AND Contact.FirstName != \'Unknown\''
        );
        EligibilityFormulaBuilderV2.ConditionWrapper sequencedCondition = makeCondition(
            'Contact.Name = \'Second applicant\''
        );
        sequencedCondition.ruleName = null;
        sequencedCondition.sequence = 7;
        EligibilityFormulaBuilderV2.saveEligibilityCriteria(
            JSON.serialize(new List<EligibilityFormulaBuilderV2.ConditionWrapper>{ validCondition, sequencedCondition }),
            String.valueOf(scheme.Id)
        );
        EligibilityFormulaBuilderV2.saveEligibilityCriteria(
            JSON.serialize(new List<EligibilityFormulaBuilderV2.ConditionWrapper>{ validCondition }),
            String.valueOf(scheme.Id)
        );

        EligibilityFormulaBuilderV2.ConditionWrapper missingFormula = makeCondition(null);
        try {
            EligibilityFormulaBuilderV2.saveEligibilityCriteria(
                JSON.serialize(new List<EligibilityFormulaBuilderV2.ConditionWrapper>{ missingFormula }),
                String.valueOf(scheme.Id)
            );
        } catch (AuraHandledException ex) {
        }

        EligibilityFormulaBuilderV2.ConditionWrapper malformedFormula = makeCondition('Contact.Name');
        try {
            EligibilityFormulaBuilderV2.saveEligibilityCriteria(
                JSON.serialize(new List<EligibilityFormulaBuilderV2.ConditionWrapper>{ malformedFormula }),
                String.valueOf(scheme.Id)
            );
        } catch (AuraHandledException ex) {
        }

        try {
            EligibilityFormulaBuilderV2.saveEligibilityCriteria(
                JSON.serialize(new List<EligibilityFormulaBuilderV2.ConditionWrapper>{ validCondition }),
                null
            );
        } catch (AuraHandledException ex) {
        }

        EligibilityFormulaBuilderV2.ConditionWrapper invalidPicklist = makeCondition(
            'Contact.Name = \'Invalid picklist\''
        );
        invalidPicklist.validationType = 'Not a validation type';
        try {
            EligibilityFormulaBuilderV2.saveEligibilityCriteria(
                JSON.serialize(new List<EligibilityFormulaBuilderV2.ConditionWrapper>{ invalidPicklist }),
                String.valueOf(scheme.Id)
            );
        } catch (AuraHandledException ex) {
        }
        try {
            EligibilityFormulaBuilderV2.saveEligibilityCriteria('{invalid json', String.valueOf(scheme.Id));
        } catch (AuraHandledException ex) {
        }
        try {
            EligibilityFormulaBuilderV2.checkEligibility('not-an-id', 'not-an-id');
        } catch (Exception ex) {
        }
    }
}