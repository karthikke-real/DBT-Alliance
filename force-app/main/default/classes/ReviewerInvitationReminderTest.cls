@IsTest
private class ReviewerInvitationReminderTest {

    private class SesMock implements HttpCalloutMock {
        Boolean expectCall;
        Integer calls = 0;
        String lastBody;
        SesMock(Boolean expectCall) { this.expectCall = expectCall; }
        public HttpResponse respond(HttpRequest request) {
            System.assert(expectCall, 'No reminder email should have been sent.');
            calls++;
            lastBody = request.getBody();
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static Reviewer_Mapping__c member(String status, String grantMemberStatus) {
        return new Reviewer_Mapping__c(Status__c = status, Grant_Member_Status__c = grantMemberStatus);
    }

    // The 'Assigned' (invited, no response) reminder only starts once the reviewer is approved/invited.
    @IsTest static void assignedReminderStartsOnlyWhenInvited() {
        // Created, not approved yet: not invited, so no tracker.
        System.assert(!NotificationHandler.shouldStartReminderTracker(member('Assigned', null), null, true));
        System.assert(!NotificationHandler.shouldStartReminderTracker(member('Assigned', 'Pending'), null, true));
        // Created already approved: invited right away.
        System.assert(NotificationHandler.shouldStartReminderTracker(member('Assigned', 'Approved'), null, true));
        // Becomes approved while Assigned: this is the invitation moment.
        System.assert(NotificationHandler.shouldStartReminderTracker(
            member('Assigned', 'Approved'), member('Assigned', 'Pending'), false));
        // Any other save of an already approved, already assigned record does not restart the clock.
        System.assert(!NotificationHandler.shouldStartReminderTracker(
            member('Assigned', 'Approved'), member('Assigned', 'Approved'), false));
        // Back to Assigned while approved (for example after a reset) restarts it.
        System.assert(NotificationHandler.shouldStartReminderTracker(
            member('Assigned', 'Approved'), member('Tentative', 'Approved'), false));
        // Unapproved records never start it, even if the status changed.
        System.assert(!NotificationHandler.shouldStartReminderTracker(
            member('Assigned', 'Pending'), member('Draft', 'Pending'), false));
    }

    // Other statuses keep the original rule: a tracker starts when the status is set or changes.
    @IsTest static void otherStatusesStillStartOnStatusChange() {
        System.assert(NotificationHandler.shouldStartReminderTracker(member('Tentative', null), null, true));
        System.assert(NotificationHandler.shouldStartReminderTracker(
            member('Tentative', null), member('Assigned', 'Approved'), false));
        System.assert(!NotificationHandler.shouldStartReminderTracker(
            member('Tentative', null), member('Tentative', null), false));
        System.assert(!NotificationHandler.shouldStartReminderTracker(member('Tentative', null), null, false));
        System.assert(!NotificationHandler.shouldStartReminderTracker(member(null, null), null, true));
        System.assert(!NotificationHandler.shouldStartReminderTracker(null, null, true));
    }

    private static Reviewer_Mapping__c createMapping(String grantMemberStatus) {
        return createMapping(grantMemberStatus, 'Peer', 'Peer Review');
    }

    private static Reviewer_Mapping__c createMapping(String grantMemberStatus, String reviewerType, String proposalStatus) {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = year.Id,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Catalytic_Collaborative_Grants_CCG').getRecordTypeId(),
            Project_Title__c = 'Reminder project',
            Proposal_Status__c = proposalStatus
        );
        insert proposal;
        Reviewer__c reviewer = new Reviewer__c(
            First_Name__c = 'Remind', Last_Name__c = 'Reviewer', Title__c = 'Dr.',
            Email_Address__c = 'remind.reviewer@example.invalid', Is_Active__c = true,
            Reviewer_Type__c = reviewerType
        );
        insert reviewer;
        Reviewer_Mapping__c mapping = new Reviewer_Mapping__c(
            Proposal__c = proposal.Id, Reviewer__c = reviewer.Id, Status__c = 'Assigned',
            Application_Stages__c = 'Full', Grant_Member_Status__c = grantMemberStatus
        );
        insert mapping;
        return mapping;
    }

