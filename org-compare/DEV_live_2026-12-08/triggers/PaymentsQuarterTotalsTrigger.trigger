// Quarter__c is a lookup on Payments__c (not a master-detail), so it cannot roll payments up: this keeps the quarter's
// Amount_Released__c / Amount_In_Process__c / Last_Paid_On__c in step. See QuarterTotalsHandler.refreshQuarterPaymentTotals.
// (The earlier version of this trigger was retired when Quarter__c rolled Payments__c up; that is no longer the case.)
trigger PaymentsQuarterTotalsTrigger on Payments__c (after insert, after update, after delete, after undelete) {
    QuarterTotalsHandler.refreshQuarterPaymentTotals(
        Trigger.isDelete ? Trigger.old : Trigger.new,
        Trigger.isUpdate ? Trigger.oldMap : null
    );
}