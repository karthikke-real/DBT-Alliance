// Draft: create/confirm the fields in SETUP.md before compiling.
// This is an internal trigger service, not an authenticated portal endpoint.
public with sharing class MCGTeamPIInvitationHandler {
    public static final String MCG_RECORD_TYPE = 'Multi_institutional_Collaborative_Grants_MCG';

    public static final Set<String> SUPPORTED_RECORD_TYPES = new Set<String>{MCG_RECORD_TYPE, 'Catalytic_Collaborative_Grants_CCG', 'Career_Development_Grants_CDG'};

    @TestVisible
    private static Boolean shouldQueue(
        Applicant_Proposal_Association__c current,
        Applicant_Proposal_Association__c previous
    ) {
        if (!CollaborativeRoles.isMember(current.PI_Role__c) || current.Type__c == 'Nominee' ||
            current.Contact__c == null || current.Proposal__c == null ||
            current.Notify_through_Email__c != true) return false;
        if (previous == null) return true;
        Decimal nextCount = current.Re_Notify_Count__c == null ? 0 : current.Re_Notify_Count__c;
        Decimal oldCount = previous.Re_Notify_Count__c == null ? 0 : previous.Re_Notify_Count__c;
        return previous.Notify_through_Email__c != true || nextCount > oldCount;
    }

    public static void sendTeamPIInvitationEmails(
        List<Applicant_Proposal_Association__c> records,
        Map<Id, Applicant_Proposal_Association__c> oldMap
    ) {
        Set<Id> candidates = new Set<Id>();
        for (Applicant_Proposal_Association__c record : records) {
            if (shouldQueue(record, oldMap == null ? null : oldMap.get(record.Id))) {
                candidates.add(record.Id);
            }
        }
        if (candidates.isEmpty()) return;

        Map<Id, Decimal> requests = new Map<Id, Decimal>();
        for (Applicant_Proposal_Association__c record : [
            SELECT Id, Re_Notify_Count__c FROM Applicant_Proposal_Association__c
            WHERE Id IN :candidates AND Proposal__r.RecordType.DeveloperName IN :SUPPORTED_RECORD_TYPES
        ]) {
            requests.put(record.Id, record.Re_Notify_Count__c == null ? 0 : record.Re_Notify_Count__c);
        }
        if (!requests.isEmpty()) System.enqueueJob(new MCGTeamPIInvitationJob(requests));
    }
}