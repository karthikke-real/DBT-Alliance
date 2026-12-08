@IsTest
private class ProjectMilestoneDelayedEmailJobTest {

    private class Sent {
        String to; String html;
    }

    // Keeps only the delayed milestone emails.
    private class SesMock implements HttpCalloutMock {
        Integer status;
        List<Sent> sent = new List<Sent>();
        SesMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
            String subject = String.valueOf(((Map<String, Object>) simple.get('Subject')).get('Data'));
            if (subject.startsWith('Delayed project milestone')) {
                Sent email = new Sent();
                email.to = String.valueOf(((List<Object>) ((Map<String, Object>) body.get('Destination')).get('ToAddresses'))[0]);
                email.html = String.valueOf(((Map<String, Object>) ((Map<String, Object>) simple.get('Body')).get('Html')).get('Data'));
                sent.add(email);
            }
            HttpResponse response = new HttpResponse();
            response.setStatusCode(status);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplate() {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'Project_Milestone_Delayed'] == 0) {
            insert new EmailTemplate(
                Name = 'Delayed milestone test fixture', DeveloperName = 'Project_Milestone_Delayed',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Delayed project milestone for {{ProposalId}}',
                HtmlValue = '<p>{{Recipient_Name}} | {{SchemeName}} | {{ProposalId}} | {{ProjectTitle}} | {{MilestoneName}} | {{Deliverables}} | {{StartDate}} | {{EndDate}} | {{DaysDelayed}} | {{Location}}</p>',
                Body = 'Test'
            );
        }
    }

    private static Notification_Step__mdt step(Boolean active) {
        return new Notification_Step__mdt(
            DeveloperName = 'Test_Step', Active__c = active, Purpose__c = ProjectMilestoneDelayedEmailJob.PURPOSE,
            Timing__c = 'After', Days__c = 1, Repeat_Every_Days__c = 5, Max_Sends__c = 3,
            Email_Template__c = 'Project_Milestone_Delayed'
        );
    }

    private static Project_Milestone__c createMilestone(Integer endInDays, Boolean withApplicants) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Delayed milestone test grant'
        );
        insert proposal;
        if (withApplicants) {
            Contact coordinator = new Contact(Title__c = 'Dr', FirstName = 'Cora', LastName = 'Coordinator', Email = 'coordinator@example.invalid');
            Contact lead = new Contact(Title__c = 'Prof.', FirstName = 'Leo', LastName = 'Lead', Email = 'lead@example.invalid');
            Contact other = new Contact(FirstName = 'Tim', LastName = 'Teammate', Email = 'teammate@example.invalid');
            insert new List<Contact>{coordinator, lead, other};
            insert new List<Applicant_Proposal_Association__c>{
                new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = coordinator.Id, Type__c = 'Applicant',
                    Is_Coordinator__c = true, Notify_through_Email__c = false),
                new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant',
                    PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false),
                new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = other.Id, Type__c = 'Applicant',
                    PI_Role__c = 'Team PI', Notify_through_Email__c = false)
            };
        }
        Project_Milestone__c milestone = new Project_Milestone__c(
            Proposal__c = proposal.Id, Milestone__c = 'Data collection',
            Deliverables_mapped_to_the_objective__c = '<p>First dataset &amp; report</p>',
            Start_Date__c = Date.today().addDays(endInDays - 30), End_Date__c = Date.today().addDays(endInDays),
            Location_Expected_to_Deliver_Milestone__c = 'Host Institution', Status__c = 'Pending',
            Project_Milestone_Status__c = 'Active', Milestone_Delayed__c = true
        );
        insert milestone;
        return milestone;
    }

    private static Email_Reminder_Tracker__c createTracker(Id milestoneId, Integer count, Date nextSend) {
        Email_Reminder_Tracker__c tracker = new Email_Reminder_Tracker__c(
            Unique_Key__c = milestoneId + '|' + ProjectMilestoneDelayedEmailJob.PURPOSE,
            Project_Milestone__c = milestoneId, Parent_Record_Id__c = milestoneId,
            Purpose__c = ProjectMilestoneDelayedEmailJob.PURPOSE, Emails_Sent_Count__c = count,
            Last_Sent_On__c = Datetime.now().addDays(-5), Next_Send_Date__c = nextSend
        );
        insert tracker;
        return tracker;
    }

    private static List<Email_Reminder_Tracker__c> trackers(Id milestoneId) {
        return [
            SELECT Project_Milestone__c, Parent_Record_Id__c, Purpose__c, Reference_Date__c, Emails_Sent_Count__c,
                   Last_Sent_On__c, Next_Send_Date__c, Last_Status__c, Last_Error__c, Active__c, Completed__c
            FROM Email_Reminder_Tracker__c WHERE Project_Milestone__c = :milestoneId
        ];
    }

    private static SesMock runJob(List<Notification_Step__mdt> steps, Integer status) {
        SesMock mock = new SesMock(status);
        Test.setMock(HttpCalloutMock.class, mock);
        ProjectMilestoneDelayedEmailJob job = new ProjectMilestoneDelayedEmailJob();
        job.testSteps = steps;
        Test.startTest();
        Database.executeBatch(job, 20);
        Test.stopTest();
        return mock;
    }

    private static SesMock runActive(Integer status) {
        return runJob(new List<Notification_Step__mdt>{ step(true) }, status);
    }

    @IsTest static void theFirstEmailGoesToTheCoordinatorAndTeamLeadPiOneDayAfterTheEndDate() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-1, true);
        SesMock mock = runActive(200);

        System.assertEquals(2, mock.sent.size(), 'The coordinator and the Team Lead PI, not the ordinary Team PI.');
        System.assertEquals(new Set<String>{'coordinator@example.invalid', 'lead@example.invalid'},
            new Set<String>{mock.sent[0].to, mock.sent[1].to});
        System.assert(mock.sent[0].html.contains('Data collection'));
        System.assert(!mock.sent[0].html.contains('{{'), 'No placeholder may be left unmerged.');

        Email_Reminder_Tracker__c tracker = trackers(milestone.Id)[0];
        System.assertEquals(1, tracker.Emails_Sent_Count__c);
        System.assertEquals('Sent', tracker.Last_Status__c);
        System.assertNotEquals(null, tracker.Last_Sent_On__c);
        System.assertEquals(Date.today().addDays(5), tracker.Next_Send_Date__c);
        System.assertEquals(milestone.End_Date__c, tracker.Reference_Date__c);
        System.assertEquals(true, tracker.Active__c);
        System.assertEquals(false, tracker.Completed__c);
        System.assertEquals(String.valueOf(milestone.Id), tracker.Parent_Record_Id__c);
    }

    @IsTest static void nothingBeforeTheFirstSendDate() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(0, true);
        System.assertEquals(0, runActive(200).sent.size());
        System.assertEquals(0, trackers(milestone.Id).size());
    }

    @IsTest static void nothingBeforeTheNextSendDate() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-10, true);
        createTracker(milestone.Id, 1, Date.today().addDays(1));
        System.assertEquals(0, runActive(200).sent.size());
        System.assertEquals(1, trackers(milestone.Id)[0].Emails_Sent_Count__c);
    }

    @IsTest static void theSecondEmailUpdatesTheSameTracker() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-10, true);
        createTracker(milestone.Id, 1, Date.today());
        System.assertEquals(2, runActive(200).sent.size());
        List<Email_Reminder_Tracker__c> rows = trackers(milestone.Id);
        System.assertEquals(1, rows.size());
        System.assertEquals(2, rows[0].Emails_Sent_Count__c);
        System.assertEquals(Date.today().addDays(5), rows[0].Next_Send_Date__c);
    }

    @IsTest static void theThirdEmailIsTheLast() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-20, true);
        createTracker(milestone.Id, 2, Date.today());
        System.assertEquals(2, runActive(200).sent.size());
        System.assertEquals(3, trackers(milestone.Id)[0].Emails_Sent_Count__c);
        System.assertEquals(null, trackers(milestone.Id)[0].Next_Send_Date__c);
        System.assertEquals(true, trackers(milestone.Id)[0].Completed__c);
    }

    private static void assertTrackerStopsTheEmails(Email_Reminder_Tracker__c change) {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-10, true);
        change.Id = createTracker(milestone.Id, 1, Date.today()).Id;
        update change;
        System.assertEquals(0, runActive(200).sent.size());
        System.assertEquals(1, trackers(milestone.Id)[0].Emails_Sent_Count__c);
    }

    @IsTest static void anInactiveTrackerGetsNothing() { assertTrackerStopsTheEmails(new Email_Reminder_Tracker__c(Active__c = false)); }
    @IsTest static void aCompletedTrackerGetsNothing() { assertTrackerStopsTheEmails(new Email_Reminder_Tracker__c(Completed__c = true)); }

    @IsTest static void aSingleSendRuleCompletesAtOnce() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-5, true);
        Notification_Step__mdt once = step(true);
        once.Max_Sends__c = 1;
        System.assertEquals(2, runJob(new List<Notification_Step__mdt>{ once }, 200).sent.size());
        System.assertEquals(true, trackers(milestone.Id)[0].Completed__c);
    }

    @IsTest static void nothingAfterTheMaximum() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-30, true);
        createTracker(milestone.Id, 3, Date.today());
        System.assertEquals(0, runActive(200).sent.size());
    }

    @IsTest static void aBlankNextDateFallsBackToTheLastSendPlusTheGap() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-20, true);
        createTracker(milestone.Id, 1, null);
        System.assertEquals(2, runActive(200).sent.size());
    }

    private static void assertIgnored(Project_Milestone__c change) {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-5, true);
        change.Id = milestone.Id;
        update change;
        System.assertEquals(0, runActive(200).sent.size());
        System.assertEquals(0, trackers(milestone.Id).size());
    }

    @IsTest static void completedMilestonesAreIgnored() { assertIgnored(new Project_Milestone__c(Status__c = 'Completed')); }
    @IsTest static void inactiveMilestonesAreIgnored() { assertIgnored(new Project_Milestone__c(Project_Milestone_Status__c = 'In-Active')); }
    @IsTest static void milestonesNotMarkedDelayedAreIgnored() { assertIgnored(new Project_Milestone__c(Milestone_Delayed__c = false)); }

    private static void assertJobDoesNothing(List<Notification_Step__mdt> steps) {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-5, true);
        System.assertEquals(0, runJob(steps, 200).sent.size());
        System.assertEquals(0, trackers(milestone.Id).size());
    }

    @IsTest static void nothingWithoutAMetadataRecord() { assertJobDoesNothing(new List<Notification_Step__mdt>()); }
    @IsTest static void nothingWhenTheMetadataRecordIsInactive() { assertJobDoesNothing(new List<Notification_Step__mdt>{ step(false) }); }

    @IsTest static void nothingForAnotherPurpose() {
        Notification_Step__mdt other = step(true);
        other.Purpose__c = 'Something else';
        assertJobDoesNothing(new List<Notification_Step__mdt>{ other });
    }

    @IsTest static void aFailedSendIsNotCountedAndIsTriedAgain() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-5, true);
        runActive(500);
        Email_Reminder_Tracker__c tracker = trackers(milestone.Id)[0];
        System.assertEquals(0, tracker.Emails_Sent_Count__c);
        System.assertEquals('Failed', tracker.Last_Status__c);
        System.assertEquals(false, tracker.Completed__c);
        System.assertEquals(null, tracker.Last_Sent_On__c);
        System.assertEquals(Date.today(), tracker.Next_Send_Date__c);
        System.assert(tracker.Last_Error__c.contains('500'));
    }

    @IsTest static void aProposalWithoutARecipientIsRecordedAsFailed() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(-5, false);
        System.assertEquals(0, runActive(200).sent.size());
        System.assertEquals('Failed', trackers(milestone.Id)[0].Last_Status__c);
    }

    @IsTest static void theScheduledEntryPointDoesNothingWhenInactive() {
        ProjectMilestoneDelayedEmailJob job = new ProjectMilestoneDelayedEmailJob();
        job.testSteps = new List<Notification_Step__mdt>{ step(false) };
        Test.startTest();
        job.execute((SchedulableContext) null);
        Test.stopTest();
        System.assertEquals(0, [SELECT count() FROM AsyncApexJob WHERE ApexClass.Name = 'ProjectMilestoneDelayedEmailJob']);
    }
}