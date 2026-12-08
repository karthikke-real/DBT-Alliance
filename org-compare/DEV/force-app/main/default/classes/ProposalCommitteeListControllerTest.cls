@IsTest
private class ProposalCommitteeListControllerTest {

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

        String titleVal = getValidPicklistValue(Committee_Master__c.Title__c, null);

        Committee_Master__c master1 = new Committee_Master__c(
            Title__c = titleVal,
            First_Name__c = 'Amit',
            Last_Name__c = 'Sharma',
            Email__c = 'amit.sharma@test.com',
            Mobile_Number__c = '9999999991',
            Alternative_Mobile_Number__c = '8888888881',
            Organisation_Name__c = 'IIT Delhi',
            Department__c = 'Biotech',
            Designation__c = 'Professor',
            City__c = 'New Delhi',
            State__c = 'Delhi',
            Country__c = 'India'
        );
        Committee_Master__c master2 = new Committee_Master__c(
            Title__c = titleVal,
            First_Name__c = 'Bhavna',
            Last_Name__c = 'Patel',
            Email__c = 'bhavna.patel@test.com',
            Mobile_Number__c = '9999999992',
            Organisation_Name__c = 'AIIMS',
            City__c = 'New Delhi'
        );
        Committee_Master__c master3 = new Committee_Master__c(
            First_Name__c = 'Chetan',
            Last_Name__c = 'Kumar',
            Email__c = 'chetan.kumar@test.com',
            Organisation_Name__c = 'CSIR'
        );
        insert new List<Committee_Master__c>{ master1, master2, master3 };

        String typeVal = getValidPicklistValue(Committee_Member__c.Type__c, 'DCM');

        // member1 and member2 belong to the Yearly Scheme
        Committee_Member__c member1 = new Committee_Member__c(
            Committee_Master__c = master1.Id,
            Yearly_Schemes__c = yearlyScheme.Id,
            Type__c = typeVal,
            First_Name__c = 'Amit',
            Last_Name__c = 'Sharma'
        );
        Committee_Member__c member2 = new Committee_Member__c(
            Committee_Master__c = master2.Id,
            Yearly_Schemes__c = yearlyScheme.Id,
            Type__c = typeVal,
            First_Name__c = 'Bhavna',
            Last_Name__c = 'Patel'
        );
        insert new List<Committee_Member__c>{ member1, member2 };

