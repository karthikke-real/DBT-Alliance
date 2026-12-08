public with sharing class MCGCoordinatorNotificationHandler {
    @TestVisible private static Boolean shouldQueue(Additional_Partcipant__c row, Additional_Partcipant__c previous) {
        if (row.Roles__c != 'Programme Coordinator' || row.Proposal__c == null || row.Notify_through_Email__c != true) return false;
        if (previous == null || previous.Notify_through_Email__c != true) return true;
        Decimal nextCount = row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c;
        Decimal oldCount = previous.Re_Notify_Count__c == null ? 0 : previous.Re_Notify_Count__c;
        return nextCount > oldCount;
    }

    public static void sendNotifications(List<Additional_Partcipant__c> rows, Map<Id, Additional_Partcipant__c> oldMap) {
        List<Additional_Partcipant__c> candidates = new List<Additional_Partcipant__c>();
        Set<Id> proposalIds = new Set<Id>();
        for (Additional_Partcipant__c row : rows) {
            if (shouldQueue(row, oldMap == null ? null : oldMap.get(row.Id))) {
                candidates.add(row); proposalIds.add(row.Proposal__c);
            }
        }
        if (candidates.isEmpty()) return;
        Id mcgType = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        Set<Id> mcg = new Map<Id, Proposal__c>([SELECT Id FROM Proposal__c WHERE Id IN :proposalIds AND RecordTypeId = :mcgType]).keySet();
        Boolean configured = Database.countQuery('SELECT count() FROM EmailTemplate WHERE DeveloperName = \'MCG_Programme_Coordinator_Notification\' AND IsActive = true') == 1;
        Map<Id, Decimal> requests = new Map<Id, Decimal>();
        for (Additional_Partcipant__c row : candidates) {
            if (!mcg.contains(row.Proposal__c)) continue;
            if (!configured) { row.addError('Configure the active MCG Programme Coordinator notification template before notifying.'); continue; }
            if (String.isBlank(row.Email__c)) { row.addError('The Programme Coordinator needs an email address.'); continue; }
            requests.put(row.Id, row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c);
        }
        if (!requests.isEmpty()) System.enqueueJob(new MCGCoordinatorNotificationJob(requests));
    }
}