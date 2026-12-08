@IsTest
private class MCGSponsorInvitationIntegrationTest {
    private class ProviderMock implements HttpCalloutMock {
        private Integer status;
        private Boolean mcg;
        ProviderMock(Integer status, Boolean mcg) { this.status = status; this.mcg = mcg; }
        public HttpResponse respond(HttpRequest request) {
            System.assertEquals('POST', request.getMethod());
            System.assert(request.getEndpoint().endsWith('/v2/email/outbound-emails'));
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> destination = (Map<String, Object>) body.get('Destination');
            for (Object address : (List<Object>) destination.get('ToAddresses')) {
                System.assert(String.valueOf(address).endsWith('@example.invalid'));
            }
            Map<String, Object> content = (Map<String, Object>) body.get('Content');
            Map<String, Object> simple = (Map<String, Object>) content.get('Simple');
            Map<String, Object> subject = (Map<String, Object>) simple.get('Subject');
            String title = String.valueOf(subject.get('Data'));
            System.assert(title.contains(mcg ? 'Sponsor' : 'Host Invitation'), 'Wrong invitation template: ' + title);
            System.assert(!request.getBody().contains('{{InvitationLink}}'));
            HttpResponse response = new HttpResponse();
            response.setStatusCode(status);
            response.setBody(status == 200 ? '{"MessageId":"mock-only"}' : '{"message":"mock rejection"}');
            return response;
        }
    }

