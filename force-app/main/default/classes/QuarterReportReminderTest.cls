@IsTest
private class QuarterReportReminderTest {

    private class Sent {
        String to; String subject; String html;
    }

    // Keeps only the two quarter reminder emails.
    private class SesMock implements HttpCalloutMock {
        Integer status;
        List<Sent> sent = new List<Sent>();
        SesMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
            Sent email = new Sent();
            email.subject = String.valueOf(((Map<String, Object>) simple.get('Subject')).get('Data'));
            email.to = String.valueOf(((List<Object>) ((Map<String, Object>) body.get('Destination')).get('ToAddresses'))[0]);
            email.html = String.valueOf(((Map<String, Object>) ((Map<String, Object>) simple.get('Body')).get('Html')).get('Data'));
            if (email.subject.startsWith('Please submit your quarterly report') || email.subject.startsWith('Overdue quarterly report')) {
                sent.add(email);
            }
            HttpResponse response = new HttpResponse();
            response.setStatusCode(status);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplates() {
        Map<String, String> subjects = new Map<String, String>{
            'Quarter_Report_Due_Soon' => 'Please submit your quarterly report {{ProposalId}}',
            'Quarter_Report_Overdue' => 'Overdue quarterly report {{ProposalId}}'
        };
        for (EmailTemplate existing : [SELECT DeveloperName FROM EmailTemplate WHERE DeveloperName IN :subjects.keySet()]) {
            subjects.remove(existing.DeveloperName);
        }
        List<EmailTemplate> fixtures = new List<EmailTemplate>();
        for (String name : subjects.keySet()) {
            fixtures.add(new EmailTemplate(
                Name = name + ' fixture', DeveloperName = name, FolderId = UserInfo.getUserId(), TemplateType = 'custom',
                IsActive = true, Subject = subjects.get(name),
                HtmlValue = '<p>{{Recipient_Name}} | {{SchemeName}} | {{ProposalId}} | {{ProjectTitle}} | {{QuarterLabel}} | {{ReportPeriod}} | {{PeriodEndDate}} | {{DaysOverdue}}</p>',
                Body = 'Test'
            ));
        }
        insert fixtures;
    }

    private static List<Notification_Step__mdt> steps(Boolean dueSoonActive, Boolean overdueActive) {
        return new List<Notification_Step__mdt>{
            new Notification_Step__mdt(
                DeveloperName = 'Test_Due_Soon', Active__c = dueSoonActive, Purpose__c = QuarterReportReminderJob.DUE_SOON_PURPOSE,
                Timing__c = 'Before', Days__c = 5, Max_Sends__c = 1, Email_Template__c = 'Quarter_Report_Due_Soon'),
            new Notification_Step__mdt(
                DeveloperName = 'Test_Overdue', Active__c = overdueActive, Purpose__c = QuarterReportReminderJob.OVERDUE_PURPOSE,
                Timing__c = 'After', Days__c = 1, Repeat_Every_Days__c = 5, Max_Sends__c = 3, Email_Template__c = 'Quarter_Report_Overdue')
        };
    }

