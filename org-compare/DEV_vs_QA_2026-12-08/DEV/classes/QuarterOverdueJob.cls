/*
 * Marks quarters whose report is overdue (Quarter__c.Overdue__c).
 *
 *   Run once right now (marks only, sends no email):
 *   Database.executeBatch(new QuarterOverdueJob());
 *
 * A quarter is marked when Status is 'Active', Period End Date is before today and Report Status
 * is blank. Quarters already marked are not selected, so they are never updated again. The tick
 * stays after the report is submitted.
 *
 * QuarterReportScheduler runs this first and then the email job.
 */
public without sharing class QuarterOverdueJob implements Database.Batchable<SObject> {

    private final Boolean sendRemindersAfter;

    public QuarterOverdueJob() {
        this(false);
    }

    public QuarterOverdueJob(Boolean sendRemindersAfter) {
        this.sendRemindersAfter = sendRemindersAfter;
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        return Database.getQueryLocator([
            SELECT Id
            FROM Quarter__c
            WHERE Status__c = 'Active'
            AND Period_End_Date__c < TODAY
            AND Report_Status__c = null
            AND Overdue__c = false
        ]);
    }

    public void execute(Database.BatchableContext context, List<Quarter__c> scope) {
        for (Quarter__c quarter : scope) {
            quarter.Overdue__c = true;
        }
        // One record that cannot be saved (for example a validation rule) must not stop the others.
        for (Database.SaveResult result : Database.update(scope, false)) {
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Quarter not marked as overdue: ' + result.getId() + ' ' + result.getErrors());
            }
        }
    }

    public void finish(Database.BatchableContext context) {
        if (sendRemindersAfter) {
            Database.executeBatch(new QuarterReportReminderJob(), QuarterReportReminderJob.BATCH_SIZE);
        }
    }
}