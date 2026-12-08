/**
 * Keeps Proposal__c.Proposal_Status__c frozen while any of the Proposal's
 * Applicant_Host_Association__c children points to a Host (Account) whose
 * Organization_Status__c is not 'Listed'.
 *
 * Called last in ProposalTrigger (before update) so it also overrides values set by earlier
 * handlers / flows in the same transaction. The save is rejected with an error on
 * Proposal_Status__c.
 */
public without sharing class ProposalHostStatusGuard {
    private static final String LISTED = 'Listed';
    @TestVisible
    private static final String ERROR_MESSAGE = 'The Host associated to this Proposal is not Listed. Proposal Status cannot be changed.';

    public static void revertStatusIfHostNotListed(List<Proposal__c> newList, Map<Id, Proposal__c> oldMap) {
        if (oldMap == null) {
            return;
        }

        Map<Id, Proposal__c> changed = new Map<Id, Proposal__c>();
        for (Proposal__c p : newList) {
            Proposal__c old = oldMap.get(p.Id);
            if (old != null && p.Proposal_Status__c != old.Proposal_Status__c) {
                changed.put(p.Id, p);
            }
        }
        if (changed.isEmpty()) {
            return;
        }

        Set<Id> blockedProposalIds = new Set<Id>();
        for (Applicant_Host_Association__c aha : [
            SELECT Proposal__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c IN :changed.keySet()
              AND Host__c != NULL
              AND Host__r.Organization_Status__c != :LISTED
        ]) {
            blockedProposalIds.add(aha.Proposal__c);
        }

        for (Id proposalId : blockedProposalIds) {
            changed.get(proposalId).Proposal_Status__c.addError(ERROR_MESSAGE);
        }
    }
}