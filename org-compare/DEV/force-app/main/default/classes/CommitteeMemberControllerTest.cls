@IsTest
private class CommitteeMemberControllerTest {

    private static String getValidFieldValue(Schema.SObjectField field, String fallbackText) {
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
        Yearly_Schemes__c emptyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert new List<Yearly_Schemes__c>{ yearlyScheme, emptyScheme };

        String titleVal = getValidFieldValue(Committee_Master__c.Title__c, null);
        String stateVal = getValidFieldValue(Committee_Master__c.State__c, 'Delhi');
        String countryVal = getValidFieldValue(Committee_Master__c.Country__c, 'India');
        String desigVal = getValidFieldValue(Committee_Master__c.Designation__c, 'Professor');
        String deptVal = getValidFieldValue(Committee_Master__c.Department__c, 'Genetics');

        Committee_Master__c masterBoth = new Committee_Master__c(
            First_Name__c = 'Alice',
            Last_Name__c = 'Smith',
            Email__c = 'alice.smith@test.com',
            Mobile_Number__c = '9876543210',
            Alternative_Mobile_Number__c = '9876543211',
            Organisation_Name__c = 'AIIMS',
            Designation__c = desigVal,
            Department__c = deptVal,
            Title__c = titleVal,
            City__c = 'New Delhi',
            State__c = stateVal,
            Country__c = countryVal,
            Active__c = true
        );
        Committee_Master__c masterFirstOnly = new Committee_Master__c(
            First_Name__c = 'Bob',
            Last_Name__c = null,
            Email__c = 'bob@test.com',
            Mobile_Number__c = '9876543212',
            Organisation_Name__c = 'IIT Delhi',
            Active__c = true
        );
        Committee_Master__c masterLastOnly = new Committee_Master__c(
            First_Name__c = null,
            Last_Name__c = 'Johnson',
            Email__c = 'johnson@test.com',
            Mobile_Number__c = '9876543213',
            Organisation_Name__c = 'IISc',
            Active__c = true
        );
        Committee_Master__c masterNeither = new Committee_Master__c(
            First_Name__c = null,
            Last_Name__c = null,
            Email__c = 'neither@test.com',
            Mobile_Number__c = '9876543214',
            Organisation_Name__c = 'NCBS',
            Active__c = true
        );
        Committee_Master__c masterInactive = new Committee_Master__c(
            First_Name__c = 'Inactive',
            Last_Name__c = 'Person',
            Email__c = 'inactive@test.com',
            Active__c = false
        );
        Committee_Master__c masterToCreate = new Committee_Master__c(
            First_Name__c = 'Charlie',
            Last_Name__c = 'Brown',
            Email__c = 'charlie.brown@test.com',
            Mobile_Number__c = '9876543215',
            Alternative_Mobile_Number__c = '9876543216',
            Organisation_Name__c = 'CSIR',
            Designation__c = desigVal,
            Department__c = deptVal,
            Title__c = titleVal,
            City__c = 'Bengaluru',
            State__c = stateVal,
            Country__c = countryVal,
            Active__c = true
        );
        insert new List<Committee_Master__c>{
            masterBoth,
            masterFirstOnly,
            masterLastOnly,
            masterNeither,
            masterInactive,
            masterToCreate
        };

        String typeVal = getValidFieldValue(Committee_Member__c.Type__c, 'DCM');
        Committee_Member__c member1 = new Committee_Member__c(
            Committee_Master__c = masterBoth.Id,
            Yearly_Schemes__c = yearlyScheme.Id,
            Sequence__c = 5,
            Type__c = typeVal
        );
        Committee_Member__c member2 = new Committee_Member__c(
            Committee_Master__c = masterFirstOnly.Id,
            Yearly_Schemes__c = yearlyScheme.Id,
            Sequence__c = null,
            Type__c = typeVal
        );
        insert new List<Committee_Member__c>{ member1, member2 };
    }