    // An active quarter on a grant with a coordinator, a Team Lead PI and one ordinary Team PI.
    private static Quarter__c createQuarter(Integer endInDays, Boolean overdue) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Quarter reminder test grant'
        );
        insert proposal;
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
        Yearly_Installments__c year = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 100000, Active_Status__c = true,
            Yearly_Installment_Start_Date__c = Date.today().addDays(-180), Yearly_Installment_End_Date__c = Date.today().addDays(185)
        );
        insert year;
        Quarter__c quarter = new Quarter__c(
            Yearly_Installment__c = year.Id, Proposal__c = proposal.Id, Quarter_Number__c = 1, FY_Quarter__c = 'Q1',
            Financial_Year__c = '2026-27', Period_Start_Date__c = Date.today().addDays(endInDays - 90),
            Period_End_Date__c = Date.today().addDays(endInDays)
        );
        insert quarter;
        // Set after insert, so any defaulting on insert does not matter here.
        update new Quarter__c(Id = quarter.Id, Status__c = 'Active', Overdue__c = overdue,
            Period_End_Date__c = quarter.Period_End_Date__c);
        return quarter;
    }

    private static Email_Reminder_Tracker__c createTracker(Id quarterId, String purpose, Integer count, Date nextSend) {
        Email_Reminder_Tracker__c tracker = new Email_Reminder_Tracker__c(
            Unique_Key__c = quarterId + '|' + purpose, Quarter__c = quarterId, Parent_Record_Id__c = quarterId,
            Purpose__c = purpose, Emails_Sent_Count__c = count, Last_Sent_On__c = Datetime.now().addDays(-5),
            Next_Send_Date__c = nextSend
        );
        insert tracker;
        return tracker;
    }

    private static List<Email_Reminder_Tracker__c> trackers(Id quarterId) {
        return [
            SELECT Quarter__c, Parent_Record_Id__c, Purpose__c, Reference_Date__c, Emails_Sent_Count__c,
                   Last_Sent_On__c, Next_Send_Date__c, Last_Status__c, Last_Error__c, Active__c, Completed__c
            FROM Email_Reminder_Tracker__c WHERE Quarter__c = :quarterId
        ];
    }

    private static SesMock runReminders(List<Notification_Step__mdt> rules, Integer status) {
        SesMock mock = new SesMock(status);
        Test.setMock(HttpCalloutMock.class, mock);
        QuarterReportReminderJob job = new QuarterReportReminderJob();
        job.testSteps = rules;
        Test.startTest();
        Database.executeBatch(job, 20);
        Test.stopTest();
        return mock;
    }

    private static SesMock runActive() {
        return runReminders(steps(true, true), 200);
    }

    // ---------- marking ----------

    private static Boolean markedAfterRun(Quarter__c quarter) {
        Test.startTest();
        Database.executeBatch(new QuarterOverdueJob());
        Test.stopTest();
        return [SELECT Overdue__c FROM Quarter__c WHERE Id = :quarter.Id].Overdue__c;
    }

    @IsTest static void aPastActiveQuarterWithoutAReportIsMarked() {
        System.assertEquals(true, markedAfterRun(createQuarter(-1, false)));
    }

    @IsTest static void aQuarterEndingTodayIsNotMarked() {
        System.assertEquals(false, markedAfterRun(createQuarter(0, false)));
    }

    @IsTest static void aSubmittedReportIsNotMarked() {
        Quarter__c quarter = createQuarter(-3, false);
        Test.setMock(HttpCalloutMock.class, new SesMock(200));
        update new Quarter__c(Id = quarter.Id, Report_Status__c = 'Submitted');
        System.assertEquals(false, markedAfterRun(quarter));
    }

    @IsTest static void anInactiveQuarterIsNotMarked() {
        Quarter__c quarter = createQuarter(-3, false);
        update new Quarter__c(Id = quarter.Id, Status__c = 'De-Active');
        System.assertEquals(false, markedAfterRun(quarter));
    }

    // ---------- due soon ----------

    @IsTest static void theDueSoonEmailGoesOnceFiveDaysBeforeTheEnd() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(5, false);
        SesMock mock = runActive();

        System.assertEquals(2, mock.sent.size(), 'The coordinator and the Team Lead PI, not the ordinary Team PI.');
        System.assertEquals(new Set<String>{'coordinator@example.invalid', 'lead@example.invalid'},
            new Set<String>{mock.sent[0].to, mock.sent[1].to});
        System.assert(mock.sent[0].subject.startsWith('Please submit'));
        System.assert(mock.sent[0].html.contains('Q1 (2026-27)'));
        System.assert(!mock.sent[0].html.contains('{{'), 'No placeholder may be left unmerged.');

        Email_Reminder_Tracker__c tracker = trackers(quarter.Id)[0];
        System.assertEquals(QuarterReportReminderJob.DUE_SOON_PURPOSE, tracker.Purpose__c);
        System.assertEquals(1, tracker.Emails_Sent_Count__c);
        System.assertEquals(true, tracker.Active__c);
        System.assertEquals(true, tracker.Completed__c);
        System.assertEquals(null, tracker.Next_Send_Date__c);
        System.assertEquals(String.valueOf(quarter.Id), tracker.Parent_Record_Id__c);
    }

    private static void assertNothing(Quarter__c quarter, List<Notification_Step__mdt> rules) {
        System.assertEquals(0, runReminders(rules, 200).sent.size());
        System.assertEquals(0, trackers(quarter.Id).size());
    }

    @IsTest static void noDueSoonEmailSixDaysBefore() { ensureTemplates(); assertNothing(createQuarter(6, false), steps(true, true)); }
    @IsTest static void noDueSoonEmailFourDaysBefore() { ensureTemplates(); assertNothing(createQuarter(4, false), steps(true, true)); }
    @IsTest static void noDueSoonEmailWhenThatRuleIsInactive() { ensureTemplates(); assertNothing(createQuarter(5, false), steps(false, true)); }
    @IsTest static void noOverdueEmailWhenThatRuleIsInactive() { ensureTemplates(); assertNothing(createQuarter(-5, true), steps(true, false)); }
    @IsTest static void nothingWhenBothRulesAreInactive() { ensureTemplates(); assertNothing(createQuarter(-5, true), steps(false, false)); }
    @IsTest static void nothingWithoutMetadata() { ensureTemplates(); assertNothing(createQuarter(5, false), new List<Notification_Step__mdt>()); }
    @IsTest static void noOverdueEmailUntilTheQuarterIsMarked() { ensureTemplates(); assertNothing(createQuarter(-5, false), steps(true, true)); }

    @IsTest static void aSubmittedReportGetsNothing() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-5, true);
        Test.setMock(HttpCalloutMock.class, new SesMock(200));
        update new Quarter__c(Id = quarter.Id, Report_Status__c = 'Submitted');
        assertNothing(quarter, steps(true, true));
    }

    @IsTest static void anInactiveQuarterGetsNothing() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-5, true);
        update new Quarter__c(Id = quarter.Id, Status__c = 'De-Active');
        assertNothing(quarter, steps(true, true));
    }

    // ---------- overdue ----------

    @IsTest static void theFirstOverdueEmailGoesTheDayAfterTheEnd() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-1, true);
        SesMock mock = runActive();
        System.assertEquals(2, mock.sent.size());
        System.assert(mock.sent[0].subject.startsWith('Overdue'));
        System.assert(!mock.sent[0].html.contains('{{'));
        Email_Reminder_Tracker__c tracker = trackers(quarter.Id)[0];
        System.assertEquals(1, tracker.Emails_Sent_Count__c);
        System.assertEquals(false, tracker.Completed__c);
        System.assertEquals(Date.today().addDays(5), tracker.Next_Send_Date__c);
    }

    @IsTest static void theDueSoonTrackerDoesNotBlockTheOverdueEmails() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-1, true);
        update new Email_Reminder_Tracker__c(
            Id = createTracker(quarter.Id, QuarterReportReminderJob.DUE_SOON_PURPOSE, 1, null).Id, Completed__c = true);
        System.assertEquals(2, runActive().sent.size());
        System.assertEquals(2, trackers(quarter.Id).size());
    }

    @IsTest static void nothingBeforeTheNextSendDate() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-10, true);
        createTracker(quarter.Id, QuarterReportReminderJob.OVERDUE_PURPOSE, 1, Date.today().addDays(1));
        System.assertEquals(0, runActive().sent.size());
    }

    @IsTest static void theThirdOverdueEmailIsTheLast() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-20, true);
        createTracker(quarter.Id, QuarterReportReminderJob.OVERDUE_PURPOSE, 2, Date.today());
        System.assertEquals(2, runActive().sent.size());
        List<Email_Reminder_Tracker__c> rows = trackers(quarter.Id);
        System.assertEquals(1, rows.size());
        System.assertEquals(3, rows[0].Emails_Sent_Count__c);
        System.assertEquals(true, rows[0].Completed__c);
        System.assertEquals(null, rows[0].Next_Send_Date__c);
    }

    private static void assertTrackerStopsTheEmails(Integer count, Email_Reminder_Tracker__c change) {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-20, true);
        change.Id = createTracker(quarter.Id, QuarterReportReminderJob.OVERDUE_PURPOSE, count, Date.today()).Id;
        update change;
        System.assertEquals(0, runActive().sent.size());
    }

    @IsTest static void anInactiveTrackerGetsNothing() { assertTrackerStopsTheEmails(1, new Email_Reminder_Tracker__c(Active__c = false)); }
    @IsTest static void aCompletedTrackerGetsNothing() { assertTrackerStopsTheEmails(1, new Email_Reminder_Tracker__c(Completed__c = true)); }
    @IsTest static void nothingAfterTheMaximum() { assertTrackerStopsTheEmails(3, new Email_Reminder_Tracker__c(Completed__c = false)); }

    @IsTest static void aFailedSendIsNotCounted() {
        ensureTemplates();
        Quarter__c quarter = createQuarter(-5, true);
        runReminders(steps(true, true), 500);
        Email_Reminder_Tracker__c tracker = trackers(quarter.Id)[0];
        System.assertEquals(0, tracker.Emails_Sent_Count__c);
        System.assertEquals('Failed', tracker.Last_Status__c);
        System.assertEquals(false, tracker.Completed__c);
        System.assertEquals(Date.today(), tracker.Next_Send_Date__c);
    }

    // ---------- scheduler ----------

    @IsTest static void theSchedulerStartsByMarkingQuarters() {
        Test.startTest();
        new QuarterReportScheduler().execute(null);
        Test.stopTest();
        System.assertNotEquals(0, [SELECT count() FROM AsyncApexJob WHERE ApexClass.Name = 'QuarterOverdueJob']);
    }

    @IsTest static void scheduleDailyCreatesTheJobOnlyOnce() {
        Id first = QuarterReportScheduler.scheduleDaily();
        System.assertEquals(first, QuarterReportScheduler.scheduleDaily());
        System.assertEquals(QuarterReportScheduler.DEFAULT_CRON, [SELECT CronExpression FROM CronTrigger WHERE Id = :first].CronExpression);
    }
}