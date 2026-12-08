public with sharing class ServiceRequestStatusDateHandler {

    // Works for Project_Milestone__c and WOHI_Collaborator_Visit__c, which both carry Service_Request_Status__c and
    // Service_Request_Status_Updated_Date__c. Whenever the status is set or changed (portal API, approval screen or
    // manual edit), the date is set to the day it happened.
    public static void stamp(List<SObject> records, Map<Id, SObject> oldMap) {
        for (SObject rec : records) {
            if (rec.get('Service_Request_Status__c') == null) {
                continue;
            }
            SObject old = oldMap == null ? null : oldMap.get(rec.Id);
            if (old == null || old.get('Service_Request_Status__c') != rec.get('Service_Request_Status__c')) {
                rec.put('Service_Request_Status_Updated_Date__c', Date.today());
            }
        }
    }
}