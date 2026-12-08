// Keeps the Proposal__c.Overall_Spent_*_Host__c totals in step with the expenses - see ProposalHostSpentRollup.
trigger ExpenseHostSpentTrigger on Expense__c (after insert, after update, after delete, after undelete) {
    ProposalHostSpentRollup.onExpensesChange(
        Trigger.isDelete ? Trigger.old : Trigger.new,
        Trigger.isUpdate ? Trigger.oldMap : null
    );
}