@IsTest
private class MCGAlternateNotificationTest {
    private class ProviderMock implements HttpCalloutMock {
        private Integer status;
        ProviderMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            System.assertEquals('POST', request.getMethod());
            System.assert(request.getEndpoint().endsWith('/v2/email/outbound-emails'));
            System.assert(request.getBody().contains('alternate@example.invalid'));
            System.assert(!request.getBody().contains('{{FirstName}}'));
            System.assert(!request.getBody().contains('InvitationLink'));
            System.assert(request.getBody().contains('team-pi-alternate-invitation?participantId='));
            HttpResponse response = new HttpResponse(); response.setStatusCode(status);
            response.setBody(status == 200 ? '{"MessageId":"mock-only"}' : '{"message":"mock failure"}');
            return response;
        }
    }
    @TestSetup static void fixtures() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture'); insert year;
        Id mcg = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        Proposal__c proposal = new Proposal__c(RecordTypeId = mcg, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full', Yearly_Scheme__c = year.Id); insert proposal;
        Account institution = new Account(Name = 'Alternate test institution'); insert institution;
        Contact piContact = new Contact(LastName = 'PI Fixture', AccountId = institution.Id, Email = 'pi@example.invalid');
        Contact alternate = new Contact(FirstName = 'Test', LastName = 'AlternateFixture', AccountId = institution.Id, Email = 'alternate@example.invalid');
        insert new List<Contact>{piContact, alternate};
        Applicant_Proposal_Association__c pi = new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = piContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false); insert pi;
        insert new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Alternate PI', Contact__c = alternate.Id, Applicant_Proposal_Association__c = pi.Id,
            First_Name__c = 'Test', Last_Name__c = 'AlternateFixture', Email__c = 'alternate@example.invalid',
            Notify_through_Email__c = false, Re_Notify_Count__c = 0);
        if (Database.countQuery('SELECT count() FROM EmailTemplate WHERE DeveloperName = \'MCG_Team_PI_Alternate_Notification\' AND IsActive = true') == 0) {
            SObject template = Schema.getGlobalDescribe().get('EmailTemplate').newSObject();
            template.put('Name', 'MCG Team PI Alternate Notification'); template.put('DeveloperName', 'MCG_Team_PI_Alternate_Notification');
            template.put('FolderId', UserInfo.getUserId()); template.put('TemplateType', 'custom'); template.put('IsActive', true);
            template.put('Subject', 'MCG Team PI Alternate notification'); template.put('HtmlValue', '<p>{{FirstName}} {{LastName}} {{ProposalId}}</p><a href="{{InvitationLink_HTML}}">Review</a>'); template.put('Body', '{{FirstName}} {{ProposalId}}'); insert template;
        }
    }
    private static Additional_Partcipant__c member() {
        return [SELECT Id, Roles__c, Proposal__c, Contact__c, Applicant_Proposal_Association__c, Email__c, Notify_through_Email__c, Re_Notify_Count__c, Email_Sent__c,
            First_Email_Sent_Date_and_Time__c, Invite_Send_AT__c, Invitation_Expires_At__c, Invitation_Token_Hash__c, Invitation_Link__c, Participation_Status__c FROM Additional_Partcipant__c WHERE Last_Name__c = 'AlternateFixture' LIMIT 1];
    }
    @IsTest static void initialAndExplicitReminderQualify() {
        Additional_Partcipant__c row = member(); row.Notify_through_Email__c = true;
        System.assert(MCGAlternateNotificationHandler.shouldQueue(row, null));
        Additional_Partcipant__c old = row.clone(true); System.assert(!MCGAlternateNotificationHandler.shouldQueue(row, old));
        row.Re_Notify_Count__c = 1; System.assert(MCGAlternateNotificationHandler.shouldQueue(row, old));
        row.Roles__c = 'Research Advisory Committee'; System.assert(!MCGAlternateNotificationHandler.shouldQueue(row, null));
    }
    @IsTest static void triggerQueuesOneAndOrdinaryEditsQueueNone() {
        Additional_Partcipant__c row = member(); Test.setMock(HttpCalloutMock.class, new ProviderMock(200));
        Test.startTest(); Integer beforeCount = Limits.getQueueableJobs(); row.Notify_through_Email__c = true; update row;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs()); update row; System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        Test.stopTest(); System.assertEquals(true, member().Email_Sent__c); System.assertNotEquals(null, member().First_Email_Sent_Date_and_Time__c);
        Additional_Partcipant__c sent = member();
        System.assertNotEquals(null, sent.Invite_Send_AT__c); System.assertEquals(64, sent.Invitation_Token_Hash__c.length());
        System.assertEquals(sent.Invite_Send_AT__c.addDays(Integer.valueOf(Label.Alternate_PI_Link_Expiration_Days.trim())), sent.Invitation_Expires_At__c);
        System.assert(sent.Invitation_Link__c.contains('participantId=' + sent.Id + '&token=')); System.assertEquals('Invited', sent.Participation_Status__c);
    }
    @IsTest static void reminderIssuesNewToken() {
        // A reminder issues a new token, so the previous link stops working.
        Additional_Partcipant__c row = member(); row.Invitation_Token_Hash__c = 'previous-hash'; row.Notify_through_Email__c = true; row.Re_Notify_Count__c = 1; update row;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200));
        Test.startTest(); row.Re_Notify_Count__c = 2; update row; Test.stopTest();
        System.assertNotEquals('previous-hash', member().Invitation_Token_Hash__c); System.assertEquals(64, member().Invitation_Token_Hash__c.length());
    }
    @IsTest static void providerFailurePreservesFirstAcceptedTime() {
        Additional_Partcipant__c row = member(); Datetime prior = Datetime.newInstanceGMT(2025, 1, 1, 0, 0, 0);
        row.First_Email_Sent_Date_and_Time__c = prior; update row;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(503)); Test.startTest(); row.Notify_through_Email__c = true; update row; Test.stopTest();
        System.assertEquals(false, member().Email_Sent__c); System.assertEquals(prior, member().First_Email_Sent_Date_and_Time__c);
        System.assertEquals(null, member().Invitation_Token_Hash__c); System.assertEquals(null, member().Invitation_Link__c);
    }
    @IsTest static void staleAndDisabledRequestsAreIgnored() {
        Additional_Partcipant__c row = member(); Test.startTest();
        System.enqueueJob(new MCGAlternateNotificationJob(new Map<Id, Decimal>{row.Id => 5})); Test.stopTest();
        System.assertEquals(null, member().First_Email_Sent_Date_and_Time__c);
    }
}