    private static List<Reviewer_Reminder_Tracker__c> trackers(Id mappingId) {
        return [
            SELECT Id, Active__c, Completed__c, Reminder_Count__c, Next_Reminder_Date__c, Start_Date__c,
                   Last_Email_Template__c, Last_Send_Status__c, Last_Error__c, Configuration_Key__c, Reminder_Type__c
            FROM Reviewer_Reminder_Tracker__c WHERE Reviewer_Mapping__c = :mappingId
        ];
    }

    @IsTest static void noTrackerForAReviewerWhoWasNotInvited() {
        Reviewer_Mapping__c mapping = createMapping(null);
        System.assertEquals(0, trackers(mapping.Id).size());
    }

    @IsTest static void trackerStartsForAnInvitedReviewer() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        List<Reviewer_Reminder_Tracker__c> rows = trackers(mapping.Id);
        System.assertEquals(1, rows.size());
        System.assertEquals('Assigned', rows[0].Reminder_Type__c);
        System.assertEquals('AssignedReminder', rows[0].Configuration_Key__c);
        System.assertEquals(true, rows[0].Active__c);
        System.assertEquals(0, rows[0].Reminder_Count__c);
        System.assertEquals(System.today(), rows[0].Start_Date__c);
        Reminder__mdt config = Reminder__mdt.getInstance('AssignedReminder');
        System.assertEquals(System.today().addDays(Integer.valueOf(config.FirstReminderGap__c)), rows[0].Next_Reminder_Date__c);
    }

