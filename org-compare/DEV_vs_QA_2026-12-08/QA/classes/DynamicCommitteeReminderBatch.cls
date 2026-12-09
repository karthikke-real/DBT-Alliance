global class DynamicCommitteeReminderBatch implements Database.Batchable<SObject>, Database.AllowsCallouts {
    private static final String REMINDER_TYPE = 'Committee Master';
    private static final String CONFIGURATION_KEY = 'CommiteeMasterReminder';
    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([SELECT Id, Name, Proposal_Committee__c, Proposal_Committee__r.Name, Proposal_Committee__r.Committee_Reviewer__c,
                                         Proposal_Committee__r.Committee_Member__r.Committee_Master__r.Title__c,
                                         Proposal_Committee__r.Proposal_Id__c,
                                         Proposal_Committee__r.Committee_Member__r.Committee_Master__r.First_Name__c,
                                         Proposal_Committee__r.Committee_Member__r.Committee_Master__r.Last_Name__c,
                                         Proposal_Committee__r.Committee_Member__r.Committee_Master__r.Email__c, Reminder_Type__c,
                                         Configuration_Key__c, Reminder_Count__c, Last_Reminder_Date__c, Next_Reminder_Date__c,
                                         Active__c, Completed__c, Completed_Date__c, Last_Email_Template__c, Last_Send_Status__c, Last_Error__c
            FROM Reviewer_Reminder_Tracker__c WHERE Active__c = TRUE AND Completed__c = FALSE AND Reminder_Type__c = :REMINDER_TYPE AND Proposal_Committee__c != NULL AND Next_Reminder_Date__c <= 2026-10-16
            AND Configuration_Key__c = :CONFIGURATION_KEY]);
    }
    global void execute(Database.BatchableContext bc,List<SObject> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        List<Reviewer_Reminder_Tracker__c> trackers = new List<Reviewer_Reminder_Tracker__c>();
        for (SObject record : scope) {
            trackers.add((Reviewer_Reminder_Tracker__c) record);
        }
        Reminder__mdt config = Reminder__mdt.getInstance(CONFIGURATION_KEY);
        List<Reviewer_Reminder_Tracker__c> trackersToUpdate = new List<Reviewer_Reminder_Tracker__c>();
        for (Reviewer_Reminder_Tracker__c tracker : trackers) {
            try {
                processReminder(tracker, config);
            } catch (Exception e) {
                tracker.Last_Send_Status__c = 'Failed';
                tracker.Last_Error__c = e.getTypeName() + ': ' + e.getMessage();
            }
            trackersToUpdate.add(tracker);
        }
        if (!trackersToUpdate.isEmpty()) {
            Database.SaveResult[] results = Database.update(trackersToUpdate, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (!results[i].isSuccess()) {
                    for (Database.Error err : results[i].getErrors()) {
                        System.debug(LoggingLevel.ERROR,'Failed to update Committee Reminder Tracker ' +trackersToUpdate[i].Id + ': ' +err.getMessage());
                    }
                }
            }
        }
    }
    private void processReminder(Reviewer_Reminder_Tracker__c tracker,Reminder__mdt config) {
        if (config == null || config.Active__c != true) {
            stopReminder(tracker,'No active CommitteeMasterReminder metadata configuration.','Failed');
            return;
        }
        if (tracker.Proposal_Committee__c == null || tracker.Proposal_Committee__r == null) {
            stopReminder(tracker,'Proposal Committee lookup is missing.','Failed');
            return;
        }
        if (tracker.Proposal_Committee__r.Committee_Reviewer__c != true) {
            stopReminder(tracker,'Committee Reviewer is no longer enabled.','Success');
            return;
        }
        String recipientEmail;
        if (tracker.Proposal_Committee__r.Committee_Member__r != null &&
            tracker.Proposal_Committee__r.Committee_Member__r.Committee_Master__r != null) {
            recipientEmail = tracker.Proposal_Committee__r.Committee_Member__r.Committee_Master__r.Email__c;
        }
        if (String.isBlank(recipientEmail)) {
            tracker.Last_Send_Status__c = 'Failed';
            tracker.Last_Error__c = 'Committee Master email address is blank.';
            return;
        }
        if (String.isBlank(config.EmailTemplate__c)) {
            tracker.Last_Send_Status__c = 'Failed';
            tracker.Last_Error__c = 'EmailTemplate__c is blank in ' + CONFIGURATION_KEY;
            return;
        }
        Integer currentCount = tracker.Reminder_Count__c == null ? 0 : tracker.Reminder_Count__c.intValue();
        // Metadata ReminderCount = 2 means two follow-up reminders.
        // The initial email is already counted as 1.
        Integer followUpReminderLimit = config.ReminderCount__c == null ? 2 : config.ReminderCount__c.intValue();
        Integer totalEmailLimit = followUpReminderLimit + 1;
        // Complete the process if the total email limit is reached.
        if (currentCount >= totalEmailLimit) {
            stopReminder(tracker, null, 'Success');
            return;
        }
        Integer nextEmailNumber = currentCount + 1;
        String committeeReviewerName = '';
        if (tracker.Proposal_Committee__r.Committee_Member__r != null &&
            tracker.Proposal_Committee__r.Committee_Member__r.Committee_Master__r != null) {
        
            Committee_Master__c committeeMaster = tracker.Proposal_Committee__r.Committee_Member__r.Committee_Master__r;
        
            List<String> nameParts = new List<String>();
        
            if (String.isNotBlank(committeeMaster.Title__c)) {
                nameParts.add(committeeMaster.Title__c);
            }
            if (String.isNotBlank(committeeMaster.First_Name__c)) {
                nameParts.add(committeeMaster.First_Name__c);
            }
            if (String.isNotBlank(committeeMaster.Last_Name__c)) {
                nameParts.add(committeeMaster.Last_Name__c);
            }
        
            committeeReviewerName = String.join(nameParts, ' ');
        }
        
        Map<String, String> mergeValues = new Map<String, String>{
            'ProposalId' => tracker.Proposal_Committee__r.Name,
            'ReminderCount' => String.valueOf(nextEmailNumber - 1),
            'CommitteeReviewer' => committeeReviewerName
        };
        HttpResponse response = SESService.sendEmail(recipientEmail,config.EmailTemplate__c,mergeValues);
        Integer statusCode = response == null ? 0 : response.getStatusCode();
        if (response == null || statusCode < 200 || statusCode >= 300) {
            tracker.Last_Send_Status__c = 'Failed';
            tracker.Last_Error__c = response == null ? 'SES returned a null response.' : 'SES failed. HTTP Status: ' + statusCode + '. Response: ' + response.getBody();
            // Do not increment the count after a failed send.
            // The same due reminder can be retried later.
            return;
        }
        tracker.Reminder_Count__c = nextEmailNumber;
        tracker.Last_Reminder_Date__c = System.today();
        tracker.Last_Email_Template__c = config.EmailTemplate__c;
        tracker.Last_Send_Status__c = 'Success';
        tracker.Last_Error__c = null;
        if (nextEmailNumber >= totalEmailLimit) {
            stopReminder(tracker, null, 'Success');
        } else {
            Integer gapDays = config.RegularReminderDaysGap__c == null ? 2 : config.RegularReminderDaysGap__c.intValue();
            tracker.Next_Reminder_Date__c = System.today().addDays(gapDays);
            tracker.Active__c = true;
            tracker.Completed__c = false;
            tracker.Completed_Date__c = null;
        }
    }
    private void stopReminder( Reviewer_Reminder_Tracker__c tracker,String message,String sendStatus) {
        tracker.Active__c = false;
        tracker.Completed__c = true;
        tracker.Completed_Date__c = System.today();
        tracker.Next_Reminder_Date__c = null;
        tracker.Last_Send_Status__c = sendStatus;
        tracker.Last_Error__c = message;
    }
    global void finish(Database.BatchableContext bc) {
        System.debug(
            'DynamicCommitteeReminderBatch completed.'
        );
    }
}