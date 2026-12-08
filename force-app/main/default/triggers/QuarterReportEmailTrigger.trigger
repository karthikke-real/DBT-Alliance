// Report submission acknowledgement when a quarter's Report Status becomes Submitted. See QuarterReportEmailNotifier.
trigger QuarterReportEmailTrigger on Quarter__c (after insert, after update) {
    QuarterReportEmailNotifier.handle(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
}