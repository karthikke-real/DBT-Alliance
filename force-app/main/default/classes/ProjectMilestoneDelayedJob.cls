/*
 * Daily job: marks overdue project milestones as delayed (Project_Milestone__c.Milestone_Delayed__c).
 *
 *   Schedule once (runs every day at 00:30) - safe to run again, it never creates a duplicate:
 *   ProjectMilestoneDelayedJob.scheduleDaily();
 *   Run once right now:
 *   Database.executeBatch(new ProjectMilestoneDelayedJob());
 *
 * A milestone is marked when its End Date is before today, its Project Milestone Status is 'Active'
 * and its Status is not 'Completed' (a blank Status counts as not completed). Milestones already
 * marked are not selected, so they are never updated again.
 */
public without sharing class ProjectMilestoneDelayedJob implements Schedulable, Database.Batchable<SObject> {

    public static final String JOB_NAME = 'Project Milestone Delayed Daily';
    public static final String DEFAULT_CRON = '0 30 0 * * ?';

    public void execute(SchedulableContext context) {
        Database.executeBatch(new ProjectMilestoneDelayedJob());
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
            new ProjectMilestoneDelayedJob());
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        return Database.getQueryLocator([
            SELECT Id
            FROM Project_Milestone__c
            WHERE End_Date__c < TODAY
            AND Project_Milestone_Status__c = 'Active'
            AND Status__c != 'Completed'
            AND Milestone_Delayed__c = false
        ]);
    }

    public void execute(Database.BatchableContext context, List<Project_Milestone__c> scope) {
        for (Project_Milestone__c milestone : scope) {
            milestone.Milestone_Delayed__c = true;
        }
        // One record that cannot be saved (for example a validation rule) must not stop the others.
        for (Database.SaveResult result : Database.update(scope, false)) {
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Milestone not marked as delayed: ' + result.getId() + ' ' + result.getErrors());
            }
        }
    }

    public void finish(Database.BatchableContext context) {
    }
}