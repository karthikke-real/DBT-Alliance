@IsTest
private class checkEligibiltyControllerTest {

    private static List<String> getDistinctStageValues() {
        List<String> stages = new List<String>();
        Schema.DescribeFieldResult d = Proposal_Eligibility_Check_List__c.Stage__c.getDescribe();
        if (d.getType() == Schema.DisplayType.PICKLIST) {
            for (Schema.PicklistEntry pe : d.getPicklistValues()) {
                if (pe.isActive()) {
                    stages.add(pe.getValue());
                    if (stages.size() == 2) {
                        break;
                    }
                }
            }
        }
        if (stages.size() < 2) {
            stages = new List<String>{ 'Prelims', 'Full' };
        }
        return stages;
    }

    @TestSetup
    static void setupData() {
        List<String> stages = getDistinctStageValues();
        String primaryStage = stages[0];
        String secondaryStage = stages[1];

        Proposal__c prop = new Proposal__c(
            Application_Stages__c = primaryStage,
            Project_Title__c = 'Test Proposal for Eligibility'
        );
        insert prop;

        Proposal_Eligibility_Check_List__c pecl1 = new Proposal_Eligibility_Check_List__c(
            Proposal__c = prop.Id,
            Stage__c = primaryStage,
            Display_Question__c = 'Is the principal investigator eligible?',
            Answer__c = 'No'
        );
        Proposal_Eligibility_Check_List__c pecl2 = new Proposal_Eligibility_Check_List__c(
            Proposal__c = prop.Id,
            Stage__c = primaryStage,
            Display_Question__c = 'Is the host institution recognized?',
            Answer__c = null
        );
        Proposal_Eligibility_Check_List__c pecl3 = new Proposal_Eligibility_Check_List__c(
            Proposal__c = prop.Id,
            Stage__c = secondaryStage,
            Display_Question__c = 'Is the full detailed budget approved?',
            Answer__c = 'Yes'
        );
        insert new List<Proposal_Eligibility_Check_List__c>{ pecl1, pecl2, pecl3 };
    }

    @IsTest
    static void testGetEligibilityChecklist_Success() {
        Proposal__c prop = [
            SELECT Id, Application_Stages__c
            FROM Proposal__c
            WHERE Project_Title__c = 'Test Proposal for Eligibility'
            LIMIT 1
        ];

        Test.startTest();
        List<Proposal_Eligibility_Check_List__c> results =
            checkEligibiltyController.getEligibilityChecklist(prop.Id);
        Test.stopTest();

        Assert.isNotNull(results, 'Expected non-null list of checklist records');
        Assert.areEqual(2, results.size(), 'Expected only items matching the proposal stage');

        for (Proposal_Eligibility_Check_List__c item : results) {
            Assert.areEqual(prop.Application_Stages__c, item.Stage__c);
            Assert.isNotNull(item.Display_Question__c);
        }
    }

    @IsTest
    static void testGetEligibilityChecklist_NullProposalId() {
        Test.startTest();
        Boolean threwException = false;
        try {
            checkEligibiltyController.getEligibilityChecklist(null);
        } catch (AuraHandledException e) {
            threwException = true;
        }
        Test.stopTest();

        Assert.isTrue(threwException, 'Expected AuraHandledException when proposalId is null');
    }

    @IsTest
    static void testGetEligibilityChecklist_NotFoundProposalId() {
        Id fakeProposalId = Proposal__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';

        Test.startTest();
        Boolean threwException = false;
        try {
            checkEligibiltyController.getEligibilityChecklist(fakeProposalId);
        } catch (AuraHandledException e) {
            threwException = true;
        }
        Test.stopTest();

        Assert.isTrue(threwException, 'Expected AuraHandledException when proposal record is not found');
    }

    @IsTest
    static void testSaveEligibilityChecklist_Success() {
        Proposal__c prop = [
            SELECT Id, Application_Stages__c
            FROM Proposal__c
            WHERE Project_Title__c = 'Test Proposal for Eligibility'
            LIMIT 1
        ];

        List<Proposal_Eligibility_Check_List__c> items =
            checkEligibiltyController.getEligibilityChecklist(prop.Id);
        Assert.isFalse(items.isEmpty(), 'Expected items to exist before test');

        items[0].Answer__c = 'Yes';

        Test.startTest();
        checkEligibiltyController.saveEligibilityChecklist(items, prop.Id);
        Test.stopTest();

        Proposal_Eligibility_Check_List__c updatedItem = [
            SELECT Id, Answer__c
            FROM Proposal_Eligibility_Check_List__c
            WHERE Id = :items[0].Id
        ];
        Assert.areEqual('Yes', updatedItem.Answer__c, 'Expected updated answer to be saved');
    }

    @IsTest
    static void testSaveEligibilityChecklist_NullRecords() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Test Proposal for Eligibility'
            LIMIT 1
        ];

        Test.startTest();
        Boolean threwException = false;
        try {
            checkEligibiltyController.saveEligibilityChecklist(null, prop.Id);
        } catch (AuraHandledException e) {
            threwException = true;
        }
        Test.stopTest();

        Assert.isTrue(threwException, 'Expected AuraHandledException when records list is null');
    }

    @IsTest
    static void testSaveEligibilityChecklist_EmptyRecords() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Test Proposal for Eligibility'
            LIMIT 1
        ];

        Test.startTest();
        Boolean threwException = false;
        try {
            checkEligibiltyController.saveEligibilityChecklist(
                new List<Proposal_Eligibility_Check_List__c>(),
                prop.Id
            );
        } catch (AuraHandledException e) {
            threwException = true;
        }
        Test.stopTest();

        Assert.isTrue(threwException, 'Expected AuraHandledException when records list is empty');
    }

    @IsTest
    static void testSaveEligibilityChecklist_DmlException() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Test Proposal for Eligibility'
            LIMIT 1
        ];

        Id fakeId = Proposal_Eligibility_Check_List__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
        Proposal_Eligibility_Check_List__c invalidRecord = new Proposal_Eligibility_Check_List__c(
            Id = fakeId,
            Answer__c = 'Yes'
        );

        Test.startTest();
        Boolean threwException = false;
        try {
            checkEligibiltyController.saveEligibilityChecklist(
                new List<Proposal_Eligibility_Check_List__c>{ invalidRecord },
                prop.Id
            );
        } catch (AuraHandledException e) {
            threwException = true;
        }
        Test.stopTest();

        Assert.isTrue(threwException, 'Expected AuraHandledException when DML update fails');
    }
}