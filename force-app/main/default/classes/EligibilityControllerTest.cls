@IsTest
private class EligibilityControllerTest {

    private static String getValidPicklistValue(Schema.SObjectField field, String fallbackText) {
        if (field == null) {
            return fallbackText;
        }
        Schema.DescribeFieldResult d = field.getDescribe();
        if (d.getType() == Schema.DisplayType.PICKLIST) {
            for (Schema.PicklistEntry pe : d.getPicklistValues()) {
                if (pe.isActive()) {
                    return pe.getValue();
                }
            }
            return null;
        }
        return fallbackText;
    }

    private static String getInactiveStatus(Schema.SObjectField field) {
        if (field != null) {
            Schema.DescribeFieldResult d = field.getDescribe();
            if (d.getType() == Schema.DisplayType.PICKLIST) {
                for (Schema.PicklistEntry pe : d.getPicklistValues()) {
                    if (pe.isActive() && pe.getValue() != 'Active') {
                        return pe.getValue();
                    }
                }
            }
        }
        return 'Inactive';
    }

    @TestSetup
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

        String inactiveStatus = getInactiveStatus(Object_Master__c.Status__c);

        Object_Master__c activeObj = new Object_Master__c(
            Name = 'Account Object',
            Object_Api_Name__c = 'Account',
            Status__c = 'Active'
        );
        Object_Master__c inactiveObj = new Object_Master__c(
            Name = 'Lead Object',
            Object_Api_Name__c = 'Lead',
            Status__c = inactiveStatus
        );
        insert new List<Object_Master__c>{ activeObj, inactiveObj };

