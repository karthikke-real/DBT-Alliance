public with sharing class MCGCollaboratorNotificationHandler {
    // Preserve generic handling for ECF and all other roles.
    public static List<Additional_Partcipant__c> excludingManagedCollaborators(List<Additional_Partcipant__c> rows) {
        Set<Id> proposalIds = new Set<Id>();
        for (Additional_Partcipant__c row : rows) {
            if (row.Roles__c == 'Collaborator' && row.Proposal__c != null) proposalIds.add(row.Proposal__c);
        }
        if (proposalIds.isEmpty()) return rows;
        Set<String> supportedTypes = CollaborativeCollaborationRules.SCHEMES;
        Set<Id> mcg = new Map<Id, Proposal__c>([SELECT Id FROM Proposal__c WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :supportedTypes]).keySet();
        List<Additional_Partcipant__c> result = new List<Additional_Partcipant__c>();
        for (Additional_Partcipant__c row : rows) {
            if (row.Roles__c != 'Collaborator' || !mcg.contains(row.Proposal__c)) result.add(row);
        }
        return result;
    }
    @TestVisible private static Boolean shouldQueue(Additional_Partcipant__c row, Additional_Partcipant__c previous) {
        if (row.Roles__c != 'Collaborator' || row.Proposal__c == null || row.Notify_through_Email__c != true) return false;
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
        Set<String> supportedTypes = CollaborativeCollaborationRules.SCHEMES;
        Set<Id> mcg = new Map<Id, Proposal__c>([SELECT Id FROM Proposal__c WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :supportedTypes]).keySet();
        List<SObject> templates=Database.query('SELECT HtmlValue,Body FROM EmailTemplate WHERE DeveloperName = \'MCG_Collaborator_Notification\' AND IsActive = true');
        Boolean configured=templates.size()==1 && String.valueOf(templates[0].get('HtmlValue')).contains('{{InvitationLink_HTML}}');
        Map<Id, Decimal> requests = new Map<Id, Decimal>();
        for (Additional_Partcipant__c row : candidates) {
            if (!mcg.contains(row.Proposal__c)) continue;
            if (!configured) { row.addError('Configure the active Collaborator HTML template with {{InvitationLink_HTML}} before inviting.'); continue; }
            if (String.isBlank(row.Email__c)) { row.addError('The Collaborator needs an email address.'); continue; }
            requests.put(row.Id, row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c);
        }
        if (!requests.isEmpty()) System.enqueueJob(new MCGCollaboratorNotificationJob(requests));
    }
}