@IsTest
private class MCGTeamPIInvitationJobTest {
    private class ProviderMock implements HttpCalloutMock {
        private Integer status;
        private Boolean expectCall;
        ProviderMock(Integer status, Boolean expectCall) {
            this.status = status;
            this.expectCall = expectCall;
        }
        public HttpResponse respond(HttpRequest request) {
            System.assert(expectCall, 'An excluded/stale request must not call SES.');
            System.assertEquals('POST', request.getMethod());
            System.assert(request.getEndpoint().endsWith('/v2/email/outbound-emails'));
            // Check the rendered payload, not AWS credentials/signature headers.
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> destination = (Map<String, Object>) body.get('Destination');
            for (Object address : (List<Object>) destination.get('ToAddresses')) {
                System.assert(String.valueOf(address).endsWith('@example.invalid'));
            }
            System.assert(!request.getBody().contains('{{InvitationLink}}'), 'Link must be merged.');
            System.assert(!request.getBody().contains('{{DeclineLink}}'));
            System.assert(!request.getBody().contains('{{InvitationLink_HTML}}'));
            System.assert(!request.getBody().contains('{{DeclineLink_HTML}}'));
            System.assert(request.getBody().contains('/team-pi-invitation?apaId='));
            Map<String,Object> content=(Map<String,Object>)body.get('Content');
            Map<String,Object> simple=(Map<String,Object>)content.get('Simple');
            Map<String,Object> emailBody=(Map<String,Object>)simple.get('Body');
            String rendered=(String)((Map<String,Object>)emailBody.get('Html')).get('Data');
            Matcher links=Pattern.compile('href="([^"]*team-pi-invitation[^"]*)"').matcher(rendered);
            Integer checked=0;
            while(links.find()) {
                String href=links.group(1);checked++;
                System.assert(href.contains('&amp;token='),'The HTML link must contain exactly one escaped separator before token.');
                System.assert(!href.contains('amp;amp;'),'Invitation links must not be escaped twice.');
                System.assert(!href.contains(String.fromCharArray(new List<Integer>{8203})),'Invitation links must not contain a zero-width space.');
            }
            System.assert(checked>0,'The template must render a Team PI invitation link.');
            System.assert(!request.getBody().contains('{{FirstName}}'), 'Name must be merged.');
            HttpResponse response = new HttpResponse();
            response.setStatusCode(status);
            response.setBody(status == 200 ? '{"MessageId":"mock-only"}' : '{"message":"PRIVATE_PROVIDER_ERROR"}');
            return response;
        }
    }