    @IsTest
    static void testGetActiveCommitteeMasters_WithYearlyScheme() {
        Yearly_Schemes__c scheme = [
            SELECT Id
            FROM Yearly_Schemes__c
            WHERE Scheme_Items__c != null
            ORDER BY CreatedDate ASC
            LIMIT 1
        ];

        Test.startTest();
        List<CommitteeMemberController.MasterRow> rows =
            CommitteeMemberController.getActiveCommitteeMasters(scheme.Id);
        Test.stopTest();

        Assert.isNotNull(rows, 'Expected rows list to be non-null');
        Assert.areEqual(5, rows.size(), 'Expected 5 active masters returned (inactive excluded)');

        Map<Id, CommitteeMemberController.MasterRow> rowByMasterId = new Map<Id, CommitteeMemberController.MasterRow>();
        for (CommitteeMemberController.MasterRow r : rows) {
            rowByMasterId.put(r.masterId, r);
        }

        Committee_Master__c masterBoth = [SELECT Id FROM Committee_Master__c WHERE First_Name__c = 'Alice' LIMIT 1];
        Committee_Master__c masterFirstOnly = [SELECT Id FROM Committee_Master__c WHERE First_Name__c = 'Bob' LIMIT 1];
        Committee_Master__c masterLastOnly = [SELECT Id FROM Committee_Master__c WHERE Last_Name__c = 'Johnson' LIMIT 1];
        Committee_Master__c masterNeither = [SELECT Id FROM Committee_Master__c WHERE Email__c = 'neither@test.com' LIMIT 1];

        // 1. Master Both (already added, sequence 5)
        CommitteeMemberController.MasterRow rowBoth = rowByMasterId.get(masterBoth.Id);
        Assert.isNotNull(rowBoth);
        Assert.areEqual('Alice Smith', rowBoth.fullName);
        Assert.isTrue(rowBoth.alreadyAdded);
        Assert.isTrue(rowBoth.addedMessage.contains('Already added by'));
        Assert.areEqual(5, rowBoth.existingSequence);
        Assert.isNotNull(rowBoth.existingType);

        // 2. Master First Only (already added, sequence null)
        CommitteeMemberController.MasterRow rowFirstOnly = rowByMasterId.get(masterFirstOnly.Id);
        Assert.isNotNull(rowFirstOnly);
        Assert.areEqual('Bob', rowFirstOnly.fullName);
        Assert.isTrue(rowFirstOnly.alreadyAdded);
        Assert.isNull(rowFirstOnly.existingSequence);

        // 3. Master Last Only (not added)
        CommitteeMemberController.MasterRow rowLastOnly = rowByMasterId.get(masterLastOnly.Id);
        Assert.isNotNull(rowLastOnly);
        Assert.areEqual('Johnson', rowLastOnly.fullName);
        Assert.isFalse(rowLastOnly.alreadyAdded);
        Assert.areEqual('', rowLastOnly.addedMessage);

        // 4. Master Neither (both null names)
        CommitteeMemberController.MasterRow rowNeither = rowByMasterId.get(masterNeither.Id);
        Assert.isNotNull(rowNeither);
        Assert.areEqual('', rowNeither.fullName);
        Assert.isFalse(rowNeither.alreadyAdded);
    }

    @IsTest
    static void testGetActiveCommitteeMasters_NullYearlyScheme() {
        Test.startTest();
        List<CommitteeMemberController.MasterRow> rows =
            CommitteeMemberController.getActiveCommitteeMasters(null);
        Test.stopTest();

        Assert.isNotNull(rows, 'Expected non-null list');
        Assert.areEqual(5, rows.size(), 'Expected 5 active masters returned');
        for (CommitteeMemberController.MasterRow r : rows) {
            Assert.isFalse(r.alreadyAdded, 'Expected alreadyAdded to be false when yearlySchemeId is null');
            Assert.areEqual('', r.addedMessage);
        }
    }

