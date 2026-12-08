// Rolls Quarter__c.Spent_Internship__c up into Yearly_Installments__c.Spent_Internship__c - see YearlyInstallmentInternshipRollup.
trigger QuarterInternshipSpentTrigger on Quarter__c (after insert, after update, after delete, after undelete) {
    YearlyInstallmentInternshipRollup.onQuartersChange(
        Trigger.isDelete ? Trigger.old : Trigger.new,
        Trigger.isUpdate ? Trigger.oldMap : null
    );
}