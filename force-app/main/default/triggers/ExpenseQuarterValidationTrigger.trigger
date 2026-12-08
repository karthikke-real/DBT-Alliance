trigger ExpenseQuarterValidationTrigger on Expense__c (before insert, before update, before delete) {
    if (Trigger.isDelete) {
        ExpenseQuarterValidator.validateReportState(Trigger.old, null, true);
    } else {
        ExpenseQuarterValidator.setYearlyInstallment(Trigger.new);
        ExpenseQuarterValidator.validate(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
        ExpenseQuarterValidator.validateReportState(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null, false);
    }
}