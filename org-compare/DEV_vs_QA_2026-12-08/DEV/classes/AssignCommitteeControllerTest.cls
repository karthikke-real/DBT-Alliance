@IsTest
private class AssignCommitteeControllerTest {

    private static Yearly_Schemes__c createScheme() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        return scheme;
    }

    private static Committee_Master__c createMaster(String firstName, String lastName, Boolean active) {
        Committee_Master__c master = new Committee_Master__c(
            First_Name__c = firstName,
            Last_Name__c = lastName,
            Email__c = 'committee@example.invalid',
            Active__c = active
        );
        insert master;
        return master;
    }

    private static String getTypeValue() {
        List<AssignCommitteeController.PicklistOption> options =
            AssignCommitteeController.getTypePicklistValues();
        System.assert(!options.isEmpty(), 'Committee member Type picklist must have an active value.');
        return options[0].value;
    }

    @IsTest
    static void getCommitteeMasters_returnsActiveAndExistingFlags() {
        Yearly_Schemes__c scheme = createScheme();
        Committee_Master__c available = createMaster('Asha', 'Rao', true);
        Committee_Master__c existing = createMaster('Bala', 'Sen', true);
        createMaster('Inactive', 'Member', false);

        String typeValue = getTypeValue();
        insert new Committee_Member__c(
            Committee_Master__c = existing.Id,
            Yearly_Schemes__c = scheme.Id,
            Type__c = typeValue,
            Is_Committee_Review__c = true
        );

        Test.startTest();
        List<AssignCommitteeController.CommitteeMasterRow> rows =
            AssignCommitteeController.getCommitteeMasters(scheme.Id);
        Test.stopTest();

        Map<Id, AssignCommitteeController.CommitteeMasterRow> byMaster =
            new Map<Id, AssignCommitteeController.CommitteeMasterRow>();
        for (AssignCommitteeController.CommitteeMasterRow row : rows) {
            byMaster.put(row.masterId, row);
        }
        System.assertEquals(2, rows.size(), 'Inactive committee masters should be excluded.');
        System.assertEquals('Asha Rao', byMaster.get(available.Id).fullName);
        System.assertEquals(false, byMaster.get(available.Id).alreadyAdded);
        System.assertEquals(false, byMaster.get(available.Id).selected);
        System.assertEquals('', byMaster.get(available.Id).typePicklist);
        System.assertEquals(true, byMaster.get(existing.Id).alreadyAdded);
        System.assertEquals(typeValue, byMaster.get(existing.Id).typePicklist);
        System.assertEquals(true, byMaster.get(existing.Id).isCommitteeReview);
        System.assertNotEquals('', byMaster.get(existing.Id).addedMessage);
    }

    @IsTest
    static void getCommitteeMasters_handlesNullNamePartsAndEmptyScheme() {
        Committee_Master__c lastNameOnly = createMaster(null, 'SingleName', true);

        List<AssignCommitteeController.CommitteeMasterRow> rows =
            AssignCommitteeController.getCommitteeMasters(null);

        Boolean found = false;
        for (AssignCommitteeController.CommitteeMasterRow row : rows) {
            if (row.masterId == lastNameOnly.Id) {
                found = true;
                System.assertEquals('SingleName', row.fullName);
                System.assertEquals(false, row.alreadyAdded);
            }
        }
        System.assert(found, 'Active master should be returned when no scheme Id is supplied.');
    }

    @IsTest
    static void getTypePicklistValues_returnsActiveOptions() {
        List<AssignCommitteeController.PicklistOption> options =
            AssignCommitteeController.getTypePicklistValues();

        System.assert(!options.isEmpty());
        System.assertNotEquals(null, options[0].label);
        System.assertNotEquals(null, options[0].value);
    }

    @IsTest
    static void cloneSelectedMasters_clonesSelectedRecords() {
        Yearly_Schemes__c scheme = createScheme();
        Committee_Master__c master = createMaster('Mira', 'Das', true);
        Committee_Master__c deletedMaster = createMaster('Deleted', 'Master', true);
        Id deletedMasterId = deletedMaster.Id;
        delete deletedMaster;

        AssignCommitteeController.CommitteeMasterRow selected =
            new AssignCommitteeController.CommitteeMasterRow();
        selected.masterId = master.Id;
        selected.typePicklist = getTypeValue();
        selected.isCommitteeReview = true;

        AssignCommitteeController.CommitteeMasterRow missing =
            new AssignCommitteeController.CommitteeMasterRow();
        missing.masterId = deletedMasterId;
        missing.typePicklist = selected.typePicklist;

        Test.startTest();
        Integer insertedCount = AssignCommitteeController.cloneSelectedMasters(
            scheme.Id,
            new List<AssignCommitteeController.CommitteeMasterRow>{ selected, missing }
        );
        Test.stopTest();

        Committee_Member__c insertedMember = [
            SELECT Committee_Master__c, Yearly_Schemes__c, Committee_Master__r.First_Name__c,
                   Committee_Master__r.Last_Name__c, Type__c, Is_Committee_Review__c
            FROM Committee_Member__c
            WHERE Committee_Master__c = :master.Id AND Yearly_Schemes__c = :scheme.Id
            LIMIT 1
        ];
        System.assertEquals(1, insertedCount);
        System.assertEquals(master.Id, insertedMember.Committee_Master__c);
        System.assertEquals('Mira', insertedMember.Committee_Master__r.First_Name__c);
        System.assertEquals('Das', insertedMember.Committee_Master__r.Last_Name__c);
        System.assertEquals(selected.typePicklist, insertedMember.Type__c);
        System.assertEquals(true, insertedMember.Is_Committee_Review__c);
    }

    @IsTest
    static void cloneSelectedMasters_rejectsInvalidSelections() {
        Yearly_Schemes__c scheme = createScheme();
        Integer exceptions = 0;

        try {
            AssignCommitteeController.cloneSelectedMasters(scheme.Id, null);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            AssignCommitteeController.cloneSelectedMasters(
                scheme.Id,
                new List<AssignCommitteeController.CommitteeMasterRow>()
            );
        } catch (AuraHandledException ex) {
            exceptions++;
        }

        AssignCommitteeController.CommitteeMasterRow missingId =
            new AssignCommitteeController.CommitteeMasterRow();
        try {
            AssignCommitteeController.cloneSelectedMasters(
                scheme.Id,
                new List<AssignCommitteeController.CommitteeMasterRow>{ missingId }
            );
        } catch (AuraHandledException ex) {
            exceptions++;
        }

        Committee_Master__c deletedMaster = createMaster('Gone', 'Master', true);
        Id deletedMasterId = deletedMaster.Id;
        delete deletedMaster;
        AssignCommitteeController.CommitteeMasterRow notFound =
            new AssignCommitteeController.CommitteeMasterRow();
        notFound.masterId = deletedMasterId;
        try {
            AssignCommitteeController.cloneSelectedMasters(
                scheme.Id,
                new List<AssignCommitteeController.CommitteeMasterRow>{ notFound }
            );
        } catch (AuraHandledException ex) {
            exceptions++;
        }

        System.assertEquals(4, exceptions);
    }

    @IsTest
    static void cloneSelectedMasters_wrapsInsertErrors() {
        Yearly_Schemes__c scheme = createScheme();
        Committee_Master__c master = createMaster('Invalid', 'Type', true);
        AssignCommitteeController.CommitteeMasterRow selected =
            new AssignCommitteeController.CommitteeMasterRow();
        selected.masterId = master.Id;
        selected.typePicklist = 'Not a valid type';

        Boolean wrapped = false;
        try {
            AssignCommitteeController.cloneSelectedMasters(
                scheme.Id,
                new List<AssignCommitteeController.CommitteeMasterRow>{ selected }
            );
        } catch (AuraHandledException ex) {
            wrapped = true;
        }
        System.assertEquals(true, wrapped);
        System.assertEquals(
            0,
            [SELECT COUNT() FROM Committee_Member__c WHERE Committee_Master__c = :master.Id]
        );
    }
}