        Proposal__c prop1 = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Committee Proposal 1',
            Proposal_Status__c = 'Draft',
            Application_Stages__c = 'Prelims'
        );
        Proposal__c propReview = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Committee Proposal Review',
            Proposal_Status__c = 'Committee Review',
            Application_Stages__c = 'Prelims'
        );
        insert new List<Proposal__c>{ prop1, propReview };

        Proposal_Committee__c pc = new Proposal_Committee__c(
            Proposal__c = prop1.Id,
            Committee_Member__c = member1.Id,
            Status__c = 'Assigned',
            Type__c = typeVal,
            Committee_Reviewer__c = false,
            Application_Stages__c = 'Prelims',
            Reviewer_Response__c = 'Accepted',
            Conflict_Status__c = 'No Conflict',
            Reason_for_conflict__c = null,
            Overall_Score__c = 85.5
        );
        insert pc;
    }

    @IsTest
    static void testGetProposalCommitteeRecords_Success() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Committee Proposal 1'
            LIMIT 1
        ];

        Test.startTest();
        List<ProposalCommitteeListController.CommitteeRowWrapper> results =
            ProposalCommitteeListController.getProposalCommitteeRecords(prop.Id);
        Test.stopTest();

        Assert.isNotNull(results, 'Expected non-null list');
        Assert.areEqual(1, results.size(), 'Expected 1 committee record');
        ProposalCommitteeListController.CommitteeRowWrapper row = results[0];
        Assert.isNotNull(row.id);
        Assert.isNotNull(row.type);
        Assert.areEqual('Assigned', row.status);
        Assert.isFalse(row.committeeReviewer);
        Assert.areEqual('Accepted', row.reviewerResponse);
        Assert.areEqual('No Conflict', row.conflictStatus);
        Assert.areEqual(85.5, row.overallScore);
    }

    @IsTest
    static void testGetProposalCommitteeRecords_NullProposalId() {
        Test.startTest();
        List<ProposalCommitteeListController.CommitteeRowWrapper> results =
            ProposalCommitteeListController.getProposalCommitteeRecords(null);
        Test.stopTest();

        Assert.isNotNull(results);
        Assert.isTrue(results.isEmpty(), 'Expected empty list for null proposalId');
    }

    @IsTest
    static void testUpdateCommitteeRows_Success() {
        Proposal_Committee__c pc = [
            SELECT Id, Type__c, Committee_Reviewer__c
            FROM Proposal_Committee__c
            LIMIT 1
        ];

        String typeVal = getValidPicklistValue(Proposal_Committee__c.Type__c, 'DCM');
        List<ProposalCommitteeListController.CommitteeRowUpdate> updates =
            new List<ProposalCommitteeListController.CommitteeRowUpdate>();

        ProposalCommitteeListController.CommitteeRowUpdate u =
            new ProposalCommitteeListController.CommitteeRowUpdate();
        u.id = pc.Id;
        u.type = typeVal;
        u.committeeReviewer = true;
        updates.add(u);

        String jsonPayload = JSON.serialize(updates);

        Test.startTest();
        ProposalCommitteeListController.updateCommitteeRows(jsonPayload);
        Test.stopTest();

        Proposal_Committee__c updated = [
            SELECT Id, Committee_Reviewer__c, Type__c
            FROM Proposal_Committee__c
            WHERE Id = :pc.Id
        ];
        Assert.isTrue(updated.Committee_Reviewer__c, 'Expected committee reviewer to be updated to true');
        Assert.areEqual(typeVal, updated.Type__c);
    }

    @IsTest
    static void testUpdateCommitteeRows_ValidationsAndExceptions() {
        // 1. Invalid JSON
        Boolean threwInvalidJson = false;
        try {
            ProposalCommitteeListController.updateCommitteeRows('{invalidJson');
        } catch (AuraHandledException e) {
            threwInvalidJson = true;
        }
        Assert.isTrue(threwInvalidJson, 'Expected AuraHandledException for invalid JSON');

        // 2. Blank JSON
        Boolean threwBlank = false;
        try {
            ProposalCommitteeListController.updateCommitteeRows('   ');
        } catch (AuraHandledException e) {
            threwBlank = true;
        }
        Assert.isTrue(threwBlank, 'Expected AuraHandledException for blank JSON');

        // 3. Null JSON
        Boolean threwNull = false;
        try {
            ProposalCommitteeListController.updateCommitteeRows(null);
        } catch (AuraHandledException e) {
            threwNull = true;
        }
        Assert.isTrue(threwNull, 'Expected AuraHandledException for null JSON');

        // 4. Empty list JSON
        Boolean threwEmpty = false;
        try {
            ProposalCommitteeListController.updateCommitteeRows('[]');
        } catch (AuraHandledException e) {
            threwEmpty = true;
        }
        Assert.isTrue(threwEmpty, 'Expected AuraHandledException for empty list JSON');

        // 5. DML Exception (Fake ID)
        Id fakePcId = Proposal_Committee__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
        ProposalCommitteeListController.CommitteeRowUpdate badUpdate =
            new ProposalCommitteeListController.CommitteeRowUpdate();
        badUpdate.id = fakePcId;
        badUpdate.type = 'DCM';
        badUpdate.committeeReviewer = false;

        Boolean threwDml = false;
        try {
            ProposalCommitteeListController.updateCommitteeRows(
                JSON.serialize(new List<ProposalCommitteeListController.CommitteeRowUpdate>{ badUpdate })
            );
        } catch (AuraHandledException e) {
            threwDml = true;
        }
        Assert.isTrue(threwDml, 'Expected AuraHandledException when update DML fails');
    }

    @IsTest
    static void testGetCommitteeMasters() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Committee Proposal 1'
            LIMIT 1
        ];
        Committee_Master__c master1 = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Amit'
            LIMIT 1
        ];

        Test.startTest();
        // Null proposalId
        List<ProposalCommitteeListController.CommitteeMasterWrapper> nullResults =
            ProposalCommitteeListController.getCommitteeMasters(null);
        Assert.isFalse(nullResults.isEmpty());
        for (ProposalCommitteeListController.CommitteeMasterWrapper w : nullResults) {
            Assert.isFalse(w.alreadyAdded);
        }

        // Valid proposalId
        List<ProposalCommitteeListController.CommitteeMasterWrapper> results =
            ProposalCommitteeListController.getCommitteeMasters(prop.Id);
        Test.stopTest();

        Assert.isFalse(results.isEmpty());
        Boolean foundMaster1 = false;
        for (ProposalCommitteeListController.CommitteeMasterWrapper w : results) {
            if (w.id == master1.Id) {
                foundMaster1 = true;
                Assert.isTrue(w.alreadyAdded, 'Expected master1 to be marked as already added');
                Assert.isTrue(w.name.contains('Amit Sharma'));
                Assert.areEqual('amit.sharma@test.com', w.email);
                Assert.areEqual('IIT Delhi', w.organization);
            } else {
                Assert.isFalse(w.alreadyAdded, 'Expected other masters to not be marked as already added');
            }
        }
        Assert.isTrue(foundMaster1, 'Expected master1 to be found in results');
    }

    @IsTest
    static void testAddCommitteeMasters_Success_WithAndWithoutExistingMember() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Committee Proposal 1'
            LIMIT 1
        ];
        Committee_Master__c master1 = [SELECT Id FROM Committee_Master__c WHERE First_Name__c = 'Amit' LIMIT 1];
        Committee_Master__c master2 = [SELECT Id FROM Committee_Master__c WHERE First_Name__c = 'Bhavna' LIMIT 1];
        Committee_Master__c master3 = [SELECT Id FROM Committee_Master__c WHERE First_Name__c = 'Chetan' LIMIT 1];

        String typeVal = getValidPicklistValue(Proposal_Committee__c.Type__c, 'DCM');

        // master1: already on proposal (tests lines 121-129 skipping)
        // master2: has Committee_Member__c on Yearly Scheme (tests reuse member and line 156 continue)
        // master3: does NOT have Committee_Member__c on Yearly Scheme (tests creating new Committee_Member__c)
        List<ProposalCommitteeListController.MasterSelection> selections =
            new List<ProposalCommitteeListController.MasterSelection>();

        ProposalCommitteeListController.MasterSelection sel1 = new ProposalCommitteeListController.MasterSelection();
        sel1.masterId = master1.Id;
        sel1.type = typeVal;
        sel1.committeeReviewer = false;

        ProposalCommitteeListController.MasterSelection sel2 = new ProposalCommitteeListController.MasterSelection();
        sel2.masterId = master2.Id;
        sel2.type = typeVal;
        sel2.committeeReviewer = true;

        ProposalCommitteeListController.MasterSelection sel3 = new ProposalCommitteeListController.MasterSelection();
        sel3.masterId = master3.Id;
        sel3.type = typeVal;
        sel3.committeeReviewer = false;

        selections.add(sel1);
        selections.add(sel2);
        selections.add(sel3);

        String jsonPayload = JSON.serialize(selections);

        Test.startTest();
        ProposalCommitteeListController.addCommitteeMasters(prop.Id, jsonPayload);
        Test.stopTest();

        List<Proposal_Committee__c> pcs = [
            SELECT Id, Committee_Member__r.Committee_Master__c, Committee_Reviewer__c, Status__c, Type__c
            FROM Proposal_Committee__c
            WHERE Proposal__c = :prop.Id
        ];
        Assert.areEqual(3, pcs.size(), 'Expected 3 proposal committee records (1 original + 2 newly added)');

        Set<Id> addedMasterIds = new Set<Id>();
        for (Proposal_Committee__c p : pcs) {
            addedMasterIds.add(p.Committee_Member__r.Committee_Master__c);
            if (p.Committee_Member__r.Committee_Master__c == master2.Id) {
                Assert.isTrue(p.Committee_Reviewer__c);
            }
        }
        Assert.isTrue(addedMasterIds.contains(master2.Id));
        Assert.isTrue(addedMasterIds.contains(master3.Id));
    }

    @IsTest
    static void testAddCommitteeMasters_WithCommitteeReviewStatus() {
        Proposal__c propReview = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Committee Proposal Review'
            LIMIT 1
        ];
        Committee_Master__c master3 = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Chetan'
            LIMIT 1
        ];

        String typeVal = getValidPicklistValue(Proposal_Committee__c.Type__c, 'DCM');

        ProposalCommitteeListController.MasterSelection sel = new ProposalCommitteeListController.MasterSelection();
        sel.masterId = master3.Id;
        sel.type = typeVal;
        sel.committeeReviewer = true;

        String jsonPayload = JSON.serialize(new List<ProposalCommitteeListController.MasterSelection>{ sel });

        Test.startTest();
        ProposalCommitteeListController.addCommitteeMasters(propReview.Id, jsonPayload);
        Test.stopTest();

        List<Proposal_Committee__c> pcs = [
            SELECT Id, Committee_Member__r.Committee_Master__c
            FROM Proposal_Committee__c
            WHERE Proposal__c = :propReview.Id
        ];
        Assert.areEqual(1, pcs.size(), 'Expected 1 record added during Committee Review status');
        Assert.areEqual(master3.Id, pcs[0].Committee_Member__r.Committee_Master__c);
    }

    @IsTest
    static void testAddCommitteeMasters_ValidationsAndExceptions() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Committee Proposal 1'
            LIMIT 1
        ];
        Committee_Master__c master1 = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Amit'
            LIMIT 1
        ];
        Committee_Master__c master2 = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Bhavna'
            LIMIT 1
        ];

        String typeVal = getValidPicklistValue(Proposal_Committee__c.Type__c, 'DCM');

        // 1. Null proposalId
        Boolean threwNullProp = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(null, '[]');
        } catch (AuraHandledException e) {
            threwNullProp = true;
        }
        Assert.isTrue(threwNullProp, 'Expected AuraHandledException for null proposalId');

        // 2. Invalid JSON
        Boolean threwInvalidJson = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(prop.Id, '{invalidJson');
        } catch (AuraHandledException e) {
            threwInvalidJson = true;
        }
        Assert.isTrue(threwInvalidJson, 'Expected AuraHandledException for invalid JSON');

        // 3. Null / blank selections
        Boolean threwBlankJson = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(prop.Id, '   ');
        } catch (AuraHandledException e) {
            threwBlankJson = true;
        }
        Assert.isTrue(threwBlankJson, 'Expected AuraHandledException for blank JSON');

        // 4. Empty list selections
        Boolean threwEmpty = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(prop.Id, '[]');
        } catch (AuraHandledException e) {
            threwEmpty = true;
        }
        Assert.isTrue(threwEmpty, 'Expected AuraHandledException for empty selections');

        // 5. Missing masterId
        ProposalCommitteeListController.MasterSelection selMissingMaster =
            new ProposalCommitteeListController.MasterSelection();
        selMissingMaster.masterId = null;
        selMissingMaster.type = typeVal;

        Boolean threwMissingMaster = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(
                prop.Id,
                JSON.serialize(new List<ProposalCommitteeListController.MasterSelection>{ selMissingMaster })
            );
        } catch (AuraHandledException e) {
            threwMissingMaster = true;
        }
        Assert.isTrue(threwMissingMaster, 'Expected AuraHandledException for missing masterId');

        // 6. Missing type
        ProposalCommitteeListController.MasterSelection selMissingType =
            new ProposalCommitteeListController.MasterSelection();
        selMissingType.masterId = master2.Id;
        selMissingType.type = '';

        Boolean threwMissingType = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(
                prop.Id,
                JSON.serialize(new List<ProposalCommitteeListController.MasterSelection>{ selMissingType })
            );
        } catch (AuraHandledException e) {
            threwMissingType = true;
        }
        Assert.isTrue(threwMissingType, 'Expected AuraHandledException for missing type');

        // 7. All selected masters are already on proposal
        ProposalCommitteeListController.MasterSelection selAlreadyOnProp =
            new ProposalCommitteeListController.MasterSelection();
        selAlreadyOnProp.masterId = master1.Id;
        selAlreadyOnProp.type = typeVal;

        Boolean threwAlreadyAdded = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(
                prop.Id,
                JSON.serialize(new List<ProposalCommitteeListController.MasterSelection>{ selAlreadyOnProp })
            );
        } catch (AuraHandledException e) {
            threwAlreadyAdded = true;
        }
        Assert.isTrue(threwAlreadyAdded, 'Expected AuraHandledException when all selected masters already on proposal');

        // 8. DML Exception (value too long)
        String longType = 'A'.repeat(300);
        ProposalCommitteeListController.MasterSelection selLongType =
            new ProposalCommitteeListController.MasterSelection();
        selLongType.masterId = master2.Id;
        selLongType.type = longType;

        Boolean threwDml = false;
        try {
            ProposalCommitteeListController.addCommitteeMasters(
                prop.Id,
                JSON.serialize(new List<ProposalCommitteeListController.MasterSelection>{ selLongType })
            );
        } catch (AuraHandledException e) {
            threwDml = true;
        }
        Assert.isTrue(threwDml, 'Expected AuraHandledException when insert DML fails');
    }

    @IsTest
    static void testInnerClassWrappersDirectInstantiation() {
        Committee_Master__c cmBlankParts = new Committee_Master__c(
            First_Name__c = 'OnlyFirstName'
        );
        ProposalCommitteeListController.CommitteeMasterWrapper cmw =
            new ProposalCommitteeListController.CommitteeMasterWrapper(cmBlankParts, true);
        Assert.areEqual('OnlyFirstName', cmw.name);
        Assert.isTrue(cmw.alreadyAdded);

        Proposal_Committee__c pc = new Proposal_Committee__c(
            Type__c = 'DCM',
            Status__c = 'Assigned',
            Committee_Reviewer__c = false,
            Reviewer_Response__c = 'Declined',
            Conflict_Status__c = 'Conflict',
            Reason_for_conflict__c = 'Personal reason',
            Overall_Score__c = 42.0
        );
        ProposalCommitteeListController.CommitteeRowWrapper crw =
            new ProposalCommitteeListController.CommitteeRowWrapper(pc);
        Assert.areEqual('Declined', crw.reviewerResponse);
        Assert.areEqual('Conflict', crw.conflictStatus);
        Assert.areEqual('Personal reason', crw.conflictReason);
        Assert.areEqual(42.0, crw.overallScore);
    }

    @IsTest
    static void testAddCommitteeMasters_WithNonExistentMasterIdFallback() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Committee Proposal 1'
            LIMIT 1
        ];
        Committee_Master__c master2 = [
            SELECT Id
            FROM Committee_Master__c
            WHERE First_Name__c = 'Bhavna'
            LIMIT 1
        ];

        Id fakeMasterId = Committee_Master__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
        String typeVal = getValidPicklistValue(Proposal_Committee__c.Type__c, 'DCM');

        List<ProposalCommitteeListController.MasterSelection> selections =
            new List<ProposalCommitteeListController.MasterSelection>();

        ProposalCommitteeListController.MasterSelection selReal =
            new ProposalCommitteeListController.MasterSelection();
        selReal.masterId = master2.Id;
        selReal.type = typeVal;
        selReal.committeeReviewer = false;
        selections.add(selReal);

        ProposalCommitteeListController.MasterSelection selFake =
            new ProposalCommitteeListController.MasterSelection();
        selFake.masterId = fakeMasterId;
        selFake.type = typeVal;
        selFake.committeeReviewer = false;
        selections.add(selFake);

        Test.startTest();
        ProposalCommitteeListController.addCommitteeMasters(prop.Id, JSON.serialize(selections));
        Test.stopTest();

        List<Proposal_Committee__c> pcs = [
            SELECT Id
            FROM Proposal_Committee__c
            WHERE Proposal__c = :prop.Id AND Committee_Member__r.Committee_Master__c = :master2.Id
        ];
        Assert.areEqual(1, pcs.size(), 'Expected real master to be added successfully while fake master was skipped');
    }
}