    @IsTest
    static void testGetMaxSequence() {
        List<Yearly_Schemes__c> schemes = [
            SELECT Id
            FROM Yearly_Schemes__c
            WHERE Scheme_Items__c != null
            ORDER BY CreatedDate ASC
        ];
        Yearly_Schemes__c schemeWithMembers = schemes[0];
        Yearly_Schemes__c emptyScheme = schemes[1];

        Test.startTest();
        Integer maxSeqWithMembers = CommitteeMemberController.getMaxSequence(schemeWithMembers.Id);
        Integer maxSeqEmpty = CommitteeMemberController.getMaxSequence(emptyScheme.Id);
        Test.stopTest();

        Assert.areEqual(5, maxSeqWithMembers, 'Expected max sequence to be 5');
        Assert.areEqual(0, maxSeqEmpty, 'Expected max sequence to be 0 for scheme with no members');
    }

    @IsTest
    static void testGetTypePicklistValues() {
        Test.startTest();
        List<CommitteeMemberController.PicklistOption> options =
            CommitteeMemberController.getTypePicklistValues();
        Test.stopTest();

        Assert.isNotNull(options, 'Expected non-null picklist options');
        Assert.isFalse(options.isEmpty(), 'Expected picklist options for Type__c');
        for (CommitteeMemberController.PicklistOption opt : options) {
            Assert.isNotNull(opt.label);
            Assert.isNotNull(opt.value);
        }
    }

    @IsTest
    static void testCreateCommitteeMembers_Success() {
        Yearly_Schemes__c scheme = [
            SELECT Id
            FROM Yearly_Schemes__c
            WHERE Scheme_Items__c != null
            ORDER BY CreatedDate ASC
            LIMIT 1
        ];

        Committee_Master__c masterLastOnly = [
            SELECT Id
            FROM Committee_Master__c
            WHERE Last_Name__c = 'Johnson'
            LIMIT 1
        ];
        Committee_Master__c masterToCreate = [
            SELECT Id, First_Name__c, Last_Name__c, Email__c, Mobile_Number__c,
                   Alternative_Mobile_Number__c, Organisation_Name__c, Designation__c,
                   Department__c, Title__c, City__c, State__c, Country__c
            FROM Committee_Master__c
            WHERE First_Name__c = 'Charlie'
            LIMIT 1
        ];

        String typeVal = getValidFieldValue(Committee_Member__c.Type__c, 'DCM');
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        rows.add(new Map<String, Object>{
            'masterId' => (String) masterLastOnly.Id,
            'typeValue' => typeVal,
            'isReview' => true,
            'sequence' => 6
        });
        rows.add(new Map<String, Object>{
            'masterId' => (String) masterToCreate.Id,
            'typeValue' => typeVal,
            'isReview' => null,
            'sequence' => 7
        });
        String jsonPayload = JSON.serialize(rows);

        Test.startTest();
        Integer insertedCount = CommitteeMemberController.createCommitteeMembers(scheme.Id, jsonPayload);
        Test.stopTest();

        Assert.areEqual(2, insertedCount, 'Expected 2 members inserted');

        List<Committee_Member__c> createdMembers = [
            SELECT Id, Committee_Master__c, First_Name__c, Last_Name__c, Email__c,
                   Mobile_Number__c, Alternative_Mobile_Number__c, Organisation_Name__c,
                   Designation__c, Department__c, Title__c, City__c, State__c, Country__c,
                   Type__c, Is_Committee_Review__c, Sequence__c
            FROM Committee_Member__c
            WHERE Yearly_Schemes__c = :scheme.Id
              AND Committee_Master__c IN (:masterLastOnly.Id, :masterToCreate.Id)
        ];
        Assert.areEqual(2, createdMembers.size(), 'Expected 2 new records in database');

        for (Committee_Member__c cm : createdMembers) {
            if (cm.Committee_Master__c == masterToCreate.Id) {
                Assert.areEqual('Charlie', cm.First_Name__c);
                Assert.areEqual('Brown', cm.Last_Name__c);
                Assert.areEqual('charlie.brown@test.com', cm.Email__c);
                Assert.areEqual('9876543215', cm.Mobile_Number__c);
                Assert.areEqual('9876543216', cm.Alternative_Mobile_Number__c);
                Assert.areEqual('CSIR', cm.Organisation_Name__c);
                Assert.areEqual(masterToCreate.Designation__c, cm.Designation__c);
                Assert.areEqual(masterToCreate.Department__c, cm.Department__c);
                Assert.areEqual(masterToCreate.Title__c, cm.Title__c);
                Assert.areEqual('Bengaluru', cm.City__c);
                Assert.areEqual(masterToCreate.State__c, cm.State__c);
                Assert.areEqual(masterToCreate.Country__c, cm.Country__c);
                Assert.areEqual(typeVal, cm.Type__c);
                Assert.isFalse(cm.Is_Committee_Review__c, 'Expected false when isReview is null');
                Assert.areEqual(7, cm.Sequence__c);
            } else if (cm.Committee_Master__c == masterLastOnly.Id) {
                Assert.isNull(cm.First_Name__c);
                Assert.areEqual('Johnson', cm.Last_Name__c);
                Assert.isTrue(cm.Is_Committee_Review__c, 'Expected true when isReview is true');
                Assert.areEqual(6, cm.Sequence__c);
            }
        }
    }

