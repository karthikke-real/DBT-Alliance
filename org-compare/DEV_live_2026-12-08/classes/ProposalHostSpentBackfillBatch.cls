/**
 * One-off: fills Proposal__c.Overall_Spent_*_Host__c for proposals that already have expenses.
 * Run once after deploying:  Database.executeBatch(new ProposalHostSpentBackfillBatch(), 50);
 * Proposals whose totals are all zero are left untouched, so no Proposal trigger runs for them.
 */
public without sharing class ProposalHostSpentBackfillBatch implements Database.Batchable<SObject> {

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator(
            'SELECT Id FROM Proposal__c WHERE Id IN (SELECT Proposal__c FROM Yearly_Installments__c)'
        );
    }

    public void execute(Database.BatchableContext bc, List<Proposal__c> scope) {
        ProposalHostSpentRollup.recalculate(new Map<Id, Proposal__c>(scope).keySet());
    }

    public void finish(Database.BatchableContext bc) {
    }
}