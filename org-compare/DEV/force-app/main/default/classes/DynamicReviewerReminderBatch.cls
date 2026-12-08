global class DynamicReviewerReminderBatch implements Database.Batchable<SObject>, Database.AllowsCallouts {
    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT
                Id,
                Name,
                Reviewer_Mapping__c,
                Reminder_Type__c,
                Status_Value__c,
                Configuration_Key__c,
                Start_Date__c,
                Deadline_Date__c,
                Reminder_Phase__c,
                Reminder_Count__c,
                Last_Reminder_Date__c,
                Next_Reminder_Date__c,
                Active__c,
                Completed__c,
                Completed_Date__c,
                Last_Email_Template__c,
                Last_Send_Status__c,
                Last_Error__c,
                Reviewer_Mapping__r.Status__c,
                Reviewer_Mapping__r.Grant_Member_Status__c,
                Reviewer_Mapping__r.Deadline_Date__c,
                Reviewer_Mapping__r.Proposal_Id__c,
                Reviewer_Mapping__r.Reviewer_Name__c,
                Reviewer_Mapping__r.Application_Stages__c ,
                Reviewer_Mapping__r.Reviewer__r.Email_Address__c,
                Reviewer_Mapping__r.Proposal__r.Yearly_Scheme__r.Peer_Deadline_Date__c,
                Reviewer_Mapping__r.Proposal__r.Yearly_Scheme__r.Prelim_Deadline_Date__c
            FROM Reviewer_Reminder_Tracker__c
            WHERE Active__c = TRUE
            AND Completed__c = FALSE
            AND ((Reminder_Type__c = 'In-Progress' AND Reminder_Count__c = 0 AND Start_Date__c <= TODAY)
            OR (Reminder_Type__c = 'In-Progress' AND Reminder_Count__c > 0 AND Next_Reminder_Date__c <= TODAY)
            OR(Reminder_Type__c != 'In-Progress' AND Next_Reminder_Date__c <= TODAY))
        ]);
    }

    global void execute( Database.BatchableContext bc, List<Reviewer_Reminder_Tracker__c> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        Set<String> configurationKeys = new Set<String>();
        for (Reviewer_Reminder_Tracker__c tracker : scope) {
            if (!String.isBlank(tracker.Configuration_Key__c)) {
                configurationKeys.add(tracker.Configuration_Key__c);
            }
        }
        if (configurationKeys.isEmpty()) {
            return;
        }
        Map<String, Reminder__mdt> configByDeveloperName = new Map<String, Reminder__mdt>();
        for (Reminder__mdt config : [
            SELECT
                DeveloperName,
                Active__c,
                ObjectName__c,
                FieldValue__c,
                EmailTemplate__c,
                FirstReminderGap__c,
                RegularReminderDaysGap__c,
                ReminderCount__c
            FROM Reminder__mdt
            WHERE Active__c = TRUE
            AND ObjectName__c = 'Reviewer_Mapping__c'
            AND DeveloperName IN :configurationKeys
        ]) {
            configByDeveloperName.put(config.DeveloperName,config);
        }
        List<Reviewer_Reminder_Tracker__c> trackersToUpdate = new List<Reviewer_Reminder_Tracker__c>();
        for (Reviewer_Reminder_Tracker__c tracker : scope) {
            try {
                if ( tracker.Reviewer_Mapping__c == null || tracker.Reviewer_Mapping__r == null) {
                    tracker.Active__c = FALSE;
                    tracker.Last_Send_Status__c = 'Failed';
                    tracker.Last_Error__c ='Reviewer Mapping is missing.';
                    trackersToUpdate.add(tracker);
                    continue;
                }
                String currentStatus = tracker.Reviewer_Mapping__r.Status__c;
                String grantMemberStatus = tracker.Reviewer_Mapping__r.Grant_Member_Status__c;
                if (grantMemberStatus == 'Rejected') {
                    tracker.Active__c = FALSE;
                    tracker.Completed__c = TRUE;
                    tracker.Completed_Date__c = System.today();
                    tracker.Next_Reminder_Date__c = null;
                    tracker.Last_Send_Status__c = 'Success';
                    tracker.Last_Error__c = 'Reminder stopped because Grant Member Status is Rejected.';
                    trackersToUpdate.add(tracker);
                    continue;
                }
                if (currentStatus == 'Submitted') {
                    tracker.Active__c = FALSE;
                    tracker.Completed__c = TRUE;
                    tracker.Completed_Date__c = System.today();
                    tracker.Next_Reminder_Date__c = null;
                    tracker.Last_Send_Status__c = 'Success';
                    tracker.Last_Error__c = 'Reminder stopped because review is Submitted.';
                    trackersToUpdate.add(tracker);
                    continue;
                }
                if(currentStatus != tracker.Status_Value__c) {
                    tracker.Active__c = FALSE;
                    tracker.Completed__c = TRUE;
                    tracker.Completed_Date__c = System.today();
                    tracker.Next_Reminder_Date__c = null;
                    tracker.Last_Send_Status__c = 'Success';
                    tracker.Last_Error__c = 'Tracker status is ' + tracker.Status_Value__c + ' but Reviewer Mapping status is ' + currentStatus + '. Reminder stopped.';
                    trackersToUpdate.add(tracker);
                    continue;
                }
                Reminder__mdt config = configByDeveloperName.get(tracker.Configuration_Key__c);
                if (config == null) {
                    tracker.Active__c = FALSE;
                    tracker.Completed__c = TRUE;
                    tracker.Completed_Date__c = System.today();
                    tracker.Next_Reminder_Date__c = null;
                    tracker.Last_Send_Status__c = 'Failed';
                    tracker.Last_Error__c = 'No active Reminder__mdt configuration found for ' + tracker.Configuration_Key__c;
                    trackersToUpdate.add(tracker);
                    continue;
                }
                Integer currentReminderCount = 0;
                if (tracker.Reminder_Count__c != null) {
                    currentReminderCount = Integer.valueOf(String.valueOf(tracker.Reminder_Count__c));
                }
                Boolean unlimitedReminders = tracker.Reminder_Type__c == 'In-Progress';
                if (!unlimitedReminders && config.ReminderCount__c != null) {
                    Integer maxReminderCount = Integer.valueOf(String.valueOf(config.ReminderCount__c));
                    if (currentReminderCount >= maxReminderCount) {
                        tracker.Active__c = FALSE;
                        tracker.Completed__c = TRUE;
                        tracker.Completed_Date__c = System.today();
                        tracker.Next_Reminder_Date__c = null;
                        tracker.Last_Send_Status__c = 'Success';
                        trackersToUpdate.add(tracker);
                        continue;
                    }
                }
                String reviewerEmail = tracker.Reviewer_Mapping__r.Reviewer__r.Email_Address__c;
                if (String.isBlank(reviewerEmail)) {
                    tracker.Last_Send_Status__c ='Failed';
                    tracker.Last_Error__c = 'Reviewer email address is blank.';
                    trackersToUpdate.add(tracker);
                    continue;
                }
                Integer reminderNumber = currentReminderCount + 1;
                Map<String, String> mergeValues = new Map<String, String>();
                String reviewerName = '';
                if (tracker.Reviewer_Mapping__r.Reviewer_Name__c != null){
                    reviewerName = tracker.Reviewer_Mapping__r.Reviewer_Name__c;
                }

                String proposalId = '';

                if (tracker.Reviewer_Mapping__r.Proposal_Id__c != null) {
                    proposalId = String.valueOf(tracker.Reviewer_Mapping__r.Proposal_Id__c);
                }
                mergeValues.put('Reviewer_Name',reviewerName);
                mergeValues.put('ProposalId',proposalId);
                mergeValues.put('ReminderCount',String.valueOf(reminderNumber));
                mergeValues.put('CurrentResponse',currentStatus);
                if (String.isBlank(config.EmailTemplate__c)) {
                    tracker.Last_Send_Status__c ='Failed';
                    tracker.Last_Error__c = 'EmailTemplate__c is blank in Reminder__mdt '+ config.DeveloperName;
                    trackersToUpdate.add(tracker);
                    continue;
                }
                HttpResponse response = SESService.sendEmail(reviewerEmail,config.EmailTemplate__c,mergeValues);
                Integer statusCode = response == null ? 0 : response.getStatusCode();
                if ( response != null && statusCode >= 200 && statusCode < 300) {
                    tracker.Reminder_Count__c = reminderNumber;
                    tracker.Last_Reminder_Date__c = System.today();
                    tracker.Last_Email_Template__c = config.EmailTemplate__c;
                    tracker.Last_Send_Status__c = 'Success';
                    tracker.Last_Error__c = null;
                    if (tracker.Reminder_Type__c == 'In-Progress') {

                    Date deadlineDate = tracker.Deadline_Date__c;
                
                    System.debug(
                        '========== IN-PROGRESS REMINDER SCHEDULING =========='
                    );
                    System.debug(
                        'Reminder Number: ' + reminderNumber
                    );
                    System.debug(
                        'Deadline Date: ' + deadlineDate
                    );
                    System.debug(
                        'Today: ' + System.today()
                    );
                
                    if (deadlineDate == null) {
                
                        tracker.Active__c = FALSE;
                        tracker.Completed__c = TRUE;
                        tracker.Completed_Date__c = System.today();
                        tracker.Next_Reminder_Date__c = null;
                        tracker.Last_Send_Status__c = 'Failed';
                        tracker.Last_Error__c =
                            'Deadline_Date__c is missing on reminder tracker.';
                
                        System.debug(
                            'ERROR: Deadline_Date__c is null.'
                        );
                
                    } else {
                
                        // ====================================================
                        // Calculate reminder dates
                        // ====================================================
                
                        Integer firstReminderGap = 5;
                
                        if (config.FirstReminderGap__c != null) {
                            firstReminderGap =
                                Integer.valueOf(
                                    String.valueOf(
                                        config.FirstReminderGap__c
                                    )
                                );
                        }
                
                        Integer regularGap = 2;
                
                        if (config.RegularReminderDaysGap__c != null) {
                            regularGap =
                                Integer.valueOf(
                                    String.valueOf(
                                        config.RegularReminderDaysGap__c
                                    )
                                );
                        }
                
                        // 1st reminder = 5 days before deadline
                        Date firstReminderDate =
                            deadlineDate.addDays(-firstReminderGap);
                
                        // 2nd reminder = 2 days before deadline
                        Date secondReminderDate =
                            deadlineDate.addDays(-2);
                
                        System.debug(
                            'First Reminder Date (Deadline - ' +
                            firstReminderGap +
                            '): ' +
                            firstReminderDate
                        );
                
                        System.debug(
                            'Second Reminder Date (Deadline - 2): ' +
                            secondReminderDate
                        );
                
                        System.debug(
                            'Third Reminder Date (Deadline): ' +
                            deadlineDate
                        );
                
                        System.debug(
                            'Regular Reminder Gap: ' +
                            regularGap
                        );
                
                        // ====================================================
                        // REMINDER #1
                        // 5 DAYS BEFORE DEADLINE
                        // ====================================================
                
                        if (reminderNumber == 1) {
                
                            tracker.Reminder_Phase__c =
                                System.today() < deadlineDate
                                ? 'Pre Deadline'
                                : 'Post Deadline';
                
                            tracker.Next_Reminder_Date__c =
                                secondReminderDate;
                
                            System.debug(
                                'Reminder #1 sent successfully.'
                            );
                
                            System.debug(
                                'Next Reminder = Reminder #2 date: ' +
                                secondReminderDate
                            );
                        }
                
                        // ====================================================
                        // REMINDER #2
                        // 2 DAYS BEFORE DEADLINE
                        // ====================================================
                
                        else if (reminderNumber == 2) {
                
                            tracker.Reminder_Phase__c =
                                System.today() < deadlineDate
                                ? 'Pre Deadline'
                                : 'Post Deadline';
                
                            tracker.Next_Reminder_Date__c =
                                deadlineDate;
                
                            System.debug(
                                'Reminder #2 sent successfully.'
                            );
                
                            System.debug(
                                'Next Reminder = Deadline date: ' +
                                deadlineDate
                            );
                        }
                
                        // ====================================================
                        // REMINDER #3
                        // ON DEADLINE
                        // ====================================================
                
                        else if (reminderNumber == 3) {
                
                            tracker.Reminder_Phase__c =
                                'Post Deadline';
                
                            tracker.Next_Reminder_Date__c =
                                System.today().addDays(regularGap);
                
                            System.debug(
                                'Reminder #3 sent successfully on deadline.'
                            );
                
                            System.debug(
                                'Next Reminder = ' +
                                tracker.Next_Reminder_Date__c +
                                ' (' + regularGap + ' days later)'
                            );
                        }
                
                        // ====================================================
                        // REMINDER #4+
                        // EVERY 2 DAYS
                        // ====================================================
                
                        else {
                
                            tracker.Reminder_Phase__c =
                                'Post Deadline';
                
                            tracker.Next_Reminder_Date__c =
                                System.today().addDays(regularGap);
                
                            System.debug(
                                'Reminder #' +
                                reminderNumber +
                                ' sent successfully.'
                            );
                
                            System.debug(
                                'Next Reminder = ' +
                                tracker.Next_Reminder_Date__c +
                                ' (' + regularGap + ' days later)'
                            );
                        }
                    }
                }
                    else {
                        Integer maxReminderCount = 3;
                        if (config.ReminderCount__c != null) {
                            maxReminderCount = Integer.valueOf(String.valueOf(config.ReminderCount__c));
                        }
                        if (reminderNumber >= maxReminderCount) {
                            tracker.Completed__c = TRUE;
                            tracker.Active__c = FALSE;
                            tracker.Completed_Date__c = System.today();
                            tracker.Next_Reminder_Date__c = null;
                        }
                        else {
                            Integer regularGap = 0;
                            if (config.RegularReminderDaysGap__c!= null){
                                regularGap = Integer.valueOf(String.valueOf(config.RegularReminderDaysGap__c));
                            }
                            tracker.Next_Reminder_Date__c = System.today().addDays(regularGap);
                        }
                    }
                }
                else {
                    tracker.Last_Send_Status__c = 'Failed';
                    if (response != null) {
                        tracker.Last_Error__c ='SES failed. HTTP Status: ' + statusCode + '. Response: '+ response.getBody();
                    }
                    else {
                        tracker.Last_Error__c = 'SES returned a null response.';
                    }
                }
                trackersToUpdate.add(tracker);
            }
            catch (Exception e) {
                tracker.Last_Send_Status__c = 'Failed';
                tracker.Last_Error__c = e.getTypeName() + ': ' + e.getMessage();
                trackersToUpdate.add(tracker);
            }
        }
        if (!trackersToUpdate.isEmpty()) {
            update trackersToUpdate;
        }
    }
    global void finish(Database.BatchableContext bc) {

        System.debug(
            'DynamicReviewerReminderBatch completed.'
        );
    }
}