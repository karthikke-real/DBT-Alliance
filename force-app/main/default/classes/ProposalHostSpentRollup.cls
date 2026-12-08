/**
 * Roll-up summary behaviour for the Proposal__c.Overall_Spent_*_Host__c Currency fields.
 *
 * These mirror a Roll-Up Summary (SUM Yearly Installment) of Yearly_Installments__c.Spent_*_Host__c, which itself
 * sums Quarter__c.Spent_*_Host__c, which sums Expense__c.Amount_INR__c. Proposal__c has no room for more real
 * roll-ups, so the totals are kept up to date here instead.
 *
 * Why it recalculates from Expense__c and not from the Yearly Installment fields: a roll-up summary changing on a
 * parent record does not fire that parent's triggers, and inside an Expense trigger the parent roll-ups still hold their
 * old values. Summing the expenses along the same chain
 *     Expense__c -> Quarter__c.Yearly_Installment__c -> Yearly_Installments__c.Proposal__c
 * with the same filters as the Quarter roll-ups gives the identical number.
 *
 * Each field: Budget_Head__c = <head>, plus Type__c = 'Host' where hostOnly is true. Flexible Funding, Miscellaneous and
 * Staff have no Type filter on their Quarter__c roll-ups today, so they stay hostOnly = false to match them exactly.
 * Set hostOnly to true for those three (and add the Type filter to the Quarter roll-ups) to count Host expenses only.
 *
 * Runs without sharing so the totals are right whoever saves the expense. A Proposal is updated only when one of the
 * totals really changes, because ProposalTrigger runs on every Proposal update.
 */
