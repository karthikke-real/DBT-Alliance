@isTest
private class InterviewCommitteeListControllerTest {

    private static String firstActive(Schema.SObjectField field, String fallback) {
        Schema.DescribeFieldResult d = field.getDescribe();
        if (d.getType() == Schema.DisplayType.PICKLIST) {
            for (Schema.PicklistEntry pe : d.getPicklistValues()) {
                if (pe.isActive()) {
                    return pe.getValue();
                }
            }
            return null;
        }
        return fallback;
    }

    @TestSetup
    static void setupData() {
        Scheme__c scheme = new Scheme__c();
        insert scheme;
        Scheme_Items__c schemeItem = new Scheme_Items__c(Scheme__c = scheme.Id);
        insert schemeItem;
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(Scheme_Items__c = schemeItem.Id, Is_Active__c = true);
        insert yearlyScheme;

        Committee_Master__c master = new Committee_Master__c(
            Title__c = firstActive(Committee_Master__c.Title__c, null),
            First_Name__c = 'Amit',
            Last_Name__c = 'Sharma',
            Email__c = 'amit.sharma@test.com',
            Organisation_Name__c = 'IIT Delhi'
        );
        insert master;

        String typeVal = firstActive(Committee_Member__c.Type__c, 'DCM');
        Committee_Member__c member = new Committee_Member__c(
            Committee_Master__c = master.Id,
            Yearly_Schemes__c = yearlyScheme.Id,
            Type__c = typeVal
        );
        insert member;

        Proposal__c prop = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Interview DCM Proposal',
            Proposal_Status__c = 'Draft',
            Application_Stages__c = 'Prelims'
        );
        insert prop;

        insert new Proposal_Committee__c(
            Proposal__c = prop.Id,
            Committee_Member__c = member.Id,
            Status__c = 'Assigned',
            Type__c = typeVal,
            Application_Stages__c = 'Prelims',
            Reviewer_Response__c = 'Accepted',
            Conflict_Status__c = 'No Conflict',
            I_DCM__c = false
        );
    }

    @isTest
    static void testGetRecordsHandlesNullId() {
        Test.startTest();
        List<InterviewCommitteeListController.CommitteeRowWrapper> rows =
            InterviewCommitteeListController.getCommitteeRecords(null);
        Test.stopTest();
        System.assertEquals(0, rows.size());
    }

    @isTest
    static void testGetRecordsReturnsRows() {
        Proposal__c prop = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Interview DCM Proposal' LIMIT 1];
        Test.startTest();
        List<InterviewCommitteeListController.CommitteeRowWrapper> rows =
            InterviewCommitteeListController.getCommitteeRecords(prop.Id);
        Test.stopTest();
        System.assertEquals(1, rows.size());
        System.assertEquals('Assigned', rows[0].status);
        System.assertEquals('Accepted', rows[0].reviewerResponse);
        System.assertEquals('No Conflict', rows[0].conflictStatus);
        System.assertEquals(false, rows[0].iDcm);
    }

    @isTest
    static void testUpdateDcmRowsSetsAndClearsFlag() {
        Proposal_Committee__c pc = [SELECT Id FROM Proposal_Committee__c LIMIT 1];

        Test.startTest();
        InterviewCommitteeListController.updateDcmRows(
            JSON.serialize(new List<Map<String, Object>>{ new Map<String, Object>{ 'id' => pc.Id, 'iDcm' => true } })
        );
        System.assertEquals(true, [SELECT I_DCM__c FROM Proposal_Committee__c WHERE Id = :pc.Id].I_DCM__c);

        InterviewCommitteeListController.updateDcmRows(
            JSON.serialize(new List<Map<String, Object>>{ new Map<String, Object>{ 'id' => pc.Id, 'iDcm' => false } })
        );
        Test.stopTest();
        System.assertEquals(false, [SELECT I_DCM__c FROM Proposal_Committee__c WHERE Id = :pc.Id].I_DCM__c);
    }

    @isTest
    static void testUpdateDcmRowsRejectsEmpty() {
        Boolean thrown = false;
        try {
            InterviewCommitteeListController.updateDcmRows('[]');
        } catch (AuraHandledException e) {
            thrown = true;
        }
        System.assert(thrown, 'Expected an exception for empty updates');
    }

    @isTest
    static void testUpdateDcmRowsRejectsBadJson() {
        Boolean thrown = false;
        try {
            InterviewCommitteeListController.updateDcmRows('not json');
        } catch (AuraHandledException e) {
            thrown = true;
        }
        System.assert(thrown, 'Expected an exception for invalid JSON');
    }

    @isTest
    static void testUpdateDcmRowsWrapsDmlError() {
        Boolean thrown = false;
        try {
            // An Id of the wrong type makes the update fail at DML time.
            Proposal__c prop = [SELECT Id FROM Proposal__c LIMIT 1];
            InterviewCommitteeListController.updateDcmRows(
                JSON.serialize(new List<Map<String, Object>>{ new Map<String, Object>{ 'id' => prop.Id, 'iDcm' => true } })
            );
        } catch (Exception e) {
            thrown = true;
        }
        System.assert(thrown, 'Expected an exception when the update fails');
    }
}