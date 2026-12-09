@IsTest
private class ReviewerReassignmentAlertTest {

    // The Grants Team gets a bell notification only. The mock records any email that looks like the
    // old Grants Team reassignment email so a test can prove none is sent.
    private class SesMock implements HttpCalloutMock {
        Integer grantsTeamEmails = 0;
        public HttpResponse respond(HttpRequest request) {
            if (request.getBody().contains('reassign a Peer reviewer')) {
                grantsTeamEmails++;
            }
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplate(String developerName, String subject) {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = :developerName] == 0) {
            insert new EmailTemplate(
                Name = 'Reassignment test fixture ' + developerName, DeveloperName = developerName,
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = subject,
                HtmlValue = '<p>{{Reviewer_Name}} {{ProposalId}} {{InvitedOn}}</p><a href="{{AcceptedURL_HTML}}">Accept</a>',
                Body = 'Test'
            );
        }
    }

    // Templates used by the flows that run alongside the alert (the reviewer's decline reply and the reminders).
    private static void ensureTemplates() {
        ensureTemplate('Rejected_Email', 'Response received {{ProposalId}}');
        ensureTemplate(Reminder__mdt.getInstance('AssignedReminder').EmailTemplate__c, 'Reminder {{ReminderCount}} {{ProposalId}}');
        ensureTemplate(Reminder__mdt.getInstance('TentativeReminder').EmailTemplate__c, 'Reminder {{ReminderCount}} {{ProposalId}}');
    }