public without sharing class ProposalHostSpentRollup {

    private class Cfg {
        String proposalField;
        String budgetHead;
        Boolean hostOnly;
        Cfg(String proposalField, String budgetHead, Boolean hostOnly) {
            this.proposalField = proposalField;
            this.budgetHead = budgetHead;
            this.hostOnly = hostOnly;
        }
    }

    private static final List<Cfg> CONFIG = new List<Cfg>{
        new Cfg('Overall_Spent_Access_Charges_Host__c', 'Access Charges', true),
        new Cfg('Overall_Spent_Animal_Assoc_Cost_Host__c', 'Animal - Associated Cost', true),
        new Cfg('Overall_Spent_Animal_Exp_Cost_Host__c', 'Animal - Experimental Procedure Cost', true),
        new Cfg('Overall_Spent_Animal_Maint_Cost_Host__c', 'Animal - Maintenance Cost', true),
        new Cfg('Overall_Spent_Animal_Purchase_Cost_Host__c', 'Animal - Purchase Cost', true),
        new Cfg('Overall_Spent_Equipment_Host__c', 'Equipment', true),
        new Cfg('Overall_Spent_Flexible_Funding_Host__c', 'Flexible Funding', false),
        new Cfg('Overall_Spent_Host_Inst_Salary_Host__c', 'Host Institution Salary', true),
        new Cfg('Overall_Spent_IA_Salary_Host__c', 'IA Salary', true),
        new Cfg('Overall_Spent_Materials_Consumables_Host__c', 'Materials and Consumables', true),
        new Cfg('Overall_Spent_Miscellaneous_Host__c', 'Miscellaneous', false),
        new Cfg('Overall_Spent_Staff_Host__c', 'Staff', false),
        new Cfg('Overall_Spent_Training_Host__c', 'Training', true),
        new Cfg('Overall_Spent_Travel_to_Meeting_Host__c', 'Travel to Meeting', true),
        new Cfg('Overall_Spent_WOHI_Allowance_Host__c', 'WOHI Allowance', true),
        new Cfg('Overall_Spent_WOHI_Period_Salary_Host__c', 'WOHI Period Salary', true)
    };

    // Expense__c after insert / update / delete / undelete.
    public static void onExpensesChange(List<Expense__c> records, Map<Id, Expense__c> oldMap) {
        Set<Id> quarterIds = new Set<Id>();
        for (Expense__c exp : records) {
            Expense__c oldExp = oldMap == null ? null : oldMap.get(exp.Id);
            if (oldExp != null
                && oldExp.Quarter__c == exp.Quarter__c
                && oldExp.Budget_Head__c == exp.Budget_Head__c
                && oldExp.Type__c == exp.Type__c
                && oldExp.Amount_INR__c == exp.Amount_INR__c) {
                continue;
            }
            if (exp.Quarter__c != null) {
                quarterIds.add(exp.Quarter__c);
            }
            if (oldExp != null && oldExp.Quarter__c != null) {
                quarterIds.add(oldExp.Quarter__c);
            }
        }
        if (quarterIds.isEmpty()) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Quarter__c q : [
            SELECT Yearly_Installment__r.Proposal__c FROM Quarter__c WHERE Id IN :quarterIds
        ]) {
            if (q.Yearly_Installment__r != null && q.Yearly_Installment__r.Proposal__c != null) {
                proposalIds.add(q.Yearly_Installment__r.Proposal__c);
            }
        }
        recalculate(proposalIds);
    }

    // Yearly_Installments__c after update: moving a year to another Proposal moves its expenses with it.
    public static void onYearlyInstallmentsChange(List<Yearly_Installments__c> records, Map<Id, Yearly_Installments__c> oldMap) {
        Set<Id> proposalIds = new Set<Id>();
        for (Yearly_Installments__c yi : records) {
            Yearly_Installments__c oldYi = oldMap == null ? null : oldMap.get(yi.Id);
            if (oldYi == null || oldYi.Proposal__c == yi.Proposal__c) {
                continue;
            }
            if (yi.Proposal__c != null) {
                proposalIds.add(yi.Proposal__c);
            }
            if (oldYi.Proposal__c != null) {
                proposalIds.add(oldYi.Proposal__c);
            }
        }
        recalculate(proposalIds);
    }

    public static void recalculate(Set<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            return;
        }

        // proposal -> budget head -> type -> amount
        Map<Id, Map<String, Map<String, Decimal>>> sums = new Map<Id, Map<String, Map<String, Decimal>>>();
        for (AggregateResult ar : [
            SELECT Quarter__r.Yearly_Installment__r.Proposal__c proposalId,
                   Budget_Head__c budgetHead, Type__c expenseType, SUM(Amount_INR__c) total
            FROM Expense__c
            WHERE Quarter__r.Yearly_Installment__r.Proposal__c IN :proposalIds
            GROUP BY Quarter__r.Yearly_Installment__r.Proposal__c, Budget_Head__c, Type__c
        ]) {
            Id proposalId = (Id) ar.get('proposalId');
            String head = (String) ar.get('budgetHead');
            String expenseType = (String) ar.get('expenseType');
            if (!sums.containsKey(proposalId)) {
                sums.put(proposalId, new Map<String, Map<String, Decimal>>());
            }
            if (!sums.get(proposalId).containsKey(head)) {
                sums.get(proposalId).put(head, new Map<String, Decimal>());
            }
            sums.get(proposalId).get(head).put(expenseType, (Decimal) ar.get('total'));
        }

        List<String> fieldNames = new List<String>();
        for (Cfg cfg : CONFIG) {
            fieldNames.add(cfg.proposalField);
        }
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Proposal__c proposal : Database.query(
            'SELECT Id, ' + String.join(fieldNames, ', ') + ' FROM Proposal__c WHERE Id IN :proposalIds'
        )) {
            Boolean changed = false;
            Proposal__c row = new Proposal__c(Id = proposal.Id);
            for (Cfg cfg : CONFIG) {
                Decimal newValue = total(sums.get(proposal.Id), cfg);
                Decimal oldValue = (Decimal) proposal.get(cfg.proposalField);
                if ((oldValue == null ? 0 : oldValue) != newValue) {
                    changed = true;
                }
                row.put(cfg.proposalField, newValue);
            }
            if (changed) {
                toUpdate.add(row);
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    private static Decimal total(Map<String, Map<String, Decimal>> byHead, Cfg cfg) {
        Decimal result = 0;
        if (byHead == null || !byHead.containsKey(cfg.budgetHead)) {
            return result;
        }
        for (String expenseType : byHead.get(cfg.budgetHead).keySet()) {
            if (!cfg.hostOnly || expenseType == 'Host') {
                result += byHead.get(cfg.budgetHead).get(expenseType);
            }
        }
        return result;
    }
}