global class DynamicReviewerReminderBatch implements Database.Batchable<SObject>, Database.AllowsCallouts {

    // Peer reviewers only get reminders while the related Proposal is in this status.
    // Every other reviewer type (Prelims / Ex-Grantee) is not affected by this rule.
    @TestVisible
    private static final String REQUIRED_PROPOSAL_STATUS = 'Peer Review';
    @TestVisible
    private static final String PEER_REVIEWER_TYPE = 'Peer';

    @TestVisible
    private static Boolean isReminderAllowed(String reviewerType, String proposalStatus) {
        if (reviewerType != PEER_REVIEWER_TYPE) {
            return true;
        }
        return proposalStatus == REQUIRED_PROPOSAL_STATUS;
    }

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
                Reviewer_Mapping__r.Reviewer__r.Id,
                Reviewer_Mapping__r.Reviewer__r.Title__c,
                Reviewer_Mapping__r.Reviewer__r.First_Name__c,
                Reviewer_Mapping__r.Reviewer__r.Last_Name__c,
                Reviewer_Mapping__r.Reviewer__r.Firebase_UID__c,
                Reviewer_Mapping__r.Reviewer_Type__c,
                Reviewer_Mapping__r.Scheme_Name__c,
                Reviewer_Mapping__r.Proposal__c,
                Reviewer_Mapping__r.Proposal__r.Proposal_Status__c,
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
        // Reviewers who are still Assigned / Tentative with no reminder left: the Grants Team is told.
        Set<Id> noResponseMappingIds = new Set<Id>();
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
                // "Invited but no response" reminders only make sense once the reviewer has actually
                // been invited, i.e. approved by the Grants Team. A tracker created before that rule
                // existed is closed here; a new one starts when the reviewer is approved.
                if (tracker.Reminder_Type__c == 'Assigned' && grantMemberStatus != 'Approved') {
                    tracker.Active__c = FALSE;
                    tracker.Next_Reminder_Date__c = null;
                    tracker.Last_Send_Status__c = 'Not Sent';
                    tracker.Last_Error__c = 'Reminder not sent because the reviewer has not been invited (Grant Member Status is not Approved).';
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
                        collectIfNoResponse(tracker, noResponseMappingIds);
                        continue;
                    }
                }
                // Peer reviewers: only send while the Proposal is in Peer Review. For any other Proposal
                // status nothing is sent and the tracker is left untouched (count and schedule
                // unchanged), so the reminders carry on by themselves once the Proposal is back in Peer
                // Review. A response from the reviewer (status change) still closes the tracker, because
                // that is checked above. Prelims (Ex-Grantee) reviewers are not subject to this rule.
                String proposalStatus = tracker.Reviewer_Mapping__r.Proposal__r == null
                    ? null : tracker.Reviewer_Mapping__r.Proposal__r.Proposal_Status__c;
                if (!isReminderAllowed(tracker.Reviewer_Mapping__r.Reviewer_Type__c, proposalStatus)) {
                    tracker.Last_Send_Status__c = 'Not Sent';
                    tracker.Last_Error__c = 'Reminder not sent because the Proposal status is "'
                        + (proposalStatus == null ? '' : proposalStatus) + '", not "' + REQUIRED_PROPOSAL_STATUS + '".';
                    trackersToUpdate.add(tracker);
                    continue;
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
                // "Invited, no response" (Assigned) and "Tentative" reminders both carry the proposal
                // details and the Accept / Tentative / Reject links.
                if (tracker.Reminder_Type__c == 'Assigned' || tracker.Reminder_Type__c == 'Tentative') {
                    mergeValues.putAll(invitationReminderValues(tracker));
                }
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
                            collectIfNoResponse(tracker, noResponseMappingIds);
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
        // After the trackers are saved: tell the Grants Team about reviewers with no reminder left.
        ReviewerReassignmentAlertJob.enqueue(noResponseMappingIds, ReviewerReassignmentAlertJob.REASON_NO_RESPONSE);
    }

    // The reminder sequence of an Assigned / Tentative reviewer has ended without a response, so there
    // is no next notification left. (The alert job itself re-checks the status, Peer Review, etc.)
    @TestVisible
    private static void collectIfNoResponse(Reviewer_Reminder_Tracker__c tracker, Set<Id> mappingIds) {
        if (tracker.Reviewer_Mapping__c != null
            && (tracker.Reminder_Type__c == 'Assigned' || tracker.Reminder_Type__c == 'Tentative')) {
            mappingIds.add(tracker.Reviewer_Mapping__c);
        }
    }

    // Extra merge values for the "invited, no response" reminder: proposal details plus the same
    // Accept / Tentative / Reject links as the original invitation (reviewer-action page).
    @TestVisible
    private static Map<String, String> invitationReminderValues(Reviewer_Reminder_Tracker__c tracker) {
        Reviewer_Mapping__c mapping = tracker.Reviewer_Mapping__r;
        Map<String, String> values = new Map<String, String>();
        if (mapping == null) {
            return values;
        }
        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String reactBaseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c))
            ? reactSiteLink.URL_Value__c.trim() : '';
        if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
            reactBaseUrl += '/';
        }
        Reviewer__c reviewer = mapping.Reviewer__r;
        String reviewerId = reviewer == null || reviewer.Id == null ? '' : String.valueOf(reviewer.Id);
        String firstName = reviewer == null || reviewer.First_Name__c == null ? '' : reviewer.First_Name__c;
        String lastName = reviewer == null || reviewer.Last_Name__c == null ? '' : reviewer.Last_Name__c;
        String title = reviewer == null || reviewer.Title__c == null ? '' : reviewer.Title__c;
        String email = reviewer == null || reviewer.Email_Address__c == null ? '' : reviewer.Email_Address__c;
        String reviewerType = mapping.Reviewer_Type__c == null ? '' : mapping.Reviewer_Type__c;
        String deadline = mapping.Deadline_Date__c == null ? '' : String.valueOf(mapping.Deadline_Date__c);

        // Where an Accept sends a not-yet-registered reviewer, same as the invitation email.
        String personalizedUrl;
        if (reviewer == null || String.isBlank(reviewer.Firebase_UID__c)) {
            personalizedUrl = reactBaseUrl + 'reviewer_register_verifyemail'
                + '?reviewerId=' + EncodingUtil.urlEncode(reviewerId, 'UTF-8')
                + '&title=' + EncodingUtil.urlEncode(title, 'UTF-8')
                + '&firstName=' + EncodingUtil.urlEncode(firstName, 'UTF-8')
                + '&lastName=' + EncodingUtil.urlEncode(lastName, 'UTF-8')
                + '&reviewerType=' + EncodingUtil.urlEncode(reviewerType, 'UTF-8')
                + '&deadlineDate=' + EncodingUtil.urlEncode(deadline, 'UTF-8')
                + '&email=' + EncodingUtil.urlEncode(email, 'UTF-8');
        } else {
            personalizedUrl = reactBaseUrl + 'login';
        }

        String actionBase = reactBaseUrl + 'reviewer-action'
            + '?proposalId=' + mapping.Proposal__c
            + '&reviewerId=' + reviewerId
            + '&reviewerMappingId=' + mapping.Id;

        values.put('SchemeName', mapping.Scheme_Name__c == null ? '' : mapping.Scheme_Name__c);
        values.put('InvitedOn', tracker.Start_Date__c == null ? '' : tracker.Start_Date__c.format());
        values.put('DeadlineDate', mapping.Deadline_Date__c == null ? '' : mapping.Deadline_Date__c.format());
        // Values for these three keys are inserted into href attributes, so they are passed
        // as *_HTML keys (SESService does not escape those) after one round of HTML escaping.
        values.put('AcceptedURL_HTML', (actionBase + '&actionType=Accepted&redirectUrl='
            + EncodingUtil.urlEncode(personalizedUrl, 'UTF-8')).escapeHtml4());
        values.put('TentativeURL_HTML', (actionBase + '&actionType=Tentative').escapeHtml4());
        values.put('RejectedURL_HTML', (actionBase + '&actionType=Rejected').escapeHtml4());
        return values;
    }

    global void finish(Database.BatchableContext bc) {

        System.debug(
            'DynamicReviewerReminderBatch completed.'
        );
    }
}