    private static Proposal__c createProposal(String proposalStatus, Decimal required) {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture', Full_Reviewers_Required__c = required);
        insert year;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = year.Id,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Catalytic_Collaborative_Grants_CCG').getRecordTypeId(),
            Project_Title__c = 'Reassignment project', Proposal_Status__c = proposalStatus
        );
        insert proposal;
        // The running user is the proposal's Grants Team member.
        Grants_Team_Members__c teamMember = new Grants_Team_Members__c(User__c = UserInfo.getUserId(), Yearly_Scheme__c = year.Id);
        insert teamMember;
        insert new Grants_Team_Response__c(Proposal__c = proposal.Id, Grants_Team_Members__c = teamMember.Id);
        return proposal;
    }

    private static Integer serial = 0;

    private static Reviewer_Mapping__c createMapping(Proposal__c proposal, String reviewerType, String status, String grantMemberStatus) {
        serial++;
        Reviewer__c reviewer = new Reviewer__c(
            First_Name__c = 'Reassign' + serial, Last_Name__c = 'Reviewer', Title__c = 'Dr.',
            Email_Address__c = 'reassign' + serial + '@example.invalid', Is_Active__c = true, Reviewer_Type__c = reviewerType
        );
        insert reviewer;
        Reviewer_Mapping__c mapping = new Reviewer_Mapping__c(
            Proposal__c = proposal.Id, Reviewer__c = reviewer.Id, Status__c = status,
            Application_Stages__c = 'Full', Grant_Member_Status__c = grantMemberStatus
        );
        insert mapping;
        return mapping;
    }

    private static Reviewer_Mapping__c reload(Id mappingId) {
        return [SELECT Id, Reassignment_Alert_Sent_At__c, Reassignment_Alert_Reason__c FROM Reviewer_Mapping__c WHERE Id = :mappingId];
    }

    private static Boolean alerted(Id mappingId) {
        return reload(mappingId).Reassignment_Alert_Sent_At__c != null;
    }

    // The reviewer declines: the mapping Status changes to Rejected and the trigger does the rest.
    private static SesMock decline(Id mappingId) {
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        update new Reviewer_Mapping__c(Id = mappingId, Status__c = 'Rejected');
        Test.stopTest();
        return mock;
    }

    // The last reminder has gone out without a response: the alert job is run for that mapping.
    private static SesMock noResponse(Id mappingId) {
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        new ReviewerReassignmentAlertJob(new Set<Id>{mappingId}, ReviewerReassignmentAlertJob.REASON_NO_RESPONSE).execute(null);
        Test.stopTest();
        return mock;
    }

    @IsTest static void requiredReviewsDefaultsToThree() {
        System.assertEquals(3, ReviewerReassignmentAlertJob.requiredReviews(new Reviewer_Mapping__c()));
    }

    // ---- Declined ----

    @IsTest static void declinedPeerReviewerNotifiesTheGrantsTeamWithoutAnEmail() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Assigned', 'Approved');

        SesMock mock = decline(mapping.Id);
        System.assertEquals(true, alerted(mapping.Id));
        System.assertEquals('Declined', reload(mapping.Id).Reassignment_Alert_Reason__c);
        System.assertEquals(0, mock.grantsTeamEmails, 'The Grants Team gets a notification only, no email.');
    }

    @IsTest static void noAlertWhenEnoughPeerReviewsAreAlreadySubmitted() {
        ensureTemplates();
        Proposal__c proposal = createProposal('Peer Review', null); // blank = default of 3
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        Reviewer_Mapping__c mapping = createMapping(proposal, 'Peer', 'Assigned', 'Approved');

        decline(mapping.Id);
        System.assertEquals(false, alerted(mapping.Id));
    }

    @IsTest static void twoSubmittedReviewsAreNotEnough() {
        ensureTemplates();
        Proposal__c proposal = createProposal('Peer Review', null);
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        Reviewer_Mapping__c mapping = createMapping(proposal, 'Peer', 'Assigned', 'Approved');

        decline(mapping.Id);
        System.assertEquals(true, alerted(mapping.Id));
    }

    @IsTest static void submittedReviewsOfOtherReviewerTypesDoNotCount() {
        ensureTemplates();
        Proposal__c proposal = createProposal('Peer Review', null);
        createMapping(proposal, 'Ex-Grantee', 'Submitted', 'Approved');
        createMapping(proposal, 'Ex-Grantee', 'Submitted', 'Approved');
        createMapping(proposal, 'Ex-Grantee', 'Submitted', 'Approved');
        Reviewer_Mapping__c mapping = createMapping(proposal, 'Peer', 'Assigned', 'Approved');

        decline(mapping.Id);
        System.assertEquals(true, alerted(mapping.Id));
    }

    @IsTest static void noAlertOutsidePeerReview() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Interview', 3), 'Peer', 'Assigned', 'Approved');

        decline(mapping.Id);
        System.assertEquals(false, alerted(mapping.Id));
    }

    @IsTest static void noAlertForAReviewerTheGrantsTeamHasNotApproved() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Assigned', 'Pending');

        decline(mapping.Id);
        System.assertEquals(false, alerted(mapping.Id));
    }

    @IsTest static void noAlertForPrelimsReviewers() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Ex-Grantee', 'Assigned', 'Approved');

        decline(mapping.Id);
        System.assertEquals(false, alerted(mapping.Id));
    }

    @IsTest static void noAlertWhenTheProposalHasNoGrantsTeamMember() {
        ensureTemplates();
        Proposal__c proposal = createProposal('Peer Review', 3);
        delete [SELECT Id FROM Grants_Team_Response__c WHERE Proposal__c = :proposal.Id];
        Reviewer_Mapping__c mapping = createMapping(proposal, 'Peer', 'Assigned', 'Approved');

        decline(mapping.Id);
        System.assertEquals(false, alerted(mapping.Id));
    }

    @IsTest static void theSameReviewerIsOnlyAlertedOnce() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Assigned', 'Approved');
        decline(mapping.Id);
        Datetime firstAlert = reload(mapping.Id).Reassignment_Alert_Sent_At__c;
        System.assertNotEquals(null, firstAlert);

        // The same mapping is offered to the job again: it is left alone.
        new ReviewerReassignmentAlertJob(new Set<Id>{mapping.Id}, ReviewerReassignmentAlertJob.REASON_DECLINED).execute(null);
        System.assertEquals(firstAlert, reload(mapping.Id).Reassignment_Alert_Sent_At__c);
    }

    // An alert for one reason does not hide a different one: declined earlier, then no response later.
    @IsTest static void anEarlierAlertForAnotherReasonDoesNotBlockTheNewOne() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Tentative', 'Approved');
        update new Reviewer_Mapping__c(Id = mapping.Id, Reassignment_Alert_Sent_At__c = System.now().addHours(-1),
            Reassignment_Alert_Reason__c = 'Declined');

        noResponse(mapping.Id);
        Reviewer_Mapping__c saved = reload(mapping.Id);
        System.assert(saved.Reassignment_Alert_Reason__c.startsWith('No response'), 'The new alert replaces the old record.');
    }

    @IsTest static void theSameReasonIsNotAlertedTwice() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Tentative', 'Approved');
        noResponse(mapping.Id);
        Datetime first = reload(mapping.Id).Reassignment_Alert_Sent_At__c;
        System.assertNotEquals(null, first);

        new ReviewerReassignmentAlertJob(new Set<Id>{mapping.Id}, ReviewerReassignmentAlertJob.REASON_NO_RESPONSE).execute(null);
        System.assertEquals(first, reload(mapping.Id).Reassignment_Alert_Sent_At__c);
    }

    // ---- No response after all reminders ----

    @IsTest static void noResponseFromAnAssignedReviewerNotifiesTheGrantsTeam() {
        ensureTemplates();
        Reviewer_Mapping__c assigned = createMapping(createProposal('Peer Review', 3), 'Peer', 'Assigned', 'Approved');

        SesMock mock = noResponse(assigned.Id);
        System.assertEquals(true, alerted(assigned.Id));
        System.assert(reload(assigned.Id).Reassignment_Alert_Reason__c.contains('Assigned'));
        System.assertEquals(0, mock.grantsTeamEmails, 'The Grants Team gets a notification only, no email.');
    }

    @IsTest static void tentativeWithNoFinalResponseAlsoNotifies() {
        ensureTemplates();
        Reviewer_Mapping__c tentative = createMapping(createProposal('Peer Review', 3), 'Peer', 'Tentative', 'Approved');

        noResponse(tentative.Id);
        System.assertEquals(true, alerted(tentative.Id));
        System.assert(reload(tentative.Id).Reassignment_Alert_Reason__c.contains('Tentative'));
    }

    @IsTest static void noAlertIfTheReviewerRespondedMeanwhile() {
        ensureTemplates();
        Reviewer_Mapping__c accepted = createMapping(createProposal('Peer Review', 3), 'Peer', 'Accepted', 'Approved');

        noResponse(accepted.Id);
        System.assertEquals(false, alerted(accepted.Id));
    }

    @IsTest static void noResponseAlertIsSkippedWhenEnoughReviewsAreSubmitted() {
        ensureTemplates();
        Proposal__c proposal = createProposal('Peer Review', null);
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        createMapping(proposal, 'Peer', 'Submitted', 'Approved');
        Reviewer_Mapping__c assigned = createMapping(proposal, 'Peer', 'Assigned', 'Approved');

        noResponse(assigned.Id);
        System.assertEquals(false, alerted(assigned.Id));
    }

    // ---- Wiring from the reminder batch: the alert goes out when the LAST reminder is sent ----

    private static Reviewer_Reminder_Tracker__c activeTracker(Id mappingId, String type) {
        return [
            SELECT Id FROM Reviewer_Reminder_Tracker__c
            WHERE Reviewer_Mapping__c = :mappingId AND Reminder_Type__c = :type AND Active__c = true
        ];
    }

    private static void runReminderBatch() {
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        Database.executeBatch(new DynamicReviewerReminderBatch(), 1);
        Test.stopTest();
    }

    @IsTest static void lastAssignedReminderNotifiesTheGrantsTeam() {
        ensureTemplates();
        Reminder__mdt config = Reminder__mdt.getInstance('AssignedReminder');
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Assigned', 'Approved');
        // The last allowed reminder is due now.
        update new Reviewer_Reminder_Tracker__c(Id = activeTracker(mapping.Id, 'Assigned').Id,
            Reminder_Count__c = Integer.valueOf(config.ReminderCount__c) - 1, Next_Reminder_Date__c = System.today());

        runReminderBatch();
        System.assertEquals(true, alerted(mapping.Id));
        System.assert(reload(mapping.Id).Reassignment_Alert_Reason__c.contains('Assigned'));
    }

    @IsTest static void lastTentativeReminderNotifiesTheGrantsTeam() {
        ensureTemplates();
        Reminder__mdt config = Reminder__mdt.getInstance('TentativeReminder');
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Assigned', 'Approved');
        update new Reviewer_Mapping__c(Id = mapping.Id, Status__c = 'Tentative');
        update new Reviewer_Reminder_Tracker__c(Id = activeTracker(mapping.Id, 'Tentative').Id,
            Reminder_Count__c = Integer.valueOf(config.ReminderCount__c) - 1, Next_Reminder_Date__c = System.today());

        runReminderBatch();
        System.assertEquals(true, alerted(mapping.Id));
        System.assert(reload(mapping.Id).Reassignment_Alert_Reason__c.contains('Tentative'));
    }

    @IsTest static void remindersThatAreNotTheLastOneDoNotNotify() {
        ensureTemplates();
        Reviewer_Mapping__c mapping = createMapping(createProposal('Peer Review', 3), 'Peer', 'Assigned', 'Approved');
        update new Reviewer_Reminder_Tracker__c(Id = activeTracker(mapping.Id, 'Assigned').Id, Next_Reminder_Date__c = System.today());

        runReminderBatch();
        System.assertEquals(false, alerted(mapping.Id));
    }
}