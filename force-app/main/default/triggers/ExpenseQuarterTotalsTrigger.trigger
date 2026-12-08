// RETIRED: Quarter__c.Spent_Amount__c is a roll-up summary of Expense__c now, so nothing recalculates it here.
// Old trigger, kept for reference:
// trigger ExpenseQuarterTotalsTrigger on Expense__c (after insert, after update, after delete, after undelete) {
//     QuarterTotalsHandler.onExpensesChange(
//         Trigger.isDelete ? Trigger.old : Trigger.new,
//         Trigger.isUpdate ? Trigger.oldMap : null
//     );
// }
trigger ExpenseQuarterTotalsTrigger on Expense__c (after insert) {
}