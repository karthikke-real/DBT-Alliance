@isTest
private class ServiceRequestStatusDateHandlerTest {

    @isTest
    static void milestoneStatusChangeStampsDate() {
        Project_Milestone__c m = new Project_Milestone__c(Start_Date__c = Date.newInstance(2026, 10, 1));
        insert m;
        System.assertEquals(null, [SELECT Service_Request_Status_Updated_Date__c FROM Project_Milestone__c WHERE Id = :m.Id].Service_Request_Status_Updated_Date__c);
        m.Service_Request_Status__c = 'Under Approval';
        update m;
        System.assertEquals(Date.today(), [SELECT Service_Request_Status_Updated_Date__c FROM Project_Milestone__c WHERE Id = :m.Id].Service_Request_Status_Updated_Date__c);
    }

    @isTest
    static void milestoneStatusSetOnInsertStampsDate() {
        Project_Milestone__c m = new Project_Milestone__c(Service_Request_Status__c = 'Under Approval');
        insert m;
        System.assertEquals(Date.today(), [SELECT Service_Request_Status_Updated_Date__c FROM Project_Milestone__c WHERE Id = :m.Id].Service_Request_Status_Updated_Date__c);
    }

    @isTest
    static void milestoneOtherEditsKeepTheDate() {
        Project_Milestone__c m = new Project_Milestone__c(Service_Request_Status__c = 'Under Approval');
        insert m;
        m.Service_Request_Status_Updated_Date__c = Date.newInstance(2026, 1, 1);
        update m;
        m.Milestone__c = 'Renamed';
        update m;
        System.assertEquals(Date.newInstance(2026, 1, 1), [SELECT Service_Request_Status_Updated_Date__c FROM Project_Milestone__c WHERE Id = :m.Id].Service_Request_Status_Updated_Date__c);
    }

    @isTest
    static void visitStatusChangeStampsDate() {
        WOHI_Collaborator_Visit__c v = new WOHI_Collaborator_Visit__c(Start_Date__c = Date.newInstance(2026, 10, 1));
        insert v;
        v.Service_Request_Status__c = 'Under Approval';
        update v;
        System.assertEquals(Date.today(), [SELECT Service_Request_Status_Updated_Date__c FROM WOHI_Collaborator_Visit__c WHERE Id = :v.Id].Service_Request_Status_Updated_Date__c);
    }
}