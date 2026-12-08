/*
 * Daily job: for every accepted Maternity / Sickness Service Request whose leave "To" date has passed
 * and whose rejoin date has not been submitted, creates ONE Notification__c for the applicant.
 *
 *   Schedule once (daily 07:00 org time, safe to call again - no duplicate job is created):
 *   RejoinDateReminderBatch.scheduleDaily();
 *   RejoinDateReminderBatch.scheduleDaily('0 30 8 * * ?');   // another time
 *
 * Duplicates are prevented through Notification__c.Service_Request__c.
 */
global with sharing class RejoinDateReminderBatch implements Database.Batchable<SObject>, Schedulable {

    global static final String JOB_NAME = 'Rejoin Date Reminder Daily';
    global static final String DEFAULT_CRON = '0 0 7 * * ?';
    global static final String TITLE = 'Please submit your rejoin date';

    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Applicant__c, Request_Type__c, To__c
            FROM Service_Request__c
            WHERE Status__c = 'Accept'
              AND Request_Type__c IN ('Maternity', 'Sickness')
              AND To__c < TODAY
              AND Rejoin_Date_Submitted__c = false
              AND Applicant__c != null
        ]);
    }

    global void execute(Database.BatchableContext bc, List<Service_Request__c> scope) {
        Set<Id> srIds = new Set<Id>();
        for (Service_Request__c sr : scope) srIds.add(sr.Id);

        Set<Id> alreadyNotified = new Set<Id>();
        String title = TITLE;
        List<Notification__c> existing = [SELECT Service_Request__c FROM Notification__c
                                          WHERE Service_Request__c IN :srIds AND Title__c = :title];
        for (Notification__c n : existing) {
            alreadyNotified.add(n.Service_Request__c);
        }

        List<Notification__c> toInsert = new List<Notification__c>();
        for (Service_Request__c sr : scope) {
            if (alreadyNotified.contains(sr.Id)) continue;
            toInsert.add(new Notification__c(
                Title__c = TITLE,
                Description__c = 'Your leave for ' + sr.Request_Type__c + ' Service Request ended on '
                    + Datetime.newInstance(sr.To__c, Time.newInstance(0, 0, 0, 0)).format('dd/MM/yyyy')
                    + '. Please submit your rejoin date.',
                Expiry_Date__c = Date.today().addDays(50),
                Contact__c = sr.Applicant__c,
                Service_Request__c = sr.Id
            ));
        }
        if (!toInsert.isEmpty()) insert toInsert;
    }

    global void finish(Database.BatchableContext bc) {}

    global void execute(SchedulableContext sc) {
        Database.executeBatch(new RejoinDateReminderBatch(), 200);
    }

    global static Id scheduleDaily() {
        return scheduleDaily(DEFAULT_CRON);
    }

    global static Id scheduleDaily(String cron) {
        for (CronTrigger ct : [SELECT Id FROM CronTrigger
                               WHERE CronJobDetail.Name = :JOB_NAME AND State IN ('WAITING', 'ACQUIRED', 'EXECUTING', 'PAUSED')
                               LIMIT 1]) {
            return ct.Id;
        }
        return System.schedule(JOB_NAME, cron, new RejoinDateReminderBatch());
    }
}