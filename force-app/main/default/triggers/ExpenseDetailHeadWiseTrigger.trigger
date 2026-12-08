// Keeps Yearly_Installments__c.Head_Wise_Yearly_Installment_Amount__c in step with the Proposal's Expense Details.
trigger ExpenseDetailHeadWiseTrigger on Expense_Detail__c (after insert, after update, after delete, after undelete) {
    HeadWiseInstallmentService.onExpenseDetailChange(
        Trigger.isDelete ? Trigger.old : Trigger.new,
        Trigger.isUpdate ? Trigger.oldMap : null
    );
}