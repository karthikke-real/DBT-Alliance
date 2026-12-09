trigger TrainingBudgetTrigger on Training_Budget__c (after insert, after update, after delete, after undelete) {
    // Roll Total_Cost__c up to the Applicant Proposal Association's Internship / Faculty training cost
    // fields (by Training Type and Year of Grant) - see TrainingBudgetRollupHandler.
    TrainingBudgetRollupHandler.recalculateFor(Trigger.new, Trigger.old);
}