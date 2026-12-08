@IsTest
private class ProjectMilestoneStartReminderJobTest {

    private class Sent {
        String to; String html;
    }

    // Keeps only the milestone reminder emails.
    private class SesMock implements HttpCalloutMock {
        Integer status;
        List<Sent> sent = new List<Sent>();
        SesMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
            String subject = String.valueOf(((Map<String, Object>) simple.get('Subject')).get('Data'));
            if (subject.startsWith('Upcoming project milestone')) {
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
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'Project_Milestone_Start_Reminder'] == 0) {
            insert new EmailTemplate(
                Name = 'Milestone reminder test fixture', DeveloperName = 'Project_Milestone_Start_Reminder',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Upcoming project milestone for {{ProposalId}}',
                HtmlValue = '<p>{{Recipient_Name}} | {{SchemeName}} | {{ProposalId}} | {{ProjectTitle}} | {{MilestoneName}} | {{Deliverables}} | {{StartDate}} | {{EndDate}} | {{Location}}</p>',
                Body = 'Test'
            );
        }
    }

    private static Project_Milestone__c createMilestone(String recordType, Integer startInDays) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Project_Title__c = 'Milestone test grant'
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
        Project_Milestone__c milestone = new Project_Milestone__c(
            Proposal__c = proposal.Id, Milestone__c = 'Data collection',
            Deliverables_mapped_to_the_objective__c = '<p>First dataset &amp; report</p>',
            Start_Date__c = Date.today().addDays(startInDays), End_Date__c = Date.today().addDays(startInDays + 30),
            Location_Expected_to_Deliver_Milestone__c = 'Host Institution', Status__c = 'Pending', Project_Milestone_Status__c = 'Active'
        );
        insert milestone;
        return milestone;
    }

    private static SesMock runJob(Integer status) {
        SesMock mock = new SesMock(status);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Database.executeBatch(new ProjectMilestoneStartReminderJob(), 20);
        Test.stopTest();
        return mock;
    }

    private static Date sentFor(Id milestoneId) {
        return [SELECT Start_Reminder_Sent_For__c FROM Project_Milestone__c WHERE Id = :milestoneId].Start_Reminder_Sent_For__c;
    }

    private static void assertSent(String recordType, Integer startInDays) {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone(recordType, startInDays);
        SesMock mock = runJob(200);

        System.assertEquals(2, mock.sent.size(), 'The coordinator and the Team Lead PI, not the ordinary Team PI.');
        System.assertEquals(new Set<String>{'coordinator@example.invalid', 'lead@example.invalid'},
            new Set<String>{mock.sent[0].to, mock.sent[1].to});
        String schemeName = [SELECT RecordType.Name FROM Proposal__c LIMIT 1].RecordType.Name;
        System.assert(mock.sent[0].html.contains(schemeName), 'The scheme name follows the proposal.');
        System.assert(mock.sent[0].html.contains('Data collection'));
        System.assert(mock.sent[0].html.contains('First dataset'), 'The deliverables are shown.');
        System.assert(!mock.sent[0].html.contains('{{'), 'No placeholder may be left unmerged.');
        System.assertEquals(milestone.Start_Date__c, sentFor(milestone.Id));
    }

    @IsTest static void sentThreeDaysBeforeTheStartDateForAFellowship() { assertSent('Early_Career_Fellowship_Basic_ECF', 3); }
    @IsTest static void sentForACollaborativeSchemeToo() { assertSent('Catalytic_Collaborative_Grants_CCG', 3); }
    @IsTest static void aMissedRunIsCaughtUpTheDayBefore() { assertSent('Early_Career_Fellowship_Basic_ECF', 1); }

    private static void assertNothingSent(Integer startInDays) {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone('Early_Career_Fellowship_Basic_ECF', startInDays);
        System.assertEquals(0, runJob(200).sent.size());
        System.assertEquals(null, sentFor(milestone.Id));
    }

    @IsTest static void notSentFourDaysBefore() { assertNothingSent(4); }
    @IsTest static void notSentOnTheStartDate() { assertNothingSent(0); }
    @IsTest static void notSentForAPastStartDate() { assertNothingSent(-2); }

    private static void assertIgnored(Project_Milestone__c change) {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone('Early_Career_Fellowship_Basic_ECF', 3);
        change.Id = milestone.Id;
        update change;
        System.assertEquals(0, runJob(200).sent.size());
    }

    @IsTest static void completedMilestonesAreIgnored() { assertIgnored(new Project_Milestone__c(Status__c = 'Completed')); }
    @IsTest static void inactiveMilestonesAreIgnored() { assertIgnored(new Project_Milestone__c(Project_Milestone_Status__c = 'In-Active')); }
    @IsTest static void notSentTwiceForTheSameStartDate() { assertIgnored(new Project_Milestone__c(Start_Reminder_Sent_For__c = Date.today().addDays(3))); }

    @IsTest static void aChangedStartDateIsRemindedAgain() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone('Early_Career_Fellowship_Basic_ECF', 3);
        update new Project_Milestone__c(Id = milestone.Id, Start_Reminder_Sent_For__c = Date.today().addDays(-20));
        System.assertEquals(2, runJob(200).sent.size());
        System.assertEquals(milestone.Start_Date__c, sentFor(milestone.Id));
    }

    @IsTest static void aFailedSendIsTriedAgainLater() {
        ensureTemplate();
        Project_Milestone__c milestone = createMilestone('Early_Career_Fellowship_Basic_ECF', 3);
        runJob(500);
        System.assertEquals(null, sentFor(milestone.Id), 'Not stamped, so the next run tries again.');
    }

    @IsTest static void formattedDeliverablesBecomePlainText() {
        System.assertEquals('First dataset & report', ProjectMilestoneStartReminderJob.plainText('<p>First dataset &amp; report</p>'));
        System.assertEquals(null, ProjectMilestoneStartReminderJob.plainText(null));
    }

    @IsTest static void scheduleDailyCreatesTheJobOnlyOnce() {
        Id first = ProjectMilestoneStartReminderJob.scheduleDaily();
        System.assertEquals(first, ProjectMilestoneStartReminderJob.scheduleDaily());
        System.assertEquals(ProjectMilestoneStartReminderJob.DEFAULT_CRON, [SELECT CronExpression FROM CronTrigger WHERE Id = :first].CronExpression);
    }
}