trigger YearlyInstallmentTrigger on Yearly_Installments__c(after update) {
    // Finance workflow: Tasks, bell notifications and SES emails for the Finance Officer / Finance Manager when Status__c changes.
    YearlyInstallmentFinanceHandler.onAfterUpdate(Trigger.new, Trigger.oldMap);
}