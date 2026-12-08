@IsTest
private class MCGRACNotificationTest {
    private class ProviderMock implements HttpCalloutMock {
        private Integer status;
        ProviderMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            System.assertEquals('POST', request.getMethod());
            System.assert(request.getEndpoint().endsWith('/v2/email/outbound-emails'));
            System.assert(request.getBody().contains('rac@example.invalid') || request.getBody().contains('coordinator@example.invalid'));
            System.assert(!request.getBody().contains('{{FirstName}}'));
            System.assert(!request.getBody().contains('InvitationLink'));
            HttpResponse response = new HttpResponse(); response.setStatusCode(status);
            response.setBody(status == 200 ? '{"MessageId":"mock-only"}' : '{"message":"mock failure"}');
            return response;
        }
    }
    @TestSetup static void fixtures() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture'); insert year;
        Id mcg = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        Proposal__c proposal = new Proposal__c(RecordTypeId = mcg, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full', Yearly_Scheme__c = year.Id); insert proposal;
        insert new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Research Advisory Committee',
            First_Name__c = 'Test', Last_Name__c = 'RACFixture', Email__c = 'rac@example.invalid',
            Notify_through_Email__c = false, Re_Notify_Count__c = 0);
        if (Database.countQuery('SELECT count() FROM EmailTemplate WHERE Name = \'MCG RAC Notification\' AND IsActive = true') == 0) {
            SObject template = Schema.getGlobalDescribe().get('EmailTemplate').newSObject();
            template.put('Name', 'MCG RAC Notification'); template.put('DeveloperName', 'MCG_RAC_Notification');
            template.put('FolderId', UserInfo.getUserId()); template.put('TemplateType', 'custom'); template.put('IsActive', true);
            template.put('Subject', 'MCG Research Advisory Committee notification'); template.put('HtmlValue', '<p>{{FirstName}} {{LastName}} {{ProposalId}}</p>'); template.put('Body', '{{FirstName}} {{ProposalId}}'); insert template;
        }
    }
    private static Additional_Partcipant__c member() {
        return [SELECT Id, Roles__c, Proposal__c, Email__c, Notify_through_Email__c, Re_Notify_Count__c, Email_Sent__c,
            First_Email_Sent_Date_and_Time__c FROM Additional_Partcipant__c WHERE Last_Name__c = 'RACFixture' LIMIT 1];
    }
    @IsTest static void initialAndExplicitReminderQualify() {
        Additional_Partcipant__c row = member(); row.Notify_through_Email__c = true;
        System.assert(MCGRACNotificationHandler.shouldQueue(row, null));
        Additional_Partcipant__c old = row.clone(true); System.assert(!MCGRACNotificationHandler.shouldQueue(row, old));
        row.Re_Notify_Count__c = 1; System.assert(MCGRACNotificationHandler.shouldQueue(row, old));
        row.Roles__c = 'Programme Coordinator'; System.assert(!MCGRACNotificationHandler.shouldQueue(row, null));
    }
    @IsTest static void triggerQueuesOneAndOrdinaryEditsQueueNone() {
        Additional_Partcipant__c row = member(); Test.setMock(HttpCalloutMock.class, new ProviderMock(200));
        Test.startTest(); Integer beforeCount = Limits.getQueueableJobs(); row.Notify_through_Email__c = true; update row;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs()); update row; System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        Test.stopTest(); System.assertEquals(true, member().Email_Sent__c); System.assertNotEquals(null, member().First_Email_Sent_Date_and_Time__c);
    }
    @IsTest static void providerFailurePreservesFirstAcceptedTime() {
        Additional_Partcipant__c row = member(); Datetime prior = Datetime.newInstanceGMT(2025, 1, 1, 0, 0, 0);
        row.First_Email_Sent_Date_and_Time__c = prior; update row;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(503)); Test.startTest(); row.Notify_through_Email__c = true; update row; Test.stopTest();
        System.assertEquals(false, member().Email_Sent__c); System.assertEquals(prior, member().First_Email_Sent_Date_and_Time__c);
    }
    @IsTest static void staleAndDisabledRequestsAreIgnored() {
        Additional_Partcipant__c row = member(); Test.startTest();
        System.enqueueJob(new MCGRACNotificationJob(new Map<Id, Decimal>{row.Id => 5})); Test.stopTest();
        System.assertEquals(null, member().First_Email_Sent_Date_and_Time__c);
    }
    @IsTest static void coordinatorAndRACQueueSeparately() {
        Additional_Partcipant__c rac = member();
        Additional_Partcipant__c coordinator = new Additional_Partcipant__c(Proposal__c = rac.Proposal__c,
            Roles__c = 'Programme Coordinator', First_Name__c = 'Test', Last_Name__c = 'TogetherCoordinatorFixture',
            Email__c = 'coordinator@example.invalid', Notify_through_Email__c = false, Re_Notify_Count__c = 0);
        insert coordinator;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200));
        Test.startTest(); Integer beforeCount = Limits.getQueueableJobs();
        rac.Notify_through_Email__c = true; coordinator.Notify_through_Email__c = true;
        update new List<Additional_Partcipant__c>{rac, coordinator};
        System.assertEquals(beforeCount + 2, Limits.getQueueableJobs(), 'Each role queues exactly one dedicated job.');
        Test.stopTest();
        System.assertEquals(true, member().Email_Sent__c);
        System.assertEquals(true, [SELECT Email_Sent__c FROM Additional_Partcipant__c WHERE Id = :coordinator.Id].Email_Sent__c);
    }
}