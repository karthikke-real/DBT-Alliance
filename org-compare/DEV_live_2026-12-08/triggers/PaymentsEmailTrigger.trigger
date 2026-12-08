// Applicant emails for a payment: disbursement approval and fund disbursement. See PaymentEmailNotifier.
trigger PaymentsEmailTrigger on Payments__c (after insert, after update) {
    PaymentEmailNotifier.handle(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
}