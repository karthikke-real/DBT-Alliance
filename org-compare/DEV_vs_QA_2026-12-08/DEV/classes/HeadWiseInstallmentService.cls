/**
 * Head Wise Yearly Installment Amount (Yearly_Installments__c.Head_Wise_Yearly_Installment_Amount__c).
 *
 * The Proposal's Expense_Detail__c records hold the approved budget year wise and head wise (one record per Budget Head,
 * Approved_Year1_Amount__c .. Approved_Year5_Amount__c). The Head Wise amount of Yearly Installment N is the total, over ALL
 * Budget Heads of the Proposal, of Approved Year N Amount (Staff Year N + Equipment Year N + Access Charges Year N + ...).
 * A year beyond 5 has no Approved Year column, so it gets 0.
 * Head_Wise_Yearly_Installment_Requested__c is the same calculation on Requested Year N Amount.
 *
 * Used in two places:
 *   - ProposalInstallmentHandler fills the field (applyTo) just before it inserts the Yearly Installments at Award.
 *   - ExpenseDetailHeadWiseTrigger refreshes the existing Yearly Installments (recalculate) when an Expense Detail's
 *     approved year amounts change, so a later budget revision keeps the field right.
 * Nothing else reads or changes the existing schedule; the field is additional information.
 */
public without sharing class HeadWiseInstallmentService {

    private static final Integer MAX_YEARS = 5;

    // proposalId -> [Year 1 total, ..., Year 5 total] over every Expense Detail of that proposal (one aggregate query).
    private static Map<Id, List<Decimal>> totalsByProposal(Set<Id> proposalIds) {
        Map<Id, List<Decimal>> result = new Map<Id, List<Decimal>>();
        if (proposalIds == null || proposalIds.isEmpty()) {
            return result;
        }
        for (AggregateResult ar : [
            SELECT Proposal__c p,
                   SUM(Approved_Year1_Amount__c) y1, SUM(Approved_Year2_Amount__c) y2, SUM(Approved_Year3_Amount__c) y3,
                   SUM(Approved_Year4_Amount__c) y4, SUM(Approved_Year5_Amount__c) y5
            FROM Expense_Detail__c
            WHERE Proposal__c IN :proposalIds
            GROUP BY Proposal__c
        ]) {
            List<Decimal> totals = new List<Decimal>();
            for (Integer i = 1; i <= MAX_YEARS; i++) {
                Decimal value = (Decimal) ar.get('y' + i);
                totals.add(value == null ? 0 : value);
            }
            result.put((Id) ar.get('p'), totals);
        }
        return result;
    }

    // Same as totalsByProposal but on Requested_Year1..5_Amount__c (feeds Head_Wise_Yearly_Installment_Requested__c).
    private static Map<Id, List<Decimal>> requestedTotalsByProposal(Set<Id> proposalIds) {
        Map<Id, List<Decimal>> result = new Map<Id, List<Decimal>>();
        if (proposalIds == null || proposalIds.isEmpty()) {
            return result;
        }
        for (AggregateResult ar : [
            SELECT Proposal__c p,
                   SUM(Requested_Year1_Amount__c) y1, SUM(Requested_Year2_Amount__c) y2, SUM(Requested_Year3_Amount__c) y3,
                   SUM(Requested_Year4_Amount__c) y4, SUM(Requested_Year5_Amount__c) y5
            FROM Expense_Detail__c
            WHERE Proposal__c IN :proposalIds
            GROUP BY Proposal__c
        ]) {
            List<Decimal> totals = new List<Decimal>();
            for (Integer i = 1; i <= MAX_YEARS; i++) {
                Decimal value = (Decimal) ar.get('y' + i);
                totals.add(value == null ? 0 : value);
            }
            result.put((Id) ar.get('p'), totals);
        }
        return result;
    }

    public static final String HEAD_EQUIPMENT = 'Equipment';
    public static final String HEAD_TRAVEL = 'Travel to Meeting';
    public static final String HEAD_WOHI = 'WOHI Allowance';

    // proposalId -> Budget Head -> [Year 1 .. Year 5] Approved amounts, for the Equipment, Travel to Meeting and WOHI Allowance heads
    // only (one aggregate query). Used by ProposalInstallmentHandler instead of the coordinator APA's year-wise values.
    public static Map<Id, Map<String, List<Decimal>>> extraHeadsByProposal(Set<Id> proposalIds) {
        Map<Id, Map<String, List<Decimal>>> result = new Map<Id, Map<String, List<Decimal>>>();
        if (proposalIds == null || proposalIds.isEmpty()) {
            return result;
        }
        for (AggregateResult ar : [
            SELECT Proposal__c p, Budget_Head__c h,
                   SUM(Approved_Year1_Amount__c) y1, SUM(Approved_Year2_Amount__c) y2, SUM(Approved_Year3_Amount__c) y3,
                   SUM(Approved_Year4_Amount__c) y4, SUM(Approved_Year5_Amount__c) y5
            FROM Expense_Detail__c
            WHERE Proposal__c IN :proposalIds AND Budget_Head__c IN (:HEAD_EQUIPMENT, :HEAD_TRAVEL, :HEAD_WOHI)
            GROUP BY Proposal__c, Budget_Head__c
        ]) {
            List<Decimal> perYear = new List<Decimal>();
            for (Integer i = 1; i <= MAX_YEARS; i++) {
                Decimal value = (Decimal) ar.get('y' + i);
                perYear.add(value == null ? 0 : value);
            }
            Id proposalId = (Id) ar.get('p');
            if (!result.containsKey(proposalId)) {
                result.put(proposalId, new Map<String, List<Decimal>>());
            }
            result.get(proposalId).put((String) ar.get('h'), perYear);
        }
        return result;
    }

    // Approved amount of one head for year N (1..5) from extraHeadsByProposal; 0 when the head or the year is missing.
    public static Decimal headYearAmount(Map<String, List<Decimal>> heads, String budgetHead, Integer yearNumber) {
        if (heads == null || !heads.containsKey(budgetHead) || yearNumber < 1 || yearNumber > MAX_YEARS) {
            return 0;
        }
        return heads.get(budgetHead)[yearNumber - 1];
    }

    // Approved amount of one head over all five years.
    public static Decimal headTotal(Map<String, List<Decimal>> heads, String budgetHead) {
        Decimal total = 0;
        for (Integer year = 1; year <= MAX_YEARS; year++) {
            total += headYearAmount(heads, budgetHead, year);
        }
        return total;
    }

    private static Decimal amountFor(Map<Id, List<Decimal>> totals, Id proposalId, Decimal yearNumber) {
        List<Decimal> perYear = totals.get(proposalId);
        if (perYear == null || yearNumber == null || yearNumber < 1 || yearNumber > MAX_YEARS) {
            return 0;
        }
        return perYear[yearNumber.intValue() - 1];
    }

    // proposalId -> [Year 1 .. Year 5] approved totals over every Budget Head (what the Head Wise amount is built from).
    public static Map<Id, List<Decimal>> yearTotalsByProposal(Set<Id> proposalIds) {
        return totalsByProposal(proposalIds);
    }

    // The Head Wise amount of Yearly Installment N: the approved total of Year N over all Budget Heads; 0 for a year beyond 5.
    public static Decimal yearAmount(List<Decimal> perYear, Integer yearNumber) {
        if (perYear == null || yearNumber == null || yearNumber < 1 || yearNumber > MAX_YEARS) {
            return 0;
        }
        return perYear[yearNumber - 1];
    }

    // Fills the field on Yearly Installments that are about to be inserted (no extra DML).
    public static void applyTo(List<Yearly_Installments__c> years) {
        Set<Id> proposalIds = new Set<Id>();
        for (Yearly_Installments__c year : years) {
            if (year.Proposal__c != null) {
                proposalIds.add(year.Proposal__c);
            }
        }
        Map<Id, List<Decimal>> totals = totalsByProposal(proposalIds);
        Map<Id, List<Decimal>> requested = requestedTotalsByProposal(proposalIds);
        for (Yearly_Installments__c year : years) {
            year.Head_Wise_Yearly_Installment_Amount__c = amountFor(totals, year.Proposal__c, year.Year_Number__c);
            year.Head_Wise_Yearly_Installment_Requested__c = amountFor(requested, year.Proposal__c, year.Year_Number__c);
        }
    }

    // Recalculates the field on the existing Yearly Installments of these proposals; only changed records are updated.
    public static void recalculate(Set<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            return;
        }
        Map<Id, List<Decimal>> totals = totalsByProposal(proposalIds);
        Map<Id, List<Decimal>> requested = requestedTotalsByProposal(proposalIds);
        List<Yearly_Installments__c> toUpdate = new List<Yearly_Installments__c>();
        for (Yearly_Installments__c year : [
            SELECT Id, Proposal__c, Year_Number__c, Head_Wise_Yearly_Installment_Amount__c, Head_Wise_Yearly_Installment_Requested__c
            FROM Yearly_Installments__c
            WHERE Proposal__c IN :proposalIds
        ]) {
            Decimal amount = amountFor(totals, year.Proposal__c, year.Year_Number__c);
            Decimal requestedAmount = amountFor(requested, year.Proposal__c, year.Year_Number__c);
            if (year.Head_Wise_Yearly_Installment_Amount__c != amount || year.Head_Wise_Yearly_Installment_Requested__c != requestedAmount) {
                toUpdate.add(new Yearly_Installments__c(Id = year.Id, Head_Wise_Yearly_Installment_Amount__c = amount,
                    Head_Wise_Yearly_Installment_Requested__c = requestedAmount));
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    // ExpenseDetailHeadWiseTrigger (after insert / update / delete / undelete).
    public static void onExpenseDetailChange(List<Expense_Detail__c> records, Map<Id, Expense_Detail__c> oldMap) {
        Set<Id> proposalIds = new Set<Id>();
        for (Expense_Detail__c detail : records) {
            Expense_Detail__c oldDetail = oldMap == null ? null : oldMap.get(detail.Id);
            if (oldDetail != null && !approvedYearsChanged(detail, oldDetail)) {
                continue;
            }
            if (detail.Proposal__c != null) {
                proposalIds.add(detail.Proposal__c);
            }
            if (oldDetail != null && oldDetail.Proposal__c != null) {
                proposalIds.add(oldDetail.Proposal__c);
            }
        }
        recalculate(proposalIds);
    }

    private static Boolean approvedYearsChanged(Expense_Detail__c a, Expense_Detail__c b) {
        return a.Proposal__c != b.Proposal__c
            || a.Approved_Year1_Amount__c != b.Approved_Year1_Amount__c
            || a.Approved_Year2_Amount__c != b.Approved_Year2_Amount__c
            || a.Approved_Year3_Amount__c != b.Approved_Year3_Amount__c
            || a.Approved_Year4_Amount__c != b.Approved_Year4_Amount__c
            || a.Approved_Year5_Amount__c != b.Approved_Year5_Amount__c
            || a.Requested_Year1_Amount__c != b.Requested_Year1_Amount__c
            || a.Requested_Year2_Amount__c != b.Requested_Year2_Amount__c
            || a.Requested_Year3_Amount__c != b.Requested_Year3_Amount__c
            || a.Requested_Year4_Amount__c != b.Requested_Year4_Amount__c
            || a.Requested_Year5_Amount__c != b.Requested_Year5_Amount__c;
    }
}