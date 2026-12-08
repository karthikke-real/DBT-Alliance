public with sharing class MCGAlternateNotificationHandler {
    @TestVisible private static Boolean shouldQueue(Additional_Partcipant__c row, Additional_Partcipant__c previous) {
        if (row.Roles__c != 'Alternate PI' || row.Proposal__c == null || row.Contact__c == null || row.Applicant_Proposal_Association__c == null || row.Notify_through_Email__c != true) return false;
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
        Boolean configured = Database.countQuery('SELECT count() FROM EmailTemplate WHERE DeveloperName = \'MCG_Team_PI_Alternate_Notification\' AND IsActive = true') == 1;
        Map<Id, Decimal> requests = new Map<Id, Decimal>();
        Set<Id> contactIds = new Set<Id>(); Set<Id> piIds = new Set<Id>();
        for (Additional_Partcipant__c row : candidates) {contactIds.add(row.Contact__c); piIds.add(row.Applicant_Proposal_Association__c);}
        Map<Id, Contact> contacts = new Map<Id, Contact>([SELECT Id, Email, AccountId FROM Contact WHERE Id IN :contactIds]);
        Map<Id, Applicant_Proposal_Association__c> pis = new Map<Id, Applicant_Proposal_Association__c>([SELECT Id, Proposal__c, PI_Role__c, Contact__c, Contact__r.AccountId FROM Applicant_Proposal_Association__c WHERE Id IN :piIds]);
        for (Additional_Partcipant__c row : candidates) {
            if (!mcg.contains(row.Proposal__c)) continue;
            if (!configured) { row.addError('Configure the active MCG Team PI Alternate notification template before notifying.'); continue; }
            Contact alternate = contacts.get(row.Contact__c); Applicant_Proposal_Association__c pi = pis.get(row.Applicant_Proposal_Association__c);
            if (pi == null || pi.Proposal__c != row.Proposal__c || (pi.PI_Role__c != 'Team Lead PI' && pi.PI_Role__c != 'Team PI') || alternate == null || pi.Contact__c == alternate.Id || pi.Contact__r == null || pi.Contact__r.AccountId == null || pi.Contact__r.AccountId != alternate.AccountId) {row.addError('Select an Alternate from the current PI institution and save its assignment before notifying.'); continue;}
            if (String.isBlank(alternate.Email) || alternate.Email != row.Email__c) { row.addError('The Team PI Alternate needs an email address.'); continue; }
            requests.put(row.Id, row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c);
        }
        if (!requests.isEmpty()) System.enqueueJob(new MCGAlternateNotificationJob(requests));
    }
}