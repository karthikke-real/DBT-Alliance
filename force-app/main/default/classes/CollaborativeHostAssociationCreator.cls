// Collaborative Grants (MCG / CCG / CDG): when a Team Lead PI's Applicant_Proposal_Association__c is
// created, also create that PI's Applicant_Host_Association__c (host = the PI contact's institution),
// so the Host institution is available on the proposal from the start.
// Is_the_Host_Instituition_not_for_profit__c is NOT taken from the Account: it is the Answer__c of the
// PI's Eligibility_Response__c for the question "Is the Host Institution not-for-profit?". Those
// responses are inserted right after the association, so the value is filled in by
// CollabHostNotForProfitJob once the creating transaction has committed (blank when unanswered).
// Called from ApplicantProposalAssociationTrigger (after insert).
public without sharing class CollaborativeHostAssociationCreator {
    private static final String TEAM_LEAD_PI = 'Team Lead PI';

    public static void createForTeamLeadPI(List<Applicant_Proposal_Association__c> newRows) {
        Set<Id> candidateIds = new Set<Id>();
        for (Applicant_Proposal_Association__c row : newRows) {
            if (row.PI_Role__c == TEAM_LEAD_PI && row.Proposal__c != null && row.Contact__c != null) {
                candidateIds.add(row.Id);
            }
        }
        if (candidateIds.isEmpty()) {
            return;
        }

        List<Applicant_Proposal_Association__c> leads = [
            SELECT Id, Proposal__c, Contact__c, Contact__r.AccountId
            FROM Applicant_Proposal_Association__c
            WHERE Id IN :candidateIds
            AND Proposal__r.RecordType.DeveloperName IN :CollaborativeSponsorRules.SCHEMES
        ];
        if (leads.isEmpty()) {
            return;
        }

        // Skip anything the portal (or an earlier run) already created for the same proposal / applicant / host.
        Set<Id> proposalIds = new Set<Id>();
        for (Applicant_Proposal_Association__c lead : leads) {
            proposalIds.add(lead.Proposal__c);
        }
        Set<String> existing = new Set<String>();
        for (Applicant_Host_Association__c aha : [
            SELECT Proposal__c, Applicant__c, Host__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c IN :proposalIds
        ]) {
            existing.add(key(aha.Proposal__c, aha.Applicant__c, aha.Host__c));
        }

        List<Applicant_Host_Association__c> toInsert = new List<Applicant_Host_Association__c>();
        List<Id> sourceApaIds = new List<Id>(); // same order as toInsert
        for (Applicant_Proposal_Association__c lead : leads) {
            Id hostId = lead.Contact__r.AccountId;
            if (!existing.add(key(lead.Proposal__c, lead.Contact__c, hostId))) {
                continue;
            }
            Applicant_Host_Association__c aha = new Applicant_Host_Association__c();
            aha.Proposal__c = lead.Proposal__c;
            aha.Applicant__c = lead.Contact__c;
            aha.Host__c = hostId;
            toInsert.add(aha);
            sourceApaIds.add(lead.Id);
        }
        if (toInsert.isEmpty()) {
            return;
        }
        insert toInsert;

        // The Eligibility Responses are saved after the association - fill the not-for-profit value in once
        // this transaction has committed.
        Map<Id, Id> hostAssociationByApa = new Map<Id, Id>();
        for (Integer i = 0; i < toInsert.size(); i++) {
            hostAssociationByApa.put(sourceApaIds[i], toInsert[i].Id);
        }
        if (!System.isFuture() && !System.isBatch()) {
            System.enqueueJob(new CollabHostNotForProfitJob(hostAssociationByApa));
        }
    }

    private static String key(Id proposalId, Id applicantId, Id hostId) {
        return proposalId + '|' + applicantId + '|' + hostId;
    }
}