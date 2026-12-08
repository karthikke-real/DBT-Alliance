/*
 * Daily job that sends the Reviewer reminders (Assigned / Tentative / In-Progress).
 *
 *   Schedule once (runs every day at 07:00 org time) - safe to run again, it never creates a duplicate:
 *   DynamicReviewerReminderScheduler.scheduleDaily();
 *
 *   Another time of day (Salesforce cron: sec min hour day-of-month month day-of-week):
 *   DynamicReviewerReminderScheduler.scheduleDaily('0 30 8 * * ?');
 *
 * Each run starts DynamicReviewerReminderBatch, which sends every reminder that is due
 * (Reviewer_Reminder_Tracker__c.Next_Reminder_Date__c <= TODAY), so a missed run is caught up the next day.
 */
global class DynamicReviewerReminderScheduler implements Schedulable {

    global static final String JOB_NAME = 'Reviewer Reminder Daily';
    global static final String DEFAULT_CRON = '0 0 7 * * ?';

    global void execute(SchedulableContext sc) {
        System.debug( 'DynamicReviewerReminderScheduler started at: '+System.now());
        Id jobId = Database.executeBatch(new DynamicReviewerReminderBatch(),1);
        System.debug('DynamicReviewerReminderBatch Job Id: ' + jobId);
    }

    // Schedules the daily run at 07:00. Returns the scheduled job Id.
    global static Id scheduleDaily() {
        return scheduleDaily(DEFAULT_CRON);
    }

    // Schedules the daily run with the given cron expression. If the job is already scheduled
    // (waiting or running) nothing new is created and the existing job Id is returned, so it is
    // safe to call from a deployment script or the Developer Console more than once.
    global static Id scheduleDaily(String cronExpression) {
        List<CronTrigger> existing = [
            SELECT Id FROM CronTrigger
            WHERE CronJobDetail.Name = :JOB_NAME
            AND State IN ('WAITING', 'ACQUIRED', 'EXECUTING', 'PAUSED', 'BLOCKED')
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        return System.schedule(JOB_NAME, String.isBlank(cronExpression) ? DEFAULT_CRON : cronExpression,
            new DynamicReviewerReminderScheduler());
    }
}