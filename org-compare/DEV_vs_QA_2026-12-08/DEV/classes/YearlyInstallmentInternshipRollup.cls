/**
 * Custom roll-up: Yearly_Installments__c.Spent_Internship__c = SUM of Quarter__c.Spent_Internship__c of its quarters.
 * Quarter__c.Spent_Internship__c is itself a roll-up of the Applicant "Internship" expenses, so adding, changing or
 * deleting such an expense updates the quarter, which runs QuarterInternshipSpentTrigger.
 */
public without sharing class YearlyInstallmentInternshipRollup {

    public static void onQuartersChange(List<Quarter__c> quarters, Map<Id, Quarter__c> oldMap) {
        Set<Id> installmentIds = new Set<Id>();
        for (Quarter__c quarter : quarters) {
            if (oldMap == null) {
                // insert / delete / undelete: only a quarter that carries an amount changes the total
                if (quarter.Spent_Internship__c != null && quarter.Spent_Internship__c != 0) {
                    installmentIds.add(quarter.Yearly_Installment__c);
                }
                continue;
            }
            Quarter__c old = oldMap.get(quarter.Id);
            if (quarter.Spent_Internship__c != old.Spent_Internship__c
                || quarter.Yearly_Installment__c != old.Yearly_Installment__c) {
                installmentIds.add(quarter.Yearly_Installment__c);
                installmentIds.add(old.Yearly_Installment__c);
            }
        }
        installmentIds.remove(null);
        recalculate(installmentIds);
    }

    // Also usable to fill existing records: YearlyInstallmentInternshipRollup.recalculate(installmentIds);
    public static void recalculate(Set<Id> installmentIds) {
        if (installmentIds.isEmpty()) {
            return;
        }
        Map<Id, Decimal> totals = new Map<Id, Decimal>();
        for (AggregateResult result : [
            SELECT Yearly_Installment__c installmentId, SUM(Spent_Internship__c) total
            FROM Quarter__c
            WHERE Yearly_Installment__c IN :installmentIds
            WITH SYSTEM_MODE
            GROUP BY Yearly_Installment__c
        ]) {
            totals.put((Id) result.get('installmentId'), (Decimal) result.get('total'));
        }

        List<Yearly_Installments__c> changed = new List<Yearly_Installments__c>();
        for (Yearly_Installments__c installment : [
            SELECT Id, Spent_Internship__c FROM Yearly_Installments__c WHERE Id IN :installmentIds WITH SYSTEM_MODE
        ]) {
            Decimal total = totals.get(installment.Id) == null ? 0 : totals.get(installment.Id);
            if (installment.Spent_Internship__c != total) {
                changed.add(new Yearly_Installments__c(Id = installment.Id, Spent_Internship__c = total));
            }
        }
        if (!changed.isEmpty()) {
            update as system changed;
        }
    }
}