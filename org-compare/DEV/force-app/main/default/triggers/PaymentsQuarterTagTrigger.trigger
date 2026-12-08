// A payment's Yearly Installment / Quarter: see QuarterTotalsHandler.setPaymentParents.
// Old: QuarterTotalsHandler.setPaymentParents(Trigger.new);  (copied the Quarter's Yearly Installment onto every payment)
trigger PaymentsQuarterTagTrigger on Payments__c (before insert, before update) {
    if (Trigger.isInsert) {
        QuarterTotalsHandler.validateCurrentYear(Trigger.new);
    }
    QuarterTotalsHandler.setPaymentParents(Trigger.new, Trigger.isInsert);
}