    @TestSetup static void fixtures() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Map<String, Schema.RecordTypeInfo> types = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        insert new List<Proposal__c>{
            new Proposal__c(RecordTypeId = types.get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId(),
                Yearly_Scheme__c = year.Id, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full'),
            new Proposal__c(RecordTypeId = types.get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
                Yearly_Scheme__c = year.Id, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full')
        };
        insert new List<Contact>{
            new Contact(FirstName = 'Registered', LastName = 'SponsorIntegrationFixture',
                Email = 'registered-sponsor@example.invalid', Firebase_UID__c = 'mock-sponsor-uid'),
            new Contact(FirstName = 'New', LastName = 'SponsorIntegrationFixture', Email = 'new-sponsor@example.invalid')
        };
        // Keep these regression cases on the lead institution's existing portal route.
        Account institution=new Account(Name='Sponsor portal fixture');insert institution;
        List<Contact> people=[SELECT Id FROM Contact WHERE LastName='SponsorIntegrationFixture'];
        for(Contact person:people)person.AccountId=institution.Id;update people;
        Id leadProposal=[SELECT Id FROM Proposal__c WHERE RecordType.DeveloperName='Multi_institutional_Collaborative_Grants_MCG' LIMIT 1].Id;
        insert new Applicant_Proposal_Association__c(Proposal__c=leadProposal,Contact__c=people[0].Id,Type__c='Applicant',PI_Role__c='Team Lead PI');
        // Use the active sandbox templates if visible; otherwise create isolated
        // test templates. No org application records are used (SeeAllData=false).
        for (String templateName : new List<String>{'MCG_Sponsor_Invitation', 'Proposal_Participant_Host_Invitation'}) {
            String templateLabel = templateName == 'MCG_Sponsor_Invitation' ? 'MCG Sponsor Invitation' : 'Proposal Participant Host Invitation';
            if (Database.countQuery('SELECT count() FROM EmailTemplate WHERE Name = \'' + String.escapeSingleQuotes(templateLabel) + '\' AND IsActive = true') == 0) {
                SObject template = Schema.getGlobalDescribe().get('EmailTemplate').newSObject();
                template.put('Name', templateLabel);
                template.put('DeveloperName', templateName);
                template.put('FolderId', UserInfo.getUserId());
                template.put('TemplateType', 'custom');
                template.put('IsActive', true);
                template.put('Subject', templateName == 'MCG_Sponsor_Invitation' ? 'MCG Sponsor invitation' : 'Host Invitation');
                template.put('HtmlValue', '<p>{{FirstName}} {{LastName}} {{ProposalId}} {{SchemeName}}</p><a href="{{InvitationLink}}">Open</a>');
                template.put('Body', '{{InvitationLink}}');
                insert template;
            }
        }
    }

    private static Proposal_Participant_Association__c sponsor(Boolean mcg, Boolean registered) {
        String typeName = mcg ? 'Multi_institutional_Collaborative_Grants_MCG' : 'Early_Career_Fellowship_Basic_ECF';
        Id recordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(typeName).getRecordTypeId();
        Id proposalId = [SELECT Id FROM Proposal__c WHERE RecordTypeId = :recordTypeId LIMIT 1].Id;
        String firstName = registered ? 'Registered' : 'New';
        Id contactId = [SELECT Id FROM Contact WHERE LastName = 'SponsorIntegrationFixture' AND FirstName = :firstName LIMIT 1].Id;
        return new Proposal_Participant_Association__c(Proposal__c = proposalId, Participant__c = contactId,
            Roles__c = 'Sponsor', Stage__c = 'Full', Notify_through_Email__c = false, Re_Notify_Count__c = 0);
    }
    private static Proposal_Participant_Association__c result(Id recordId) {
        return [SELECT Email_Sent__c, Invitation_Link__c, Re_Notify_Count__c FROM Proposal_Participant_Association__c WHERE Id = :recordId];
    }

    @IsTest static void insertWithBothFlagsQueuesOnlyOneSponsorEmail() {
        Proposal_Participant_Association__c record = sponsor(true, true);
        record.Notify_through_Email__c = true;
        record.Added_for_Full__c = true;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, true));
        Test.startTest();
        Integer beforeCount = Limits.getQueueableJobs();
        insert record;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs(), 'Only the dedicated Sponsor handler must enqueue.');
        Test.stopTest();
        System.assertEquals(true, result(record.Id).Email_Sent__c);
        System.assert(result(record.Id).Invitation_Link__c.contains('/login?data='));
    }

    @IsTest static void updateWithBothFlagsQueuesOnlyOneNewContactEmail() {
        Proposal_Participant_Association__c record = sponsor(true, false);
        insert record;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, true));
        Test.startTest();
        Integer beforeCount = Limits.getQueueableJobs();
        record.Notify_through_Email__c = true;
        record.Added_for_Full__c = true;
        update record;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        Test.stopTest();
        Proposal_Participant_Association__c saved = result(record.Id);
        System.assertEquals(true, saved.Email_Sent__c);
        System.assert(saved.Invitation_Link__c.contains('/host-verify-email?contactId='));
        System.assert(saved.Invitation_Link__c.contains('&type=Host&Email='));
    }

    @IsTest static void reminderQueuesOneEmailAndOrdinaryEditsQueueNone() {
        Proposal_Participant_Association__c record = sponsor(true, true);
        Id person = record.Participant__c;
        // Seed enabled flags without sending: no Contact on insert, then attach
        // it without changing either notification flag or resend count.
        record.Participant__c = null;
        record.Notify_through_Email__c = true;
        record.Added_for_Full__c = true;
        insert record;
        record.Participant__c = person;
        update record;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, true));
        Test.startTest();
        Integer beforeCount = Limits.getQueueableJobs();
        record.Re_Notify_Count__c = 1;
        update record;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        update record;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs(), 'An ordinary edit must not enqueue again.');
        Test.stopTest();
        System.assertEquals(true, result(record.Id).Email_Sent__c);
        System.assertEquals(1, result(record.Id).Re_Notify_Count__c);
    }

    @IsTest static void providerRejectionIsNotReportedAsSent() {
        Proposal_Participant_Association__c record = sponsor(true, true);
        insert record;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(503, true));
        Test.startTest();
        record.Notify_through_Email__c = true;
        update record;
        Test.stopTest();
        System.assertEquals(false, result(record.Id).Email_Sent__c);
        System.assertNotEquals(null, result(record.Id).Invitation_Link__c);
    }

    @IsTest static void ecfSponsorKeepsExistingHostInvitationPath() {
        Proposal_Participant_Association__c record = sponsor(false, true);
        insert record;
        Test.setMock(HttpCalloutMock.class, new ProviderMock(200, false));
        Test.startTest();
        Integer beforeCount = Limits.getQueueableJobs();
        record.Notify_through_Email__c = true;
        update record;
        System.assertEquals(beforeCount + 1, Limits.getQueueableJobs());
        Test.stopTest();
        System.assertEquals(true, result(record.Id).Email_Sent__c);
    }
}