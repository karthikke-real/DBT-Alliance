/**
 * RETIRED (kept below, commented out): Quarter__c.Released_Amount__c and Spent_Amount__c are now real roll-up
 * summaries (Payments__c and Expense__c are master-detail children of Quarter__c), so nothing recalculates them
 * here any more. What is live: setPaymentParents, which copies the Quarter's Yearly Installment onto a payment.
 *
 * Old description: keeps Quarter__c.Total_Released__c and Total_Spent__c in step with the records tagged to the
 * quarter. Both are lookups (Payments__c.Quarter__c, Expense__c.Quarter__c), so Salesforce cannot
 * roll them up; this recalculates them from the child records whenever those change.
 *
 *   Total_Released__c = SUM(Payments__c.Amount__c)      where Status__c = 'Success'
 *   Total_Spent__c    = SUM(Expense__c.Amount_INR__c)   (the GSR rows)
 *
 * Bulk-safe: one aggregate query and one update per object per transaction. Runs without sharing
 * so the totals are correct whoever saves the payment or expense.
 */
public without sharing class QuarterTotalsHandler {

    // Payments can be made only for the ACTIVE year: the Yearly Installment whose Active_Status__c is checked (set to the first
    // year at award and moved to the next year when the last quarter of a year is approved). Old rule: the year whose start
    // and end dates contain today (isCurrentYear below). One switch for both the popup (ProposalInstallmentsController) and
    // the trigger below; set it to false to allow payments against any year again.
    public static final Boolean ENFORCE_CURRENT_YEAR_ONLY = true;

    public static Boolean isCurrentYear(Date startDate, Date endDate) {
        Date today = Date.today();
        return startDate != null && endDate != null && startDate <= today && today <= endDate;
    }

    // Before insert of Payments__c: the Yearly Installment must be the current year. (Not checked on update, so a payment
    // that already exists can still go from Pending / In Progress to Success or Failed.)
    public static void validateCurrentYear(List<Payments__c> payments) {
        if (!ENFORCE_CURRENT_YEAR_ONLY) {
            return;
        }
        Set<Id> yearlyIds = new Set<Id>();
        for (Payments__c pay : payments) {
            if (pay.Yearly_Installment__c != null) {
                yearlyIds.add(pay.Yearly_Installment__c);
            }
        }
        if (yearlyIds.isEmpty()) {
            return;
        }
        Map<Id, Yearly_Installments__c> years = new Map<Id, Yearly_Installments__c>([
            SELECT Id, Name, Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c, Active_Status__c
            FROM Yearly_Installments__c WHERE Id IN :yearlyIds
        ]);
        for (Payments__c pay : payments) {
            Yearly_Installments__c year = pay.Yearly_Installment__c == null ? null : years.get(pay.Yearly_Installment__c);
            // Old rule: if (year != null && !isCurrentYear(year.Yearly_Installment_Start_Date__c, year.Yearly_Installment_End_Date__c)) {
            if (year != null && year.Active_Status__c != true) {
                pay.addError('Payments can be made only for the current (Active) year. ' + year.Name + ' is not the Active year.');
            }
        }
    }

    // Before insert (and update) of Payments__c. A payment belongs to a Yearly Installment (required, master-detail) and
    // optionally to a Quarter (lookup):
    //   - Yearly Installment empty but a Quarter given: take the Quarter's Yearly Installment.
    //   - Quarter empty (on insert): tag the proposal's CURRENT quarter, i.e. the in-grant quarter that contains today;
    //     if none contains today, the latest in-grant quarter that has already started; if there is none, it stays empty.
    //     Money is counted in the quarter it was received in, whichever year it is paid against.
    public static void setPaymentParents(List<Payments__c> payments, Boolean isInsert) {
        Set<Id> quarterIds = new Set<Id>();
        Set<Id> yearlyIds = new Set<Id>();
        for (Payments__c pay : payments) {
            if (pay.Quarter__c != null && pay.Yearly_Installment__c == null) {
                quarterIds.add(pay.Quarter__c);
            }
            if (isInsert && pay.Quarter__c == null && pay.Yearly_Installment__c != null) {
                yearlyIds.add(pay.Yearly_Installment__c);
            }
        }
        if (quarterIds.isEmpty() && yearlyIds.isEmpty()) {
            return;
        }
        Map<Id, Quarter__c> quarters = new Map<Id, Quarter__c>();
        if (!quarterIds.isEmpty()) {
            quarters = new Map<Id, Quarter__c>([SELECT Id, Yearly_Installment__c FROM Quarter__c WHERE Id IN :quarterIds]);
        }
        Map<Id, Id> proposalByYearly = new Map<Id, Id>();
        Map<Id, Id> currentQuarterByProposal = new Map<Id, Id>();
        if (!yearlyIds.isEmpty()) {
            for (Yearly_Installments__c yearly : [SELECT Id, Proposal__c FROM Yearly_Installments__c WHERE Id IN :yearlyIds]) {
                proposalByYearly.put(yearly.Id, yearly.Proposal__c);
            }
            Date today = Date.today();
            Set<Id> proposalIds = new Set<Id>(proposalByYearly.values());
            proposalIds.remove(null);
            // Oldest first: the first quarter that has not ended is the current one; otherwise the last one seen.
            Map<Id, Id> latestStarted = new Map<Id, Id>();
            Map<Id, Id> activeByProposal = new Map<Id, Id>();
            // Old filter: WHERE Proposal__c IN :proposalIds AND In_Grant_Period__c = true AND Period_Start_Date__c <= :today
            // The Active quarter is found whatever its dates (the next year's first quarter becomes Active before it starts); the
            // "started" condition now only feeds the date fallback for a proposal with no Active quarter.
            for (Quarter__c q : [
                SELECT Id, Proposal__c, Period_End_Date__c, Status__c FROM Quarter__c
                WHERE Proposal__c IN :proposalIds AND In_Grant_Period__c = true
                    AND (Status__c = 'Active' OR Period_Start_Date__c <= :today)
                ORDER BY Period_Start_Date__c ASC
            ]) {
                latestStarted.put(q.Proposal__c, q.Id);
                // The Active quarter is the current one (first Active wins); the date rule below is only the fallback
                // for a proposal that has no Active quarter.
                if (q.Status__c == 'Active') {
                    activeByProposal.put(q.Proposal__c, activeByProposal.containsKey(q.Proposal__c) ? activeByProposal.get(q.Proposal__c) : q.Id);
                }
                if ((q.Period_End_Date__c == null || q.Period_End_Date__c >= today) && !currentQuarterByProposal.containsKey(q.Proposal__c)) {
                    currentQuarterByProposal.put(q.Proposal__c, q.Id);
                }
            }
            for (Id proposalId : latestStarted.keySet()) {
                if (!currentQuarterByProposal.containsKey(proposalId)) {
                    currentQuarterByProposal.put(proposalId, latestStarted.get(proposalId));
                }
            }
            // Status wins over the dates.
            currentQuarterByProposal.putAll(activeByProposal);
        }
        for (Payments__c pay : payments) {
            if (pay.Quarter__c != null && pay.Yearly_Installment__c == null) {
                Quarter__c quarter = quarters.get(pay.Quarter__c);
                if (quarter != null) {
                    pay.Yearly_Installment__c = quarter.Yearly_Installment__c;
                }
            } else if (isInsert && pay.Quarter__c == null && pay.Yearly_Installment__c != null) {
                Id proposalId = proposalByYearly.get(pay.Yearly_Installment__c);
                if (proposalId != null && currentQuarterByProposal.containsKey(proposalId)) {
                    pay.Quarter__c = currentQuarterByProposal.get(proposalId);
                }
            }
        }
    }

    // After insert / update / delete / undelete of Payments__c: Quarter__c is a lookup, so it cannot roll the payments up;
    // recalculate Amount_Released__c (Success), Amount_In_Process__c (Pending / In Progress) and Last_Paid_On__c of every
    // quarter the changed payments are (or were) tagged to. records = Trigger.new (Trigger.old on delete);
    // oldMap = Trigger.oldMap on update, null otherwise.
    public static void refreshQuarterPaymentTotals(List<Payments__c> records, Map<Id, Payments__c> oldMap) {
        Set<Id> quarterIds = new Set<Id>();
        for (Payments__c pay : records) {
            Payments__c oldPay = oldMap == null ? null : oldMap.get(pay.Id);
            if (oldPay == null) {
                addIfSet(quarterIds, pay.Quarter__c);
                continue;
            }
            if (pay.Quarter__c != oldPay.Quarter__c || pay.Amount__c != oldPay.Amount__c
                || pay.Status__c != oldPay.Status__c || pay.Payment_Date__c != oldPay.Payment_Date__c) {
                addIfSet(quarterIds, pay.Quarter__c);
                addIfSet(quarterIds, oldPay.Quarter__c);
            }
        }
        if (quarterIds.isEmpty()) {
            return;
        }
        Map<Id, Decimal> released = new Map<Id, Decimal>();
        Map<Id, Decimal> inProcess = new Map<Id, Decimal>();
        Map<Id, Datetime> lastPaid = new Map<Id, Datetime>();
        for (AggregateResult ar : [
            SELECT Quarter__c q, Status__c s, SUM(Amount__c) total, MAX(Payment_Date__c) lastDate
            FROM Payments__c WHERE Quarter__c IN :quarterIds GROUP BY Quarter__c, Status__c
        ]) {
            Id quarterId = (Id) ar.get('q');
            String status = (String) ar.get('s');
            Decimal total = (Decimal) ar.get('total');
            if (status == 'Success') {
                released.put(quarterId, total);
                lastPaid.put(quarterId, (Datetime) ar.get('lastDate'));
            } else if (status == 'Pending' || status == 'In Progress') {
                inProcess.put(quarterId, (inProcess.containsKey(quarterId) ? inProcess.get(quarterId) : 0) + total);
            }
        }
        List<Quarter__c> toUpdate = new List<Quarter__c>();
        for (Id quarterId : quarterIds) {
            toUpdate.add(new Quarter__c(
                Id = quarterId,
                Amount_Released__c = released.containsKey(quarterId) ? released.get(quarterId) : 0,
                Amount_In_Process__c = inProcess.containsKey(quarterId) ? inProcess.get(quarterId) : 0,
                Last_Paid_On__c = lastPaid.get(quarterId)
            ));
        }
        update toUpdate;
    }

    private static void addIfSet(Set<Id> ids, Id quarterId) {
        if (quarterId != null) {
            ids.add(quarterId);
        }
    }

    // Old setPaymentParents (Payments__c was a master-detail child of Quarter__c), kept for reference:
    // // Before insert / update of Payments__c: the payment's Yearly Installment is always the one its Quarter belongs to.
    // public static void setPaymentParents(List<Payments__c> payments) {
    // Set<Id> quarterIds = new Set<Id>();
    // for (Payments__c pay : payments) {
    // if (pay.Quarter__c != null) {
    // quarterIds.add(pay.Quarter__c);
    // }
    // }
    // if (quarterIds.isEmpty()) {
    // return;
    // }
    // Map<Id, Quarter__c> quarters = new Map<Id, Quarter__c>([
    // SELECT Id, Yearly_Installment__c FROM Quarter__c WHERE Id IN :quarterIds
    // ]);
    // for (Payments__c pay : payments) {
    // Quarter__c quarter = pay.Quarter__c == null ? null : quarters.get(pay.Quarter__c);
    // if (quarter != null) {
    // pay.Yearly_Installment__c = quarter.Yearly_Installment__c;
    // }
    // }
    // }

    /* ON HOLD (Quarter totals are roll-ups now):


    private static final String PAYMENT_SUCCESS = 'Success';

    // records = Trigger.new (Trigger.old on delete); oldMap = Trigger.oldMap (null on insert/undelete).
    public static void onPaymentsChange(List<Payments__c> records, Map<Id, Payments__c> oldMap) {
        Set<Id> quarterIds = new Set<Id>();
        for (Payments__c pay : records) {
            Payments__c oldPay = oldMap == null ? null : oldMap.get(pay.Id);
            if (oldPay == null) {
                addIfSet(quarterIds, pay.Quarter__c);
                continue;
            }
            if (pay.Quarter__c != oldPay.Quarter__c || pay.Amount__c != oldPay.Amount__c || pay.Status__c != oldPay.Status__c) {
                addIfSet(quarterIds, pay.Quarter__c);
                addIfSet(quarterIds, oldPay.Quarter__c);
            }
        }
        if (quarterIds.isEmpty()) {
            return;
        }
        Map<Id, Decimal> totals = new Map<Id, Decimal>();
        for (AggregateResult ar : [
            SELECT Quarter__c q, SUM(Amount__c) total
            FROM Payments__c
            WHERE Quarter__c IN :quarterIds AND Status__c = :PAYMENT_SUCCESS
            GROUP BY Quarter__c
        ]) {
            totals.put((Id) ar.get('q'), (Decimal) ar.get('total'));
        }
        writeTotals(quarterIds, totals, true);
    }

    public static void onExpensesChange(List<Expense__c> records, Map<Id, Expense__c> oldMap) {
        Set<Id> quarterIds = new Set<Id>();
        for (Expense__c exp : records) {
            Expense__c oldExp = oldMap == null ? null : oldMap.get(exp.Id);
            if (oldExp == null) {
                addIfSet(quarterIds, exp.Quarter__c);
                continue;
            }
            if (exp.Quarter__c != oldExp.Quarter__c || exp.Amount_INR__c != oldExp.Amount_INR__c) {
                addIfSet(quarterIds, exp.Quarter__c);
                addIfSet(quarterIds, oldExp.Quarter__c);
            }
        }
        if (quarterIds.isEmpty()) {
            return;
        }
        Map<Id, Decimal> totals = new Map<Id, Decimal>();
        for (AggregateResult ar : [
            SELECT Quarter__c q, SUM(Amount_INR__c) total
            FROM Expense__c
            WHERE Quarter__c IN :quarterIds
            GROUP BY Quarter__c
        ]) {
            totals.put((Id) ar.get('q'), (Decimal) ar.get('total'));
        }
        writeTotals(quarterIds, totals, false);
    }

    private static void addIfSet(Set<Id> ids, Id quarterId) {
        if (quarterId != null) {
            ids.add(quarterId);
        }
    }

    // A quarter with no matching child rows is set back to 0.
    private static void writeTotals(Set<Id> quarterIds, Map<Id, Decimal> totals, Boolean released) {
        List<Quarter__c> toUpdate = new List<Quarter__c>();
        for (Id quarterId : quarterIds) {
            Decimal total = totals.containsKey(quarterId) ? totals.get(quarterId) : 0;
            Quarter__c q = new Quarter__c(Id = quarterId);
            if (released) {
                q.Total_Released__c = total;
            } else {
                q.Total_Spent__c = total;
            }
            toUpdate.add(q);
        }
        update toUpdate;
    }

    // Before-insert helper for Payments__c: a payment inherits the Quarter of its Installment
    // (one Installment is created per Quarter at award) unless a Quarter was set explicitly.
    public static void tagPaymentsFromInstallment(List<Payments__c> payments) {
        Set<Id> installmentIds = new Set<Id>();
        for (Payments__c pay : payments) {
            if (pay.Quarter__c == null && pay.Installment__c != null) {
                installmentIds.add(pay.Installment__c);
            }
        }
        if (installmentIds.isEmpty()) {
            return;
        }
        Map<Id, Installment__c> installments = new Map<Id, Installment__c>([
            SELECT Id, Quarter__c FROM Installment__c WHERE Id IN :installmentIds
        ]);
        for (Payments__c pay : payments) {
            if (pay.Quarter__c != null || pay.Installment__c == null) {
                continue;
            }
            Installment__c installment = installments.get(pay.Installment__c);
            if (installment != null) {
                pay.Quarter__c = installment.Quarter__c;
            }
        }
    }
    */
}