    private static void ensureTemplate(String developerName) {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = :developerName] == 0) {
            insert new EmailTemplate(
                Name = 'Reminder test fixture', DeveloperName = developerName,
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Reminder {{ReminderCount}} {{ProposalId}}',
                HtmlValue = '<p>{{Reviewer_Name}} {{ProposalId}} {{InvitedOn}}</p><a href="{{AcceptedURL_HTML}}">Accept</a>'
                    + '<a href="{{TentativeURL_HTML}}">Tentative</a><a href="{{RejectedURL_HTML}}">Reject</a>',
                Body = '{{Reviewer_Name}}'
            );
        }
    }

    @IsTest static void dueReminderIsSentAndRescheduledEveryRegularGap() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        Reminder__mdt config = Reminder__mdt.getInstance('AssignedReminder');
        ensureTemplate(config.EmailTemplate__c);
        Reviewer_Reminder_Tracker__c tracker = trackers(mapping.Id)[0];
        tracker.Next_Reminder_Date__c = System.today(); // due now
        update tracker;

        SesMock mock = new SesMock(true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c saved = trackers(mapping.Id)[0];
        System.assertEquals(1, mock.calls);
        System.assertEquals(1, saved.Reminder_Count__c);
        System.assertEquals('Success', saved.Last_Send_Status__c);
        System.assertEquals(config.EmailTemplate__c, saved.Last_Email_Template__c);
        System.assertEquals(System.today().addDays(Integer.valueOf(config.RegularReminderDaysGap__c)), saved.Next_Reminder_Date__c);
        System.assertEquals(true, saved.Active__c);
        // The Accept / Tentative / Reject links reach the reviewer, merged.
        System.assert(mock.lastBody.contains('reviewer-action?proposalId='), 'Action links must be merged.');
        System.assert(!mock.lastBody.contains('{{'), 'No placeholder may be left unmerged.');
    }

    @IsTest static void reminderStopsAfterTheConfiguredNumberOfReminders() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        Reminder__mdt config = Reminder__mdt.getInstance('AssignedReminder');
        ensureTemplate(config.EmailTemplate__c);
        Integer max = Integer.valueOf(config.ReminderCount__c);
        Reviewer_Reminder_Tracker__c tracker = trackers(mapping.Id)[0];
        tracker.Reminder_Count__c = max - 1; // the last allowed reminder is due now
        tracker.Next_Reminder_Date__c = System.today();
        update tracker;

        Test.setMock(HttpCalloutMock.class, new SesMock(true));
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c saved = trackers(mapping.Id)[0];
        System.assertEquals(max, saved.Reminder_Count__c);
        System.assertEquals(false, saved.Active__c);
        System.assertEquals(true, saved.Completed__c);
        System.assertEquals(null, saved.Next_Reminder_Date__c);
    }

    // ---- Reminders are only sent while the Proposal is in 'Peer Review' ----

    @IsTest static void peerReviewersOnlyGetRemindersInPeerReview() {
        System.assert(DynamicReviewerReminderBatch.isReminderAllowed('Peer', 'Peer Review'));
        System.assert(!DynamicReviewerReminderBatch.isReminderAllowed('Peer', 'Prelim Review'));
        System.assert(!DynamicReviewerReminderBatch.isReminderAllowed('Peer', 'Interview'));
        System.assert(!DynamicReviewerReminderBatch.isReminderAllowed('Peer', null));
    }

    // Prelims (Ex-Grantee) reviewers are not subject to the Peer Review rule.
    @IsTest static void prelimsReviewersAreNotAffectedByTheProposalStatus() {
        System.assert(DynamicReviewerReminderBatch.isReminderAllowed('Ex-Grantee', 'Prelim Review'));
        System.assert(DynamicReviewerReminderBatch.isReminderAllowed('Ex-Grantee', 'Peer Review'));
        System.assert(DynamicReviewerReminderBatch.isReminderAllowed('Ex-Grantee', null));
        System.assert(DynamicReviewerReminderBatch.isReminderAllowed(null, 'Interview'));
    }

    @IsTest static void exGranteeReminderIsStillSentInPrelimReview() {
        Reviewer_Mapping__c mapping = createMapping('Approved', 'Ex-Grantee', 'Prelim Review');
        Reminder__mdt config = Reminder__mdt.getInstance('AssignedReminder');
        ensureTemplate(config.EmailTemplate__c);
        Reviewer_Reminder_Tracker__c tracker = trackers(mapping.Id)[0];
        update new Reviewer_Reminder_Tracker__c(Id = tracker.Id, Next_Reminder_Date__c = System.today());

        SesMock mock = new SesMock(true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        System.assertEquals(1, mock.calls, 'Prelims reminders must not depend on the Peer Review status.');
        System.assertEquals(1, trackers(mapping.Id)[0].Reminder_Count__c);
    }

    private static void assertNoReminderOutsidePeerReview(String reviewerStatus, String proposalStatus) {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        if (reviewerStatus != 'Assigned') {
            update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = reviewerStatus);
        }
        Reviewer_Reminder_Tracker__c tracker = [
            SELECT Id FROM Reviewer_Reminder_Tracker__c
            WHERE Reviewer_Mapping__c = :mapping.Id AND Reminder_Type__c = :reviewerStatus AND Active__c = true
        ];
        update new Reviewer_Reminder_Tracker__c(Id = tracker.Id, Next_Reminder_Date__c = System.today());
        update new Proposal__c(Id = [SELECT Proposal__c FROM Reviewer_Mapping__c WHERE Id = :mapping.Id].Proposal__c,
            Proposal_Status__c = proposalStatus);

        Test.setMock(HttpCalloutMock.class, new SesMock(false));
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c saved = [
            SELECT Active__c, Completed__c, Reminder_Count__c, Last_Send_Status__c, Last_Error__c, Next_Reminder_Date__c
            FROM Reviewer_Reminder_Tracker__c WHERE Id = :tracker.Id
        ];
        System.assertEquals(0, saved.Reminder_Count__c, 'Nothing is counted when no mail is sent.');
        System.assertEquals(true, saved.Active__c, 'The tracker is kept so reminders resume in Peer Review.');
        System.assertEquals(System.today(), saved.Next_Reminder_Date__c);
        System.assertEquals('Not Sent', saved.Last_Send_Status__c);
        System.assert(saved.Last_Error__c.contains(proposalStatus));
    }

    @IsTest static void noInvitationReminderOutsidePeerReview() { assertNoReminderOutsidePeerReview('Assigned', 'Interview'); }
    @IsTest static void noTentativeReminderOutsidePeerReview() { assertNoReminderOutsidePeerReview('Tentative', 'Prelim Review'); }

    @IsTest static void dueReminderIsSentWhileTheProposalIsInPeerReview() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        Reminder__mdt config = Reminder__mdt.getInstance('AssignedReminder');
        ensureTemplate(config.EmailTemplate__c);
        Reviewer_Reminder_Tracker__c tracker = trackers(mapping.Id)[0];
        update new Reviewer_Reminder_Tracker__c(Id = tracker.Id, Next_Reminder_Date__c = System.today());
        // Proposal is in Peer Review (set by the fixture), so the due reminder goes out.
        SesMock mock = new SesMock(true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();
        System.assertEquals(1, mock.calls);
        System.assertEquals(1, trackers(mapping.Id)[0].Reminder_Count__c);
    }

    @IsTest static void noReminderForAReviewerWhoWasNeverInvited() {
        Reviewer_Mapping__c mapping = createMapping(null);
        Reviewer_Reminder_Tracker__c stale = new Reviewer_Reminder_Tracker__c(
            Reviewer_Mapping__c = mapping.Id, Reminder_Type__c = 'Assigned', Status_Value__c = 'Assigned',
            Configuration_Key__c = 'AssignedReminder', Start_Date__c = System.today().addDays(-3),
            Next_Reminder_Date__c = System.today(), Reminder_Count__c = 0, Active__c = true,
            Completed__c = false, Last_Send_Status__c = 'Not Sent'
        );
        insert stale;

        Test.setMock(HttpCalloutMock.class, new SesMock(false));
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c saved = trackers(mapping.Id)[0];
        System.assertEquals(false, saved.Active__c);
        System.assertEquals(0, saved.Reminder_Count__c);
        System.assert(saved.Last_Error__c.contains('not been invited'));
    }

    // ---- Tentative: first reminder N days after the response, then every M days, K times in total ----

    private static Reviewer_Reminder_Tracker__c tentativeTracker(Id mappingId) {
        return [
            SELECT Id, Active__c, Completed__c, Reminder_Count__c, Next_Reminder_Date__c, Start_Date__c,
                   Last_Email_Template__c, Last_Send_Status__c, Configuration_Key__c
            FROM Reviewer_Reminder_Tracker__c
            WHERE Reviewer_Mapping__c = :mappingId AND Reminder_Type__c = 'Tentative' AND Active__c = true
        ];
    }

    @IsTest static void tentativeResponseStartsTheTentativeReminder() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = 'Tentative');

        Reminder__mdt config = Reminder__mdt.getInstance('TentativeReminder');
        Reviewer_Reminder_Tracker__c tracker = tentativeTracker(mapping.Id);
        System.assertEquals('TentativeReminder', tracker.Configuration_Key__c);
        System.assertEquals(0, tracker.Reminder_Count__c);
        System.assertEquals(System.today().addDays(Integer.valueOf(config.FirstReminderGap__c)), tracker.Next_Reminder_Date__c);
        // The earlier "no response" reminder no longer applies.
        System.assertEquals(0, [
            SELECT count() FROM Reviewer_Reminder_Tracker__c
            WHERE Reviewer_Mapping__c = :mapping.Id AND Reminder_Type__c = 'Assigned' AND Active__c = true
        ]);
    }

    @IsTest static void tentativeReminderIsSentAndRescheduledEveryRegularGap() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = 'Tentative');
        Reminder__mdt config = Reminder__mdt.getInstance('TentativeReminder');
        ensureTemplate(config.EmailTemplate__c);
        Reviewer_Reminder_Tracker__c tracker = tentativeTracker(mapping.Id);
        tracker.Next_Reminder_Date__c = System.today(); // due now
        update tracker;

        SesMock mock = new SesMock(true);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c saved = tentativeTracker(mapping.Id);
        System.assertEquals(1, mock.calls);
        System.assertEquals(1, saved.Reminder_Count__c);
        System.assertEquals('Success', saved.Last_Send_Status__c);
        System.assertEquals(config.EmailTemplate__c, saved.Last_Email_Template__c);
        System.assertEquals(System.today().addDays(Integer.valueOf(config.RegularReminderDaysGap__c)), saved.Next_Reminder_Date__c);
        System.assert(mock.lastBody.contains('reviewer-action?proposalId='), 'Accept / Reject links must be merged.');
    }

    @IsTest static void tentativeReminderStopsAfterTheConfiguredNumberOfReminders() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = 'Tentative');
        Reminder__mdt config = Reminder__mdt.getInstance('TentativeReminder');
        ensureTemplate(config.EmailTemplate__c);
        Integer max = Integer.valueOf(config.ReminderCount__c);
        Reviewer_Reminder_Tracker__c tracker = tentativeTracker(mapping.Id);
        tracker.Reminder_Count__c = max - 1; // the last allowed reminder is due now
        tracker.Next_Reminder_Date__c = System.today();
        update tracker;

        Test.setMock(HttpCalloutMock.class, new SesMock(true));
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c saved = [
            SELECT Active__c, Completed__c, Reminder_Count__c, Next_Reminder_Date__c
            FROM Reviewer_Reminder_Tracker__c WHERE Id = :tracker.Id
        ];
        System.assertEquals(max, saved.Reminder_Count__c);
        System.assertEquals(false, saved.Active__c);
        System.assertEquals(true, saved.Completed__c);
        System.assertEquals(null, saved.Next_Reminder_Date__c);
    }

    private static void assertTentativeReminderStopsAfter(String finalStatus) {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = 'Tentative');
        Reviewer_Reminder_Tracker__c tracker = tentativeTracker(mapping.Id);
        tracker.Next_Reminder_Date__c = System.today();
        update tracker;
        update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = finalStatus);

        // Declining sends the existing "thank you for your response" email, so one SES call is
        // expected then. Either way the tracker itself must not send a reminder.
        Test.setMock(HttpCalloutMock.class, new SesMock(finalStatus == 'Rejected'));
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c saved = [
            SELECT Active__c, Reminder_Count__c, Last_Email_Template__c FROM Reviewer_Reminder_Tracker__c WHERE Id = :tracker.Id
        ];
        System.assertEquals(false, saved.Active__c, 'No reminder after ' + finalStatus);
        System.assertEquals(0, saved.Reminder_Count__c);
        System.assertEquals(null, saved.Last_Email_Template__c);
    }

    @IsTest static void tentativeReminderStopsWhenTheReviewerAccepts() { assertTentativeReminderStopsAfter('Accepted'); }
    @IsTest static void tentativeReminderStopsWhenTheReviewerDeclines() { assertTentativeReminderStopsAfter('Rejected'); }

    @IsTest static void reminderStopsOnceTheReviewerResponds() {
        Reviewer_Mapping__c mapping = createMapping('Approved');
        Reviewer_Reminder_Tracker__c tracker = trackers(mapping.Id)[0];
        tracker.Next_Reminder_Date__c = System.today();
        update tracker;
        update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = 'Tentative');

        Test.setMock(HttpCalloutMock.class, new SesMock(false));
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();

        Reviewer_Reminder_Tracker__c assigned = [
            SELECT Active__c, Completed__c, Reminder_Count__c FROM Reviewer_Reminder_Tracker__c
            WHERE Id = :tracker.Id
        ];
        System.assertEquals(false, assigned.Active__c);
        System.assertEquals(0, assigned.Reminder_Count__c);
    }
}