    @TestSetup static void fixtures() {
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, true));
        // EmailTemplate visibility can vary. Use the configured template when
        // visible; otherwise supply an isolated test template for SESService.
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'MCG_Team_PI_Invitation' AND IsActive = true] == 0) {
            insert new EmailTemplate(
                Name = 'MCG Team PI test fixture', DeveloperName = 'MCG_Team_PI_Invitation',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'MCG Team PI invitation',
                HtmlValue = '<p>{{FirstName}} {{LastName}} {{ProposalId}} {{Email}}</p><a href="{{InvitationLink_HTML}}">Review</a><a href="{{DeclineLink_HTML}}">Decline</a>',
                Body = '{{FirstName}} {{LastName}} {{InvitationLink_HTML}}'
            );
        }
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'CCG_CDG_Co_Investigator_Invitation' AND IsActive = true] == 0) {
            insert new EmailTemplate(
                Name = 'CCG CDG Co-I test fixture', DeveloperName = 'CCG_CDG_Co_Investigator_Invitation',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Co-Investigator invitation',
                HtmlValue = '<p>{{FirstName}} {{LastName}} {{ProposalId}} {{Email}}</p><a href="{{InvitationLink_HTML}}">Review</a><a href="{{DeclineLink_HTML}}">Decline</a>',
                Body = '{{FirstName}} {{LastName}} {{InvitationLink_HTML}}'
            );
        }
        Id mcgType = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
            .get(MCGTeamPIInvitationHandler.MCG_RECORD_TYPE).getRecordTypeId();
        Id ecfType = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
            .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId();
        List<Proposal__c> proposals = new List<Proposal__c>{
            new Proposal__c(RecordTypeId = mcgType, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full'),
            new Proposal__c(RecordTypeId = ecfType, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full')
        };
        insert proposals;
        List<Contact> contacts = new List<Contact>{
            new Contact(FirstName = 'Test & PI', LastName = 'MCGWorkerFixture', Email = 'mcg-worker@example.invalid'),
            new Contact(FirstName = 'NoEmail', LastName = 'MCGWorkerNoEmail')
        };
        insert contacts;
        // Lead role keeps notification enabled fixtures from enqueuing any
        // invitation. Each test explicitly promotes its selected rows to Team PI.
        List<Applicant_Proposal_Association__c> members = new List<Applicant_Proposal_Association__c>();
        for (Integer index = 0; index < 11; index++) {
            members.add(new Applicant_Proposal_Association__c(
                Proposal__c = proposals[0].Id, Contact__c = contacts[0].Id,
                Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
                Notify_through_Email__c = true, Re_Notify_Count__c = 0
            ));
        }
        members.add(new Applicant_Proposal_Association__c(
            Proposal__c = proposals[0].Id, Contact__c = contacts[1].Id,
            Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
            Notify_through_Email__c = true, Re_Notify_Count__c = 0
        ));
        members.add(new Applicant_Proposal_Association__c(
            Proposal__c = proposals[1].Id, Contact__c = contacts[0].Id,
            Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
            Notify_through_Email__c = true, Re_Notify_Count__c = 0
        ));
        insert members;
    }

    private static Applicant_Proposal_Association__c member(Boolean noEmail, Boolean ecf) {
        String lastName = noEmail ? 'MCGWorkerNoEmail' : 'MCGWorkerFixture';
        String typeName = ecf ? 'Early_Career_Fellowship_Basic_ECF' : MCGTeamPIInvitationHandler.MCG_RECORD_TYPE;
        return [SELECT Id, PI_Role__c, Re_Notify_Count__c FROM Applicant_Proposal_Association__c
            WHERE Contact__r.LastName = :lastName AND Proposal__r.RecordType.DeveloperName = :typeName LIMIT 1];
    }
    private static void enableWorker(Applicant_Proposal_Association__c record) {
        record.PI_Role__c = 'Team PI';
        update record; // No false-to-true change and no counter increase: no automatic job.
    }
    private static Applicant_Proposal_Association__c result(Id recordId) {
        return [SELECT Email_Sent__c, Email_Last_Error__c, Email_Last_Attempt_At__c,
            Email_Sent_At__c, Invitation_Link__c, Re_Notify_Count__c, PI_Role__c, Team_Participation_Status__c, Team_Invitation_Token_Hash__c, Team_Invitation_Expires_At__c
            FROM Applicant_Proposal_Association__c WHERE Id = :recordId];
    }

    @IsTest static void initialInviteThroughTriggerRecordsSESAcceptance() {
        Applicant_Proposal_Association__c record = member(false, false);
        record.PI_Role__c = 'Team PI';
        record.Notify_through_Email__c = false;
        update record;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, true));
        Test.startTest();
        Integer beforeCount = Limits.getQueueableJobs();
        record.Notify_through_Email__c = true;
        update record;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        Test.stopTest();
        Applicant_Proposal_Association__c saved = result(record.Id);
        System.assertEquals(true, saved.Email_Sent__c);
        System.assertEquals(null, saved.Email_Last_Error__c);
        System.assertNotEquals(null, saved.Email_Last_Attempt_At__c);
        System.assertNotEquals(null, saved.Email_Sent_At__c);
        System.assert(saved.Invitation_Link__c.startsWith('https://'));
        System.assert(saved.Invitation_Link__c.contains('/team-pi-invitation?apaId='+record.Id+'&token='));
        System.assertEquals(0, saved.Re_Notify_Count__c);
        System.assertEquals('Team PI', saved.PI_Role__c);
        System.assertEquals('Notified',saved.Team_Participation_Status__c);
        System.assertEquals(64,saved.Team_Invitation_Token_Hash__c.length());
        System.assert(saved.Team_Invitation_Expires_At__c>System.now());
    }

    @IsTest static void providerFailurePreservesPriorSuccessTime() {
        Applicant_Proposal_Association__c record = member(false, false);
        Datetime previousSuccess = Datetime.newInstanceGMT(2025, 1, 1, 0, 0, 0);
        record.Email_Sent_At__c = previousSuccess;
        enableWorker(record);
        Test.setMock(HttpCalloutMock.class, new ProviderMock(503, true));
        Test.startTest();
        System.enqueueJob(new MCGTeamPIInvitationJob(new Map<Id, Decimal>{record.Id => 0}));
        Test.stopTest();
        Applicant_Proposal_Association__c saved = result(record.Id);
        System.assertEquals(false, saved.Email_Sent__c);
        System.assertEquals('Email provider returned HTTP 503.', saved.Email_Last_Error__c);
        System.assertEquals(previousSuccess, saved.Email_Sent_At__c);
        System.assertNotEquals(null, saved.Email_Last_Attempt_At__c);
        System.assert(!saved.Email_Last_Error__c.contains('PRIVATE_PROVIDER_ERROR'));
    }

    @IsTest static void missingEmailRecordsFailureWithoutCallout() {
        Applicant_Proposal_Association__c record = member(true, false);
        enableWorker(record);
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, false));
        Test.startTest();
        System.enqueueJob(new MCGTeamPIInvitationJob(new Map<Id, Decimal>{record.Id => 0}));
        Test.stopTest();
        Applicant_Proposal_Association__c saved = result(record.Id);
        System.assertEquals(false, saved.Email_Sent__c);
        System.assertEquals('The Team PI Contact has no email address.', saved.Email_Last_Error__c);
        System.assertNotEquals(null, saved.Email_Last_Attempt_At__c);
        System.assertEquals(null, saved.Email_Sent_At__c);
    }

    @IsTest static void staleRequestIsIgnored() {
        Applicant_Proposal_Association__c record = member(false, false);
        record.Re_Notify_Count__c = 2;
        update record; // Still Team Lead: counter update does not enqueue.
        enableWorker(record);
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, false));
        Test.startTest();
        System.enqueueJob(new MCGTeamPIInvitationJob(new Map<Id, Decimal>{record.Id => 1}));
        Test.stopTest();
        System.assertEquals(null, result(record.Id).Email_Last_Attempt_At__c);
    }

    @IsTest static void respondedPIsAreNeverEmailedAgain() {
        Applicant_Proposal_Association__c record=member(false,false);enableWorker(record);
        Test.setMock(HttpCalloutMock.class,new ProviderMock(200,false));
        for(String state:new List<String>{'Not Interested','Not Eligible','Accepted'}) {
            update new Applicant_Proposal_Association__c(Id=record.Id,Team_Participation_Status__c=state);
            new MCGTeamPIInvitationJob(new Map<Id,Decimal>{record.Id=>0}).execute(null);
            System.assertEquals(null,result(record.Id).Email_Last_Attempt_At__c);
        }
    }
    @IsTest static void failedReminderKeepsPriorUsableTokenAndLink() {
        Applicant_Proposal_Association__c record=member(false,false);enableWorker(record);
        String prior='https://example.invalid/team-pi-invitation?old=1';String hash='a'.repeat(64);Datetime expiry=System.now().addDays(1);
        update new Applicant_Proposal_Association__c(Id=record.Id,Team_Participation_Status__c='Notified',Invitation_Link__c=prior,Team_Invitation_Token_Hash__c=hash,Team_Invitation_Expires_At__c=expiry);
        Test.setMock(HttpCalloutMock.class,new ProviderMock(503,true));
        Test.startTest();System.enqueueJob(new MCGTeamPIInvitationJob(new Map<Id,Decimal>{record.Id=>0}));Test.stopTest();
        Applicant_Proposal_Association__c saved=result(record.Id);System.assertEquals(prior,saved.Invitation_Link__c);System.assertEquals(hash,saved.Team_Invitation_Token_Hash__c);System.assertEquals(expiry,saved.Team_Invitation_Expires_At__c);System.assertEquals('Notified',saved.Team_Participation_Status__c);
    }

    @IsTest static void leadAndNonMCGProposalsAreIgnored() {
        Applicant_Proposal_Association__c lead = member(false, false);
        Applicant_Proposal_Association__c ecf = member(false, true);
        enableWorker(ecf);
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, false));
        Test.startTest();
        System.enqueueJob(new MCGTeamPIInvitationJob(new Map<Id, Decimal>{lead.Id => 0, ecf.Id => 0}));
        Test.stopTest();
        System.assertEquals(null, result(lead.Id).Email_Last_Attempt_At__c);
        System.assertEquals(null, result(ecf.Id).Email_Last_Attempt_At__c);
    }

    @IsTest static void moreThanTenRecipientsUseContinuation() {
        List<Applicant_Proposal_Association__c> records = [
            SELECT Id, PI_Role__c FROM Applicant_Proposal_Association__c
            WHERE Contact__r.LastName = 'MCGWorkerFixture'
                AND Proposal__r.RecordType.DeveloperName = :MCGTeamPIInvitationHandler.MCG_RECORD_TYPE
        ];
        Map<Id, Decimal> requests = new Map<Id, Decimal>();
        for (Applicant_Proposal_Association__c record : records) {
            record.PI_Role__c = 'Team PI';
            requests.put(record.Id, 0);
        }
        update records;
        System.assertEquals(11, requests.size());
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, true));
        Test.startTest();
        // Execute the first chunk here; the one queued continuation runs at stopTest.
        new MCGTeamPIInvitationJob(requests).execute(null);
        Set<Id> ids = requests.keySet();
        System.assertEquals(10, [SELECT count() FROM Applicant_Proposal_Association__c WHERE Id IN :ids AND Email_Sent__c = true]);
        Test.stopTest();
        System.assertEquals(11, [SELECT count() FROM Applicant_Proposal_Association__c WHERE Id IN :ids AND Email_Sent__c = true]);
    }

    private static void assertCollaborativeScheme(String scheme, Boolean registered) {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = year.Id,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId(),
            Proposal_Status__c = 'Draft', Application_Stages__c = 'Full');
        insert proposal;
        Contact investigator = [SELECT Id FROM Contact WHERE LastName = 'MCGWorkerFixture' LIMIT 1];
        if (registered) {
            investigator.Firebase_UID__c = 'mock-registered-team-pi';
            update investigator;
        }
        Applicant_Proposal_Association__c row = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = investigator.Id, Type__c = 'Applicant',
            PI_Role__c = 'Team PI', Notify_through_Email__c = false, Re_Notify_Count__c = 0);
        insert row;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, true));
        Test.startTest();
        Integer jobs = Limits.getQueueableJobs();
        row.Notify_through_Email__c = true;
        update row;
        System.assertEquals(jobs + 1, Limits.getQueueableJobs(), 'The shared handler must queue this scheme.');
        Test.stopTest();
        Applicant_Proposal_Association__c saved = result(row.Id);
        System.assertEquals(true, saved.Email_Sent__c, 'The provider must accept the shared invitation.');
        System.assert(saved.Invitation_Link__c.contains('/team-pi-invitation?apaId='+row.Id+'&token='), 'Every Team PI reviews the invitation before login or registration.');
    }
    @IsTest static void ccgUsesSharedInvitationWorkflow() { assertCollaborativeScheme('Catalytic_Collaborative_Grants_CCG', false); }
    @IsTest static void cdgUsesSharedInvitationWorkflow() { assertCollaborativeScheme('Career_Development_Grants_CDG', false); }
    @IsTest static void registeredMCGReviewsInvitation() { assertCollaborativeScheme(MCGTeamPIInvitationHandler.MCG_RECORD_TYPE, true); }
    @IsTest static void registeredCCGReviewsInvitation() { assertCollaborativeScheme('Catalytic_Collaborative_Grants_CCG', true); }
    @IsTest static void registeredCDGReviewsInvitation() { assertCollaborativeScheme('Career_Development_Grants_CDG', true); }

    @IsTest static void templateIsChosenByScheme() {
        System.assertEquals('MCG_Team_PI_Invitation', MCGTeamPIInvitationJob.templateFor(MCGTeamPIInvitationHandler.MCG_RECORD_TYPE));
        System.assertEquals('CCG_CDG_Co_Investigator_Invitation', MCGTeamPIInvitationJob.templateFor('Catalytic_Collaborative_Grants_CCG'));
        System.assertEquals('CCG_CDG_Co_Investigator_Invitation', MCGTeamPIInvitationJob.templateFor('Career_Development_Grants_CDG'));
    }

    // The salutation in "Dear <Salutation> <First name> <Last name>" is the Contact's Title__c field.
    @IsTest static void theSalutationIsTheContactsTitleField() {
        System.assertEquals('Professor', MCGTeamPIInvitationJob.title(new Contact(Title__c = 'Professor')));
        System.assertEquals('', MCGTeamPIInvitationJob.title(new Contact(Salutation = 'Mr.')), 'The standard Salutation field is not used.');
        System.assertEquals('', MCGTeamPIInvitationJob.title(new Contact(Title__c = 'Other (not listed - please specify)')));
        System.assertEquals('', MCGTeamPIInvitationJob.title(new Contact()));
        System.assertEquals('', MCGTeamPIInvitationJob.title(null));
    }
}