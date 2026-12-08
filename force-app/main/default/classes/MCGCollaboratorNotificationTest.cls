@IsTest
private class MCGCollaboratorNotificationTest {
    private class ProviderMock implements HttpCalloutMock {
        private Integer status;
        ProviderMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            System.assertEquals('POST', request.getMethod());
            System.assert(request.getEndpoint().endsWith('/v2/email/outbound-emails'));
            System.assert(request.getBody().contains('collaborator@example.invalid'));
            System.assert(!request.getBody().contains('{{FirstName}}'));
            System.assert(!request.getBody().contains('{{InvitationLink}}'));
            System.assert(!request.getBody().contains('{{InvitationLink_HTML}}'));
            System.assert(request.getBody().contains('&amp;expires='), 'Email href must use standard HTML escaping once.');
            System.assert(request.getBody().contains('&amp;token='));
            System.assert(!request.getBody().contains('amp;amp;'), 'Invitation links must not be double escaped.');
            System.assert(request.getBody().contains('/collaborator?participantId='));
            System.assert(!request.getBody().contains('{{SchemeName}}'));
            HttpResponse response = new HttpResponse(); response.setStatusCode(status);
            response.setBody(status == 200 ? '{"MessageId":"mock-only"}' : '{"message":"mock failure"}');
            return response;
        }
    }
    @TestSetup static void fixtures() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture'); insert year;
        Id mcg = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        Proposal__c proposal = new Proposal__c(RecordTypeId = mcg, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full', Yearly_Scheme__c = year.Id); insert proposal;
        insert new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Collaborator',
            First_Name__c = 'Test', Last_Name__c = 'CollaboratorFixture', Email__c = 'collaborator@example.invalid',
            Notify_through_Email__c = false, Re_Notify_Count__c = 0);
        if (Database.countQuery('SELECT count() FROM EmailTemplate WHERE Name = \'MCG Collaborator Notification\' AND IsActive = true') == 0) {
            SObject template = Schema.getGlobalDescribe().get('EmailTemplate').newSObject();
            template.put('Name', 'MCG Collaborator Notification'); template.put('DeveloperName', 'MCG_Collaborator_Notification');
            template.put('FolderId', UserInfo.getUserId()); template.put('TemplateType', 'custom'); template.put('IsActive', true);
            template.put('Subject', 'MCG Collaborator notification'); template.put('HtmlValue', '<p>{{FirstName}} {{LastName}} {{ProposalId}} {{SchemeName}}</p><a href="{{InvitationLink_HTML}}">Respond</a>'); template.put('Body', '{{FirstName}} {{ProposalId}} {{SchemeName}} {{InvitationLink}}'); insert template;
        }
    }
    private static Additional_Partcipant__c member() {
        return [SELECT Id, Roles__c, Proposal__c, Email__c, Notify_through_Email__c, Re_Notify_Count__c, Email_Sent__c,
            First_Email_Sent_Date_and_Time__c, Invitation_Link__c FROM Additional_Partcipant__c WHERE Last_Name__c = 'CollaboratorFixture' LIMIT 1];
    }
    @IsTest static void initialAndExplicitReminderQualify() {
        Additional_Partcipant__c row = member(); row.Notify_through_Email__c = true;
        System.assert(MCGCollaboratorNotificationHandler.shouldQueue(row, null));
        Additional_Partcipant__c old = row.clone(true); System.assert(!MCGCollaboratorNotificationHandler.shouldQueue(row, old));
        row.Re_Notify_Count__c = 1; System.assert(MCGCollaboratorNotificationHandler.shouldQueue(row, old));
        row.Roles__c = 'Research Advisory Committee'; System.assert(!MCGCollaboratorNotificationHandler.shouldQueue(row, null));
    }
    @IsTest static void triggerQueuesOneAndOrdinaryEditsQueueNone() {
        Additional_Partcipant__c row = member(); Test.setMock(HttpCalloutMock.class, new ProviderMock(200));
        Test.startTest(); Integer beforeCount = Limits.getQueueableJobs(); row.Notify_through_Email__c = true; update row;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs()); update row; System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        Test.stopTest(); System.assertEquals(true, member().Email_Sent__c); System.assertNotEquals(null, member().First_Email_Sent_Date_and_Time__c);
        System.assert(member().Invitation_Link__c.contains('/collaborator?participantId='+row.Id));
    }
    @IsTest static void providerFailurePreservesFirstAcceptedTime() {
        Additional_Partcipant__c row = member(); Datetime prior = Datetime.newInstanceGMT(2025, 1, 1, 0, 0, 0);
        row.First_Email_Sent_Date_and_Time__c = prior; row.Invitation_Link__c = 'https://example.invalid/prior-invitation'; update row;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(503)); Test.startTest(); row.Notify_through_Email__c = true; update row; Test.stopTest();
        System.assertEquals(false, member().Email_Sent__c); System.assertEquals(prior, member().First_Email_Sent_Date_and_Time__c);
        System.assertEquals('https://example.invalid/prior-invitation',member().Invitation_Link__c);
    }
    @IsTest static void staleAndDisabledRequestsAreIgnored() {
        Additional_Partcipant__c row = member(); Test.startTest();
        System.enqueueJob(new MCGCollaboratorNotificationJob(new Map<Id, Decimal>{row.Id => 5})); Test.stopTest();
        System.assertEquals(null, member().First_Email_Sent_Date_and_Time__c);
    }
    @IsTest static void exclusionsPreserveOtherSchemesAndRoles() {
        Additional_Partcipant__c mcg = member();
        Id ecfType = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId();
        Proposal__c ecf = new Proposal__c(RecordTypeId = ecfType, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full'); insert ecf;
        Additional_Partcipant__c otherScheme = new Additional_Partcipant__c(Proposal__c = ecf.Id, Roles__c = 'Collaborator');
        Additional_Partcipant__c mentor = new Additional_Partcipant__c(Proposal__c = mcg.Proposal__c, Roles__c = 'Mentor');
        List<Additional_Partcipant__c> filtered = MCGCollaboratorNotificationHandler.excludingManagedCollaborators(new List<Additional_Partcipant__c>{mcg, otherScheme, mentor});
        System.assertEquals(2, filtered.size()); System.assertEquals(ecf.Id, filtered[0].Proposal__c); System.assertEquals('Mentor', filtered[1].Roles__c);
    }
    @IsTest static void reminderQueuesOnceAndPreservesFirstSuccessTime() {
        Additional_Partcipant__c row = member();
        Datetime prior = Datetime.newInstanceGMT(2025, 1, 1, 0, 0, 0);
        row.Notify_through_Email__c = true; row.First_Email_Sent_Date_and_Time__c = prior;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200));
        update row;
        Test.startTest(); Integer beforeCount = Limits.getQueueableJobs();
        row.Re_Notify_Count__c = 1; row.Email_Sent__c = false; update row;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        Test.stopTest(); System.assertEquals(true, member().Email_Sent__c);
        System.assertEquals(prior, member().First_Email_Sent_Date_and_Time__c);
    }
    private static void assertSchemeInvitation(String scheme) {
        Additional_Partcipant__c row=member();
        update new Proposal__c(Id=row.Proposal__c,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId());
        Test.setMock(HttpCalloutMock.class,new ProviderMock(200));
        Test.startTest();row.Notify_through_Email__c=true;update row;Test.stopTest();
        System.assertEquals(true,member().Email_Sent__c);
        System.assert(member().Invitation_Link__c.contains('/collaborator?participantId='+row.Id));
    }
    @IsTest static void ccgInvitation() {assertSchemeInvitation('Catalytic_Collaborative_Grants_CCG');}
    @IsTest static void cdgInvitation() {assertSchemeInvitation('Career_Development_Grants_CDG');}
}