        Fields_Master__c activeField = new Fields_Master__c(
            Object_Master__c = activeObj.Id,
            Field_Label_Name__c = 'Account Name',
            Field_Api_Name__c = 'Name',
            Status__c = 'Active'
        );
        Fields_Master__c inactiveField = new Fields_Master__c(
            Object_Master__c = activeObj.Id,
            Field_Label_Name__c = 'Account Phone',
            Field_Api_Name__c = 'Phone',
            Status__c = inactiveStatus
        );
        Fields_Master__c orphanedField = new Fields_Master__c(
            Object_Master__c = inactiveObj.Id,
            Field_Label_Name__c = 'Lead Source',
            Field_Api_Name__c = 'LeadSource',
            Status__c = 'Active'
        );
        insert new List<Fields_Master__c>{ activeField, inactiveField, orphanedField };
    }

    @IsTest
    static void testGetFieldMasterData() {
        Test.startTest();
        List<EligibilityController.ObjectFieldMaster> results =
            EligibilityController.getFieldMasterData();
        Test.stopTest();

        Assert.isNotNull(results, 'Expected non-null list of ObjectFieldMaster');
        Assert.areEqual(1, results.size(), 'Expected only 1 active object returned');

        EligibilityController.ObjectFieldMaster objMaster = results[0];
        Assert.areEqual('Account', objMaster.objectApiName);
        Assert.areEqual('Account Object', objMaster.objectLabel);
        Assert.isNotNull(objMaster.fieldOptions, 'Expected field options map');
        Assert.isTrue(objMaster.fieldOptions.containsKey('Account Name'), 'Expected active field included');
        Assert.areEqual('Name', objMaster.fieldOptions.get('Account Name'));
        Assert.isFalse(objMaster.fieldOptions.containsKey('Account Phone'), 'Expected inactive field excluded');
        Assert.isFalse(objMaster.fieldOptions.containsKey('Lead Source'), 'Expected orphaned field excluded');
    }

    @IsTest
    static void testSaveEligibilityCriteria_Success() {
        Yearly_Schemes__c yearlyScheme = [
            SELECT Id
            FROM Yearly_Schemes__c
            WHERE Scheme_Items__c != null
            LIMIT 1
        ];

        String valType = getValidPicklistValue(Eligibility_Criteria__c.Validation_Type__c, 'Hard');
        String eligType = getValidPicklistValue(Eligibility_Criteria__c.Eligibility_Type__c, 'General');

        EligibilityController.ConditionWrapper cw1 = new EligibilityController.ConditionWrapper();
        cw1.sequence = 1;
        cw1.ruleName = 'Rule One';
        cw1.objectName = 'Account';
        cw1.fieldName = 'Name';
        cw1.operator = '=';
        cw1.value = 'Acme';
        cw1.logicalOperator = 'AND';
        cw1.validationType = valType;
        cw1.eligibilityType = eligType;
        cw1.formula = 'Account.Name = \'Acme\'';

        EligibilityController.ConditionWrapper cw2 = new EligibilityController.ConditionWrapper();
        cw2.sequence = 2;
        cw2.ruleName = 'Rule Two';
        cw2.objectName = 'Contact';
        cw2.fieldName = 'Email';
        cw2.operator = '!=';
        cw2.value = 'null';
        cw2.logicalOperator = 'OR';
        cw2.validationType = valType;
        cw2.eligibilityType = eligType;
        cw2.formula = 'Contact.Email != null';

        String jsonPayload = JSON.serialize(new List<EligibilityController.ConditionWrapper>{ cw1, cw2 });

        Test.startTest();
        String result = EligibilityController.saveEligibilityCriteria(jsonPayload, yearlyScheme.Id);
        Test.stopTest();

        Assert.areEqual('SUCCESS', result, 'Expected SUCCESS returned on saving criteria');

        List<Eligibility_Criteria__c> savedList = [
            SELECT Id, Sequence__c, Validation_Type__c, Eligibility_Type__c, Formula__c, Yearly_Scheme__c
            FROM Eligibility_Criteria__c
            WHERE Yearly_Scheme__c = :yearlyScheme.Id
            ORDER BY Sequence__c ASC
        ];
        Assert.areEqual(2, savedList.size(), 'Expected 2 saved criteria records in database');
        Assert.areEqual(1, savedList[0].Sequence__c);
        Assert.areEqual('Account.Name = \'Acme\'', savedList[0].Formula__c);
        Assert.areEqual(2, savedList[1].Sequence__c);
        Assert.areEqual('Contact.Email != null', savedList[1].Formula__c);
    }

    @IsTest
    static void testSaveEligibilityCriteria_Validations() {
        Yearly_Schemes__c yearlyScheme = [
            SELECT Id
            FROM Yearly_Schemes__c
            WHERE Scheme_Items__c != null
            LIMIT 1
        ];

        // 1. Null json
        Boolean threwNull = false;
        try {
            EligibilityController.saveEligibilityCriteria(null, yearlyScheme.Id);
        } catch (AuraHandledException e) {
            threwNull = true;
        }
        Assert.isTrue(threwNull, 'Expected AuraHandledException for null wrapperDataJson');

        // 2. Blank json
        Boolean threwBlank = false;
        try {
            EligibilityController.saveEligibilityCriteria('   ', yearlyScheme.Id);
        } catch (AuraHandledException e) {
            threwBlank = true;
        }
        Assert.isTrue(threwBlank, 'Expected AuraHandledException for blank wrapperDataJson');

        // 3. Empty list json
        Boolean threwEmpty = false;
        try {
            EligibilityController.saveEligibilityCriteria('[]', yearlyScheme.Id);
        } catch (AuraHandledException e) {
            threwEmpty = true;
        }
        Assert.isTrue(threwEmpty, 'Expected AuraHandledException for empty list json');

        // 4. "null" string json
        Boolean threwNullString = false;
        try {
            EligibilityController.saveEligibilityCriteria('null', yearlyScheme.Id);
        } catch (AuraHandledException e) {
            threwNullString = true;
        }
        Assert.isTrue(threwNullString, 'Expected AuraHandledException for literal null json');
    }

    @IsTest
    static void testSaveEligibilityCriteria_DmlException() {
        EligibilityController.ConditionWrapper cw = new EligibilityController.ConditionWrapper();
        cw.sequence = 1;
        cw.formula = 'Account.Name = \'Test\'';

        String jsonPayload = JSON.serialize(new List<EligibilityController.ConditionWrapper>{ cw });

        Test.startTest();
        Boolean threwDml = false;
        try {
            EligibilityController.saveEligibilityCriteria(jsonPayload, 'InvalidYearlySchemeId');
        } catch (AuraHandledException e) {
            threwDml = true;
        }
        Test.stopTest();

        Assert.isTrue(threwDml, 'Expected AuraHandledException when invalid ID causes DML failure');
    }

    @IsTest
    static void testCheckFormulaSyntax_ValidFormulas() {
        Test.startTest();
        // 1. Simple condition
        EligibilityController.FormulaSyntaxResult r1 =
            EligibilityController.checkFormulaSyntax('Account.Name = \'Acme\'');
        Assert.isTrue(r1.isValid);
        Assert.areEqual('No syntax errors in formula.', r1.message);

        // 2. Comparison with field operand
        EligibilityController.FormulaSyntaxResult r2 =
            EligibilityController.checkFormulaSyntax('Account.BillingCity = Contact.MailingCity');
        Assert.isTrue(r2.isValid);

        // 3. Complex nested conditions with arithmetic and booleans
        String complexFormula = '((Account.AnnualRevenue >= 100000 AND Account.IsActive = true) OR ' +
            '(Contact.Age <= 50 AND Lead.Score != 0 AND Lead.Rating > 5 AND Lead.Cost < 100 AND Lead.Balance + 10 AND Lead.Diff - 5))';
        EligibilityController.FormulaSyntaxResult r3 =
            EligibilityController.checkFormulaSyntax(complexFormula);
        Assert.isTrue(r3.isValid, 'Expected complexFormula to be valid: ' + r3.message);
        Test.stopTest();
    }

    @IsTest
    static void testCheckFormulaSyntax_BlankAndNoTokens() {
        Test.startTest();
        // Null
        EligibilityController.FormulaSyntaxResult rNull =
            EligibilityController.checkFormulaSyntax(null);
        Assert.isFalse(rNull.isValid);
        Assert.areEqual('Enter a formula before checking syntax.', rNull.message);

        // Blank
        EligibilityController.FormulaSyntaxResult rBlank =
            EligibilityController.checkFormulaSyntax('    ');
        Assert.isFalse(rBlank.isValid);
        Assert.areEqual('Enter a formula before checking syntax.', rBlank.message);

        // No recognized tokens
        EligibilityController.FormulaSyntaxResult rNoTokens =
            EligibilityController.checkFormulaSyntax('@#$%^&*');
        Assert.isFalse(rNoTokens.isValid);
        Assert.areEqual('Formula must include at least one Object.Field reference.', rNoTokens.message);
        Test.stopTest();
    }

    @IsTest
    static void testCheckFormulaSyntax_InvalidStructureBranches() {
        Test.startTest();
        // 1. Unexpected token at TERM: expected field or '(' but got operator '='
        EligibilityController.FormulaSyntaxResult rTerm =
            EligibilityController.checkFormulaSyntax('= Account.Name');
        Assert.isFalse(rTerm.isValid);
        Assert.isTrue(rTerm.message.contains('Expected a field or "("'));

        // 2. Unexpected token at COMPARISON: expected operator but got another field
        EligibilityController.FormulaSyntaxResult rComp =
            EligibilityController.checkFormulaSyntax('Account.Name Account.Phone');
        Assert.isFalse(rComp.isValid);
        Assert.isTrue(rComp.message.contains('Operator is required after field'));

        // 3. Unexpected token at OPERAND: expected operand value/field but got 'AND'
        EligibilityController.FormulaSyntaxResult rOp =
            EligibilityController.checkFormulaSyntax('Account.Name = AND');
        Assert.isFalse(rOp.isValid);
        Assert.isTrue(rOp.message.contains('Value or field is required after the operator'));

        // 4. Unexpected token at AFTER: negative paren depth
        EligibilityController.FormulaSyntaxResult rParenNeg =
            EligibilityController.checkFormulaSyntax('Account.Name = \'Test\')');
        Assert.isFalse(rParenNeg.isValid);
        Assert.areEqual('Unexpected ")". Check parentheses.', rParenNeg.message);

        // 5. Unexpected token at AFTER: extra token instead of AND/OR or ')'
        EligibilityController.FormulaSyntaxResult rAfter =
            EligibilityController.checkFormulaSyntax('Account.Name = \'Test\' \'Extra\'');
        Assert.isFalse(rAfter.isValid);
        Assert.isTrue(rAfter.message.contains('Use AND / OR to combine conditions, or ")"'));

        // 6. Unbalanced parentheses (depth != 0)
        EligibilityController.FormulaSyntaxResult rUnbalanced =
            EligibilityController.checkFormulaSyntax('(Account.Name = \'Test\'');
        Assert.isFalse(rUnbalanced.isValid);
        Assert.areEqual('Parentheses are unbalanced. Add the missing ")" or "(".', rUnbalanced.message);

        // 7. Incomplete ending at COMPARISON
        EligibilityController.FormulaSyntaxResult rEndComp =
            EligibilityController.checkFormulaSyntax('Account.Name');
        Assert.isFalse(rEndComp.isValid);
        Assert.areEqual('Operator is required after the field.', rEndComp.message);

        // 8. Incomplete ending at OPERAND
        EligibilityController.FormulaSyntaxResult rEndOp =
            EligibilityController.checkFormulaSyntax('Account.Name =');
        Assert.isFalse(rEndOp.isValid);
        Assert.areEqual('Value or field is required after the operator.', rEndOp.message);

        // 9. Incomplete ending at TERM
        EligibilityController.FormulaSyntaxResult rEndTerm =
            EligibilityController.checkFormulaSyntax('Account.Name = \'Test\' AND');
        Assert.isFalse(rEndTerm.isValid);
        Assert.areEqual('Formula is incomplete. Insert a field after AND / OR or "(".', rEndTerm.message);
        Test.stopTest();
    }

    @IsTest
    static void testInnerClassesDirectInstantiation() {
        EligibilityController.ObjectFieldMaster ofm = new EligibilityController.ObjectFieldMaster();
        ofm.objectApiName = 'Account';
        ofm.objectLabel = 'Account Label';
        ofm.fieldOptions = new Map<String, String>{ 'Name' => 'Name' };
        Assert.areEqual('Account', ofm.objectApiName);
        Assert.areEqual('Account Label', ofm.objectLabel);
        Assert.areEqual(1, ofm.fieldOptions.size());

        EligibilityController.ConditionWrapper cw = new EligibilityController.ConditionWrapper();
        cw.sequence = 1;
        cw.ruleName = 'Rule';
        cw.objectName = 'Account';
        cw.fieldName = 'Name';
        cw.operator = '=';
        cw.value = '10';
        cw.logicalOperator = 'AND';
        cw.validationType = 'Hard';
        cw.eligibilityType = 'General';
        cw.formula = 'Account.Name = 10';
        Assert.areEqual(1, cw.sequence);
        Assert.areEqual('Rule', cw.ruleName);

        EligibilityController.FormulaSyntaxResult fsr = new EligibilityController.FormulaSyntaxResult();
        fsr.isValid = true;
        fsr.message = 'Ok';
        Assert.isTrue(fsr.isValid);
        Assert.areEqual('Ok', fsr.message);
    }
}