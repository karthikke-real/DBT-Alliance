/*
 * The one scheduler for Quarter__c: marks overdue quarters, then sends the report reminders.
 *
 *   Schedule once (runs every day at 07:00) - safe to run again, it never creates a duplicate:
 *   QuarterReportScheduler.scheduleDaily();
 *   Run both steps once right now:
 *   new QuarterReportScheduler().execute(null);
 */
public without sharing class QuarterReportScheduler implements Schedulable {

    public static final String JOB_NAME = 'Quarter Report Reminder Daily';
    public static final String DEFAULT_CRON = '0 0 7 * * ?';

    public void execute(SchedulableContext context) {
        Database.executeBatch(new QuarterOverdueJob(true));
    }

    // Schedules the daily run. If it is already scheduled, the existing job Id is returned.
    public static Id scheduleDaily() {
        return scheduleDaily(DEFAULT_CRON);
    }

    public static Id scheduleDaily(String cronExpression) {
        List<CronTrigger> existing = [
            SELECT Id FROM CronTrigger
            WHERE CronJobDetail.Name = :JOB_NAME AND State IN ('WAITING', 'ACQUIRED', 'EXECUTING', 'PAUSED', 'BLOCKED')
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        return System.schedule(JOB_NAME, String.isBlank(cronExpression) ? DEFAULT_CRON : cronExpression,
            new QuarterReportScheduler());
    }
}