@IsTest
private class CommitteeInterviewInviteJobTest {

    // Records the invite emails (subject "Interview Schedule") that SES is asked to send.
    private class SesMock implements HttpCalloutMock {
        Integer status;
        List<String> recipients = new List<String>();
        List<String> bodies = new List<String>();
        SesMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            if (request.getBody().contains('Interview Schedule')) {
                Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
                recipients.add(String.valueOf(((List<Object>) ((Map<String, Object>) body.get('Destination')).get('ToAddresses'))[0]));
                Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
                bodies.add(String.valueOf(((Map<String, Object>) ((Map<String, Object>) simple.get('Body')).get('Html')).get('Data')));
            }
            HttpResponse response = new HttpResponse();
            response.setStatusCode(status);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplate() {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'Committee_Interview_Meeting_Invite'] == 0) {
            insert new EmailTemplate(
                Name = 'Committee invite test fixture', DeveloperName = 'Committee_Interview_Meeting_Invite',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Interview Schedule {{Interview_Date}}',
                HtmlValue = '<p>{{Panel_Member_Name}} {{Scheme_Name}} {{Interview_Date}} {{Panel_Reporting_Time}} ({{Time_Zone}}) {{Interview_Venue}} '
                    + '<strong>Number of interviews:</strong> {{Number_Of_Candidates}}</p><a href="{{Portal_URL_HTML}}">Login</a>',
                Body = 'Test'
            );
        }
    }

    // A committee: one scheme year and two members, shared by the interviews of a test.
    private class Committee {
        Id yearId;
        List<Committee_Member__c> members;
    }

    private static Committee createCommittee() {
        Committee committee = new Committee();
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        committee.yearId = year.Id;
        List<Committee_Master__c> masters = new List<Committee_Master__c>{
            new Committee_Master__c(Title__c = 'Dr.', First_Name__c = 'Asha', Last_Name__c = 'Chair', Email__c = 'chair.invite@example.invalid'),
            new Committee_Master__c(Title__c = 'Prof.', First_Name__c = 'Mohan', Last_Name__c = 'Member', Email__c = 'member.invite@example.invalid')
        };
        insert masters;
        committee.members = new List<Committee_Member__c>();
        for (Committee_Master__c master : masters) {
            committee.members.add(new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = year.Id, Type__c = 'Member'));
        }
        insert committee.members;
        return committee;
    }

    // 10:00 IST (04:30 GMT) the given number of days from today.
    private static Datetime inDays(Integer days, Integer hourShift) {
        return Datetime.newInstanceGmt(Date.today().addDays(days), Time.newInstance(4 + hourShift, 30, 0, 0));
    }

    private static Interview__c createInterview(Committee committee, String proposalStatus, String stage, String interviewStatus, Datetime startTime) {
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = committee.yearId,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Committee invite project'
        );
        insert proposal;
        update new Proposal__c(Id = proposal.Id, Proposal_Status__c = proposalStatus, Interview_Stage__c = stage);
        List<Proposal_Committee__c> rows = new List<Proposal_Committee__c>();
        for (Committee_Member__c member : committee.members) {
            rows.add(new Proposal_Committee__c(Proposal__c = proposal.Id, Committee_Member__c = member.Id, Status__c = 'Assigned'));
        }
        insert rows;
        Interview__c interview = new Interview__c(
            Proposal__c = proposal.Id, Status__c = interviewStatus, Online__c = false,
            Start_Date_Time__c = startTime, Venue__c = 'Test Venue, Bangalore'
        );
        insert interview;
        return interview;
    }

    private static SesMock runJob(Integer status) {
        SesMock mock = new SesMock(status);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        Database.executeBatch(new CommitteeInterviewInviteJob(), 200);
        Test.stopTest();
        return mock;
    }

    private static Interview__c reload(Id interviewId) {
        return [SELECT Committee_Invite_Sent_At__c, Committee_Invite_Error__c FROM Interview__c WHERE Id = :interviewId];
    }

    private static Integer inviteNotifications() {
        return [SELECT count() FROM Notification__c WHERE Title__c LIKE 'Interview Schedule%'];
    }

    private static void assertSentFor(String stage) {
        ensureTemplate();
        Interview__c interview = createInterview(createCommittee(), 'Interview', stage, 'Upcoming', inDays(2, 0));
        SesMock mock = runJob(200);

        System.assertEquals(2, mock.recipients.size(), 'One email per panel member.');
        System.assert(mock.recipients.contains('chair.invite@example.invalid'));
        System.assert(mock.recipients.contains('member.invite@example.invalid'));
        System.assert(mock.bodies[0].contains('Test Venue, Bangalore'), 'The venue is in the email.');
        System.assert(mock.bodies[0].contains('10:00 AM'), 'Reporting time is shown in Indian time.');
        System.assert(mock.bodies[0].contains('Login'), 'The portal button is there.');
        System.assert(mock.bodies[0].contains(CommitteeInterviewInviteJob.portalUrl()), 'The button opens the portal.');
        System.assert(!mock.bodies[0].contains('{{'), 'No placeholder may be left unmerged.');
        System.assertNotEquals(null, reload(interview.Id).Committee_Invite_Sent_At__c);
        System.assertEquals(2, inviteNotifications(), 'One notification per panel member.');
    }

    @IsTest static void scheduleInterviewStageIsSent() { assertSentFor('Schedule Interview'); }
    @IsTest static void interviewScheduledStageIsSent() { assertSentFor('Interview Scheduled'); }

    @IsTest static void interviewsOnTheSameDateAreCombinedIntoOneEmailPerMember() {
        ensureTemplate();
        Committee committee = createCommittee();
        Interview__c first = createInterview(committee, 'Interview', 'Interview Scheduled', 'Upcoming', inDays(2, 2));
        Interview__c second = createInterview(committee, 'Interview', 'Interview Scheduled', 'Upcoming', inDays(2, 0));
        SesMock mock = runJob(200);

        System.assertEquals(2, mock.recipients.size(), 'Two members, one email each - not one per interview.');
        System.assert(mock.bodies[0].contains('Number of interviews:</strong> 2'), 'Both candidates are counted.');
        System.assert(mock.bodies[0].contains('10:00 AM'), 'Reporting time is the earliest start.');
        System.assertNotEquals(null, reload(first.Id).Committee_Invite_Sent_At__c);
        System.assertNotEquals(null, reload(second.Id).Committee_Invite_Sent_At__c);
        System.assertEquals(2, inviteNotifications());
    }

    @IsTest static void interviewsOnDifferentDatesGetSeparateEmails() {
        ensureTemplate();
        Committee committee = createCommittee();
        createInterview(committee, 'Interview', 'Interview Scheduled', 'Upcoming', inDays(1, 0));
        createInterview(committee, 'Interview', 'Interview Scheduled', 'Upcoming', inDays(2, 0));

        System.assertEquals(4, runJob(200).recipients.size(), 'Two dates x two members.');
    }

    private static void assertNothingSent(String proposalStatus, String stage, String interviewStatus, Integer startInDays) {
        ensureTemplate();
        Interview__c interview = createInterview(createCommittee(), proposalStatus, stage, interviewStatus, inDays(startInDays, 0));
        SesMock mock = runJob(200);

        System.assertEquals(0, mock.recipients.size());
        System.assertEquals(null, reload(interview.Id).Committee_Invite_Sent_At__c);
        System.assertEquals(0, inviteNotifications());
    }

    @IsTest static void onlyUpcomingInterviewsAreSent() { assertNothingSent('Interview', 'Schedule Interview', 'Scheduled', 2); }
    @IsTest static void otherProposalStatusesAreIgnored() { assertNothingSent('Committee Review', 'Schedule Interview', 'Upcoming', 2); }
    @IsTest static void otherInterviewStagesAreIgnored() { assertNothingSent('Interview', 'Post-Interview', 'Upcoming', 2); }
    @IsTest static void notSentOnceTheInterviewHasPassed() { assertNothingSent('Interview', 'Schedule Interview', 'Upcoming', -1); }

    // There is no "show after" date any more: any Upcoming interview still ahead that has no invite yet is sent.
    @IsTest static void anInterviewFarInTheFutureIsSentToo() {
        ensureTemplate();
        Interview__c interview = createInterview(createCommittee(), 'Interview', 'Schedule Interview', 'Upcoming', inDays(10, 0));
        System.assertEquals(2, runJob(200).recipients.size());
        System.assertNotEquals(null, reload(interview.Id).Committee_Invite_Sent_At__c);
    }

    @IsTest static void anInviteIsNotSentTwice() {
        ensureTemplate();
        Interview__c interview = createInterview(createCommittee(), 'Interview', 'Schedule Interview', 'Upcoming', inDays(2, 0));
        update new Interview__c(Id = interview.Id, Committee_Invite_Sent_At__c = System.now().addDays(-1));
        System.assertEquals(0, runJob(200).recipients.size());
    }

    @IsTest static void aFailedSendIsRecordedAndRetriedLater() {
        ensureTemplate();
        Interview__c interview = createInterview(createCommittee(), 'Interview', 'Schedule Interview', 'Upcoming', inDays(2, 0));
        runJob(500);

        Interview__c saved = reload(interview.Id);
        System.assertEquals(null, saved.Committee_Invite_Sent_At__c, 'Not stamped, so the next run tries again.');
        System.assert(saved.Committee_Invite_Error__c.contains('HTTP 500'));
        System.assertEquals(0, inviteNotifications());
    }

    @IsTest static void onlineInterviewsWithoutAVenueShowOnline() {
        Map<String, String> values = CommitteeInterviewInviteJob.panelValues(new List<Interview__c>{
            new Interview__c(Start_Date_Time__c = Datetime.newInstanceGmt(2026, 12, 1, 4, 30, 0), Online__c = true)
        });
        System.assertEquals('01 December 2026', values.get('Interview_Date'));
        System.assertEquals('10:00 AM', values.get('Panel_Reporting_Time'));
        System.assertEquals('IST', values.get('Time_Zone'));
        System.assertEquals('Online', values.get('Interview_Venue'));
        System.assertEquals('1', values.get('Number_Of_Candidates'));
    }

    @IsTest static void scheduleDailyCreatesTheJobOnlyOnce() {
        Id first = CommitteeInterviewInviteJob.scheduleDaily();
        System.assertEquals(first, CommitteeInterviewInviteJob.scheduleDaily());
        System.assertEquals(CommitteeInterviewInviteJob.DEFAULT_CRON, [SELECT CronExpression FROM CronTrigger WHERE Id = :first].CronExpression);
    }

    // "Email to Committee Member": proposals on different dates still give one email per member, with each of their interviews.
    @IsTest static void theButtonSendsOneEmailPerMemberListingAllTheirInterviews() {
        ensureTemplate();
        Committee committee = createCommittee();
        Interview__c first = createInterview(committee, 'Interview', 'Interview Scheduled', 'Upcoming', inDays(2, 0));
        Interview__c second = createInterview(committee, 'Interview', 'Interview Scheduled', 'Scheduled', inDays(5, 0));
        update new List<Interview__c>{
            new Interview__c(Id = first.Id, Venue__c = 'First Venue'), new Interview__c(Id = second.Id, Venue__c = 'Second Venue')
        };
        // The second panel member sits on the first proposal only.
        delete [SELECT Id FROM Proposal_Committee__c WHERE Proposal__c = :second.Proposal__c AND Committee_Member__c = :committee.members[1].Id];

        SesMock mock = new SesMock(200);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        CommitteeInterviewInviteJob.SendSummary summary =
            CommitteeInterviewInviteJob.sendToCommitteeMembers(new Set<Id>{ first.Proposal__c, second.Proposal__c });
        Test.stopTest();

        System.assertEquals(2, summary.succeeded);
        System.assertEquals(2, mock.recipients.size(), 'One email per member, not one per proposal.');
        String both = mock.bodies[mock.recipients.indexOf('chair.invite@example.invalid')];
        System.assert(both.contains('First Venue') && both.contains('Second Venue'), 'Both interviews are listed.');
        System.assert(both.contains('Number of interviews:</strong> 2'));
        System.assert(!both.contains('{{'), 'No placeholder may be left unmerged.');
        String one = mock.bodies[mock.recipients.indexOf('member.invite@example.invalid')];
        System.assert(one.contains('First Venue') && !one.contains('Second Venue'), 'Only the member\'s own interviews.');
        System.assertEquals(2, inviteNotifications());
    }

    // A second, newer interview on the same proposal.
    private static Interview__c addNewerInterview(Interview__c older, String status, String venue) {
        Test.setCreatedDate(older.Id, System.now().addDays(-2));
        Interview__c newer = new Interview__c(
            Proposal__c = older.Proposal__c, Status__c = status, Online__c = false, Start_Date_Time__c = inDays(6, 0), Venue__c = venue);
        insert newer;
        return newer;
    }

    @IsTest static void onlyTheLatestInterviewOfAProposalIsEmailed() {
        ensureTemplate();
        Interview__c older = createInterview(createCommittee(), 'Interview', 'Interview Scheduled', 'Upcoming', inDays(2, 0));
        Interview__c newer = addNewerInterview(older, 'Scheduled', 'Latest Venue');

        SesMock mock = new SesMock(200);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        CommitteeInterviewInviteJob.SendSummary summary = CommitteeInterviewInviteJob.sendToCommitteeMembers(new Set<Id>{ older.Proposal__c });
        Test.stopTest();

        System.assertEquals(1, summary.interviews);
        System.assert(mock.bodies[0].contains('Latest Venue') && !mock.bodies[0].contains('Test Venue, Bangalore'));
        System.assertEquals(null, reload(older.Id).Committee_Invite_Sent_At__c, 'The old interview is left alone.');
        System.assertNotEquals(null, reload(newer.Id).Committee_Invite_Sent_At__c);
    }

    @IsTest static void aCancelledLatestInterviewDoesNotBringBackAnOlderOne() {
        ensureTemplate();
        Interview__c older = createInterview(createCommittee(), 'Interview', 'Interview Scheduled', 'Upcoming', inDays(2, 0));
        addNewerInterview(older, 'Cancelled', 'Cancelled Venue');

        SesMock mock = new SesMock(200);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        CommitteeInterviewInviteJob.SendSummary summary = CommitteeInterviewInviteJob.sendToCommitteeMembers(new Set<Id>{ older.Proposal__c });
        Database.executeBatch(new CommitteeInterviewInviteJob(), 200);
        Test.stopTest();

        System.assertEquals(0, summary.interviews);
        System.assertEquals(0, mock.recipients.size());
    }
}