    @IsTest
    static void testCreateCommitteeMembers_Validations() {
        Yearly_Schemes__c scheme = [
            SELECT Id
            FROM Yearly_Schemes__c
            WHERE Scheme_Items__c != null
            ORDER BY CreatedDate ASC
            LIMIT 1
        ];

        Committee_Master__c masterBoth = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Alice'
            LIMIT 1
        ];
        Committee_Master__c masterToCreate = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Charlie'
            LIMIT 1
        ];
        Committee_Master__c masterInactive = [
            SELECT Id
            FROM Committee_Master__c
            WHERE Active__c = false
            LIMIT 1
        ];

        String typeVal = getValidFieldValue(Committee_Member__c.Type__c, 'DCM');

        // 1. yearlySchemeId is null
        Boolean threwNullScheme = false;
        try {
            CommitteeMemberController.createCommitteeMembers(null, '[]');
        } catch (AuraHandledException e) {
            threwNullScheme = true;
        }
        Assert.isTrue(threwNullScheme, 'Expected AuraHandledException for null yearlySchemeId');

        // 2. selectedRowsJson is null
        Boolean threwNullJson = false;
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, null);
        } catch (AuraHandledException e) {
            threwNullJson = true;
        }
        Assert.isTrue(threwNullJson, 'Expected AuraHandledException for null selectedRowsJson');

        // 3. selectedRowsJson is blank
        Boolean threwBlankJson = false;
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, '   ');
        } catch (AuraHandledException e) {
            threwBlankJson = true;
        }
        Assert.isTrue(threwBlankJson, 'Expected AuraHandledException for blank selectedRowsJson');

        // 4. selectedRows is empty list
        Boolean threwEmptyList = false;
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, '[]');
        } catch (AuraHandledException e) {
            threwEmptyList = true;
        }
        Assert.isTrue(threwEmptyList, 'Expected AuraHandledException for empty selectedRows list');

        // 5. Missing masterId
        Boolean threwMissingMasterId = false;
        String jsonMissingMaster = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{
                'masterId' => null,
                'typeValue' => typeVal,
                'sequence' => 1
            }
        });
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, jsonMissingMaster);
        } catch (AuraHandledException e) {
            threwMissingMasterId = true;
        }
        Assert.isTrue(threwMissingMasterId, 'Expected AuraHandledException for missing masterId');

        // 6. Missing typeValue
        Boolean threwMissingType = false;
        String jsonMissingType = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{
                'masterId' => (String) masterToCreate.Id,
                'typeValue' => '',
                'sequence' => 1
            }
        });
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, jsonMissingType);
        } catch (AuraHandledException e) {
            threwMissingType = true;
        }
        Assert.isTrue(threwMissingType, 'Expected AuraHandledException for missing typeValue');

        // 7. Missing sequence
        Boolean threwMissingSeq = false;
        String jsonMissingSeq = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{
                'masterId' => (String) masterToCreate.Id,
                'typeValue' => typeVal,
                'sequence' => null
            }
        });
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, jsonMissingSeq);
        } catch (AuraHandledException e) {
            threwMissingSeq = true;
        }
        Assert.isTrue(threwMissingSeq, 'Expected AuraHandledException for missing sequence');

        // 8. Member already added to this Yearly Scheme
        Boolean threwAlreadyAdded = false;
        String jsonAlreadyAdded = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{
                'masterId' => (String) masterBoth.Id,
                'typeValue' => typeVal,
                'sequence' => 10
            }
        });
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, jsonAlreadyAdded);
        } catch (AuraHandledException e) {
            threwAlreadyAdded = true;
        }
        Assert.isTrue(threwAlreadyAdded, 'Expected AuraHandledException for already added masterId');

        // 9. Inactive / not found master (resulting in empty membersToInsert)
        Boolean threwNoValidBuilt = false;
        String jsonInactive = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{
                'masterId' => (String) masterInactive.Id,
                'typeValue' => typeVal,
                'sequence' => 10
            }
        });
        try {
            CommitteeMemberController.createCommitteeMembers(scheme.Id, jsonInactive);
        } catch (AuraHandledException e) {
            threwNoValidBuilt = true;
        }
        Assert.isTrue(threwNoValidBuilt, 'Expected AuraHandledException when no valid active masters found');
    }

    @IsTest
    static void testCreateCommitteeMembers_DmlException() {
        Committee_Master__c masterToCreate = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Charlie'
            LIMIT 1
        ];

        Id fakeYearlySchemeId = Yearly_Schemes__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
        String typeVal = getValidFieldValue(Committee_Member__c.Type__c, 'DCM');
        String jsonPayload = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{
                'masterId' => (String) masterToCreate.Id,
                'typeValue' => typeVal,
                'sequence' => 1
            }
        });

        Test.startTest();
        Boolean threwDml = false;
        try {
            CommitteeMemberController.createCommitteeMembers(fakeYearlySchemeId, jsonPayload);
        } catch (AuraHandledException e) {
            threwDml = true;
        }
        Test.stopTest();

        Assert.isTrue(threwDml, 'Expected AuraHandledException on invalid Yearly_Schemes__c foreign key DML error');
    }

    @IsTest
    static void testInnerClassesDirectInstantiation() {
        CommitteeMemberController.MasterRow mr = new CommitteeMemberController.MasterRow();
        mr.masterId = null;
        mr.fullName = 'Test';
        mr.email = 'test@example.com';
        mr.phone = '123';
        mr.organisationName = 'Org';
        mr.alreadyAdded = false;
        mr.addedMessage = 'Msg';
        mr.existingSequence = 1;
        mr.existingType = 'DCM';
        Assert.areEqual('Test', mr.fullName);

        CommitteeMemberController.CommitteeMemberInput cmi = new CommitteeMemberController.CommitteeMemberInput();
        cmi.masterId = null;
        cmi.typeValue = 'DCM';
        cmi.isReview = true;
        cmi.sequence = 2;
        Assert.areEqual(2, cmi.sequence);

        CommitteeMemberController.PicklistOption po = new CommitteeMemberController.PicklistOption('Label 1', 'Value 1');
        Assert.areEqual('Label 1', po.label);
        Assert.areEqual('Value 1', po.value);
    }
}