@IsTest
private class InterviewDocumentsV2ControllerTest {

    private class OkMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            lastRequestBody = req.getBody();
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{}');
            return res;
        }
    }

    private static String lastRequestBody;

    private class Fixture {
        Proposal__c proposal;
        Contact applicant;
        Applicant_Proposal_Association__c apa;
        User_Documents__c userDoc;
        Publications__c publication;
        Other_Grants__c otherGrant;
    }

    private static Fixture createFixture(Boolean coordinator) {
        return createFixture(coordinator, '');
    }

    // The suffix keeps contacts distinct when a test needs two fixtures (orgs with duplicate rules reject twins).
    private static Fixture createFixture(Boolean coordinator, String suffix) {
        Fixture f = new Fixture();
        f.proposal = new Proposal__c();
        insert f.proposal;

        f.applicant = new Contact(LastName = 'Applicant' + suffix, FirstName = 'Test' + suffix, Email = 'applicant' + suffix + '@example.com');
        insert f.applicant;

        f.apa = new Applicant_Proposal_Association__c(
            Proposal__c = f.proposal.Id,
            Contact__c = f.applicant.Id,
            Is_Coordinator__c = coordinator
        );
        insert f.apa;

        f.userDoc = new User_Documents__c(
            Applicant_Proposal_Association__c = f.apa.Id,
            User_Document_Name__c = 'Passport',
            Upload_Status__c = 'Submitted/Uploaded'
        );
        insert f.userDoc;

        f.publication = new Publications__c(
            Applicant_Proposal_Association__c = f.apa.Id,
            Title__c = 'A <test> publication & more',
            Status__c = 'Submitted/uploaded'
        );
        insert f.publication;

        f.otherGrant = new Other_Grants__c(
            Applicant_Proposal_Association__c = f.apa.Id,
            Grants_Type__c = 'Other Grants',
            Ongoing_Project_Title__c = 'Ongoing project',
            Status__c = 'Submitted/uploaded'
        );
        insert f.otherGrant;
        return f;
    }

    private static Integer emailJobs() {
        return [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'ResubmitEmailQueueable'];
    }

    @IsTest
    static void notifyApplicantSavesStatusAndReasonAndSendsOneNotificationAndOneEmail() {
        Fixture f = createFixture(true);
        Test.setMock(HttpCalloutMock.class, new OkMock());

        Test.startTest();
        InterviewDocumentsV2Controller.NotifyResult result = InterviewDocumentsV2Controller.notifyApplicant(
            f.proposal.Id,
            new Map<String, String>{
                String.valueOf(f.userDoc.Id) => 'Scan is not readable',
                String.valueOf(f.publication.Id) => 'Wrong link',
                String.valueOf(f.otherGrant.Id) => 'Missing details'
            }
        );
        Test.stopTest();

        Assert.areEqual(3, result.documentCount);
        Assert.areEqual('Test Applicant', result.applicantName);

        User_Documents__c userDoc = [SELECT Upload_Status__c, Resubmit_Reason__c, Resubmit_Requested_On__c FROM User_Documents__c WHERE Id = :f.userDoc.Id];
        Assert.areEqual('Re-Submit', userDoc.Upload_Status__c);
        Assert.areEqual('Scan is not readable', userDoc.Resubmit_Reason__c);
        Assert.isNotNull(userDoc.Resubmit_Requested_On__c, 'The request date/time should be stored.');
        Publications__c publication = [SELECT Status__c, Resubmit_Reason__c FROM Publications__c WHERE Id = :f.publication.Id];
        Assert.areEqual('Re-Submit', publication.Status__c);
        Assert.areEqual('Wrong link', publication.Resubmit_Reason__c);
        Other_Grants__c otherGrant = [SELECT Status__c, Resubmit_Reason__c FROM Other_Grants__c WHERE Id = :f.otherGrant.Id];
        Assert.areEqual('Re-Submit', otherGrant.Status__c);
        Assert.areEqual('Missing details', otherGrant.Resubmit_Reason__c);

        // ONE notification for the coordinator, however many documents - the per-row Other Grants
        // notification must not add a second one.
        List<Notification__c> notifications = [SELECT Contact__c, Title__c, Description__c FROM Notification__c];
        Assert.areEqual(1, notifications.size(), 'One combined notification expected.');
        Assert.areEqual(f.applicant.Id, notifications[0].Contact__c);
        Assert.isTrue(notifications[0].Description__c.contains('Scan is not readable'), 'Reasons should be listed.');
        Assert.isTrue(notifications[0].Description__c.contains('Wrong link'));

        Assert.areEqual(1, emailJobs(), 'One combined email expected.');
    }

    @IsTest
    static void reasonIsMandatoryAndNothingIsSavedWithoutIt() {
        Fixture f = createFixture(true);

        try {
            InterviewDocumentsV2Controller.notifyApplicant(
                f.proposal.Id,
                new Map<String, String>{ String.valueOf(f.userDoc.Id) => 'ok', String.valueOf(f.publication.Id) => '   ' }
            );
            Assert.fail('Expected an AuraHandledException for the blank reason.');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().containsIgnoreCase('reason'));
        }

        Assert.areEqual('Submitted/Uploaded', [SELECT Upload_Status__c FROM User_Documents__c WHERE Id = :f.userDoc.Id].Upload_Status__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Notification__c]);
    }

    @IsTest
    static void needsACoordinatorApplicantWithAnEmail() {
        Fixture f = createFixture(false);
        // The coordinator rule applies to fellowships; Collaborative Grants email every applicant.
        update new Proposal__c(Id = f.proposal.Id, RecordTypeId = Proposal__c.SObjectType.getDescribe()
            .getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId());

        try {
            InterviewDocumentsV2Controller.notifyApplicant(
                f.proposal.Id, new Map<String, String>{ String.valueOf(f.userDoc.Id) => 'Reason' }
            );
            Assert.fail('Expected an AuraHandledException when there is no coordinator.');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().containsIgnoreCase('coordinator'));
        }
        Assert.areEqual('Submitted/Uploaded', [SELECT Upload_Status__c FROM User_Documents__c WHERE Id = :f.userDoc.Id].Upload_Status__c);
    }

    @IsTest
    static void rejectsRecordsOfAnotherProposalAndApprovedRecords() {
        Fixture f = createFixture(true);
        Fixture other = createFixture(true, 'Other');

        try {
            InterviewDocumentsV2Controller.notifyApplicant(
                f.proposal.Id, new Map<String, String>{ String.valueOf(other.userDoc.Id) => 'Reason' }
            );
            Assert.fail('A record of another proposal must be rejected.');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().containsIgnoreCase('do not belong'));
        }

        update new Publications__c(Id = f.publication.Id, Status__c = 'Approved');
        try {
            InterviewDocumentsV2Controller.notifyApplicant(
                f.proposal.Id, new Map<String, String>{ String.valueOf(f.publication.Id) => 'Reason' }
            );
            Assert.fail('An Approved record must be rejected.');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().containsIgnoreCase('Approved'));
        }
    }

    @IsTest
    static void reSubmitOnlyGoesThroughNotifyApplicantWhileApproveStillSavesDirectly() {
        Fixture f = createFixture(true);

        try {
            InterviewDocumentsV2Controller.updateDocumentStatus(f.userDoc.Id, 'Re-Submit');
            Assert.fail('Re-Submit must not be saved directly any more.');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().containsIgnoreCase('Notify Applicant'));
        }

        InterviewDocumentsV2Controller.updateDocumentStatus(f.userDoc.Id, 'Approved');
        Assert.areEqual('Approved', [SELECT Upload_Status__c FROM User_Documents__c WHERE Id = :f.userDoc.Id].Upload_Status__c);
    }

    @IsTest
    static void savedReasonComesBackWithTheDocuments() {
        Fixture f = createFixture(true);
        Test.setMock(HttpCalloutMock.class, new OkMock());

        Test.startTest();
        InterviewDocumentsV2Controller.notifyApplicant(
            f.proposal.Id, new Map<String, String>{ String.valueOf(f.publication.Id) => 'Wrong link' }
        );
        Test.stopTest();

        InterviewDocumentsV2Controller.ResultWrapper result = InterviewDocumentsV2Controller.getInterviewDocuments(f.proposal.Id);
        Assert.areEqual(1, result.applicants.size());
        Assert.areEqual(1, result.applicants[0].publications.size());
        Assert.areEqual('Wrong link', result.applicants[0].publications[0].reason);
    }

    @IsTest
    static void emailListsEveryDocumentWithItsReasonAndNothingIsLeftUnmerged() {
        Fixture f = createFixture(true);
        Test.setMock(HttpCalloutMock.class, new OkMock());

        Test.startTest();
        InterviewDocumentsV2Controller.notifyApplicant(
            f.proposal.Id,
            new Map<String, String>{
                String.valueOf(f.publication.Id) => 'Link <broken> & expired',
                String.valueOf(f.userDoc.Id) => 'Scan is not readable'
            }
        );
        Test.stopTest();

        Assert.isNotNull(lastRequestBody, 'The queued job should have called SES.');
        Assert.isTrue(lastRequestBody.contains('Documents to be re-submitted'), 'Template heading expected.');
        Assert.isTrue(lastRequestBody.contains('A &lt;test&gt; publication &amp; more'), 'Document titles must be escaped.');
        Assert.isTrue(lastRequestBody.contains('Link &lt;broken&gt; &amp; expired'), 'Reasons must be escaped.');
        Assert.isTrue(lastRequestBody.contains('Scan is not readable'));
        Assert.isTrue(lastRequestBody.contains('<td'), 'The table rows must arrive as real HTML, not escaped text.');
        Assert.isFalse(lastRequestBody.contains('{{'), 'No merge field may be left unreplaced.');
    }

    @IsTest
    static void hostDocumentsPatentsAndDbtGrantsCanBeSentBackToo() {
        Fixture f = createFixture(true);
        Account host = new Account(Name = 'Host Institution');
        insert host;
        insert new Applicant_Host_Association__c(Proposal__c = f.proposal.Id, Host__c = host.Id);
        Account_Document__c hostDoc = new Account_Document__c(Account__c = host.Id, Document_Name__c = 'Governance Document', Document_status__c = 'Uploaded');
        insert hostDoc;
        Patents__c patent = new Patents__c(Applicant_Proposal_Association__c = f.apa.Id, Title__c = 'A patent', Upload_Status__c = 'Submitted/Uploaded');
        insert patent;
        Other_Grants__c dbtGrant = new Other_Grants__c(
            Applicant_Proposal_Association__c = f.apa.Id,
            Grants_Type__c = 'Previous DBT Grants',
            Previous_Application_Project_Title__c = 'Previous project',
            Status__c = 'Submitted/uploaded'
        );
        insert dbtGrant;
        Test.setMock(HttpCalloutMock.class, new OkMock());

        // all sections load without error
        InterviewDocumentsV2Controller.ResultWrapper before = InterviewDocumentsV2Controller.getInterviewDocuments(f.proposal.Id);
        Assert.areEqual(1, before.accountDocuments.size());
        Assert.areEqual(1, before.applicants[0].patents.size());
        Assert.areEqual(1, before.applicants[0].otherGrants.size(), 'Only "Other grants" rows are listed; the DBT grant can still be sent back.');

        Test.startTest();
        InterviewDocumentsV2Controller.NotifyResult result = InterviewDocumentsV2Controller.notifyApplicant(
            f.proposal.Id,
            new Map<String, String>{
                String.valueOf(hostDoc.Id) => 'Expired',
                String.valueOf(patent.Id) => 'Wrong number',
                String.valueOf(dbtGrant.Id) => 'Missing outcome'
            }
        );
        Test.stopTest();

        Assert.areEqual(3, result.documentCount);
        Assert.areEqual('Re-Submit', [SELECT Document_status__c FROM Account_Document__c WHERE Id = :hostDoc.Id].Document_status__c);
        Assert.areEqual('Re-Submit', [SELECT Upload_Status__c FROM Patents__c WHERE Id = :patent.Id].Upload_Status__c);
        Assert.areEqual('Re-Submit', [SELECT Status__c FROM Other_Grants__c WHERE Id = :dbtGrant.Id].Status__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Notification__c], 'Still one combined notification.');
    }

    @IsTest
    static void documentsComeBackPerApplicantWithHostAndProposalDocuments() {
        Fixture f = createFixture(true);
        // second applicant (Team Lead PI) - listed first
        Contact lead = new Contact(LastName = 'LeadPI', FirstName = 'Team', Email = 'lead@example.com');
        insert lead;
        Applicant_Proposal_Association__c leadApa = new Applicant_Proposal_Association__c(
            Proposal__c = f.proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'
        );
        insert leadApa;
        update new Applicant_Proposal_Association__c(Id = f.apa.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI');
        insert new User_Documents__c(
            Applicant_Proposal_Association__c = leadApa.Id, User_Document_Name__c = 'CV / Curriculum Vitae', Upload_Status__c = 'Submitted/Uploaded',
            URL__c = 'https://example.com/cv/lead-cv.pdf'
        );
        insert new Patents__c(Applicant_Proposal_Association__c = leadApa.Id, Title__c = 'Lead patent', Upload_Status__c = 'Submitted/Uploaded');
        Account host = new Account(Name = 'Host Institution V2');
        insert host;
        insert new Applicant_Host_Association__c(Proposal__c = f.proposal.Id, Host__c = host.Id);
        insert new Account_Document__c(Account__c = host.Id, Document_Name__c = 'PAN Card', Document_status__c = 'Uploaded');
        insert new User_Documents__c(
            Proposal__c = f.proposal.Id, Documen_type__c = 'MoU between institutions', Upload_Status__c = 'Pending',
            Interview_Status__c = 'Pre-Interview'
        );
        // not Pre-Interview -> not listed under Proposal Documents
        insert new User_Documents__c(
            Proposal__c = f.proposal.Id, Documen_type__c = 'Award document', Upload_Status__c = 'Pending',
            Interview_Status__c = 'Post Schedule'
        );

        InterviewDocumentsV2Controller.ResultWrapper result = InterviewDocumentsV2Controller.getInterviewDocuments(f.proposal.Id);

        Assert.areEqual(2, result.applicants.size(), 'One column per applicant.');
        Assert.areEqual('Team LeadPI', result.applicants[0].contactName, 'Team Lead PI first.');
        Assert.areEqual(1, result.applicants[0].cvDocuments.size());
        Assert.areEqual('https://example.com/cv/lead-cv.pdf', result.applicants[0].cvDocuments[0].url, 'CV link comes from URL__c.');
        Assert.areEqual(1, result.applicants[0].patents.size());
        Assert.areEqual('Test Applicant', result.applicants[1].contactName);
        Assert.areEqual(1, result.applicants[1].publications.size());
        Assert.areEqual(1, result.applicants[1].otherGrants.size());
        Assert.areEqual(0, result.applicants[1].cvDocuments.size());
        Assert.areEqual(1, result.accountDocuments.size());
        Assert.areEqual(1, result.proposalDocuments.size());
        Assert.areEqual('MoU between institutions', result.proposalDocuments[0].name);
    }

    @IsTest
    static void proposalLevelDocumentsCanBeSentBackAndTheLeadIsNotified() {
        Fixture f = createFixture(false);
        update new Applicant_Proposal_Association__c(Id = f.apa.Id, PI_Role__c = 'Team Lead PI');
        User_Documents__c proposalDoc = new User_Documents__c(
            Proposal__c = f.proposal.Id, Documen_type__c = 'Letter of support', Upload_Status__c = 'Submitted/Uploaded',
            Interview_Status__c = 'Pre-Interview'
        );
        insert proposalDoc;
        Test.setMock(HttpCalloutMock.class, new OkMock());

        Test.startTest();
        InterviewDocumentsV2Controller.NotifyResult result = InterviewDocumentsV2Controller.notifyApplicant(
            f.proposal.Id, new Map<String, String>{ String.valueOf(proposalDoc.Id) => 'Please sign' }
        );
        Test.stopTest();

        Assert.areEqual(1, result.documentCount);
        Assert.areEqual('Re-Submit', [SELECT Upload_Status__c FROM User_Documents__c WHERE Id = :proposalDoc.Id].Upload_Status__c);
        Assert.areEqual(f.applicant.Id, [SELECT Contact__c FROM Notification__c LIMIT 1].Contact__c);
    }

    @IsTest
    static void emptyResultForMissingProposal() {
        InterviewDocumentsV2Controller.ResultWrapper result = InterviewDocumentsV2Controller.getInterviewDocuments(null);
        Assert.areEqual(0, result.applicants.size());
    }

    @IsTest
    static void moveToPostInterviewUpdatesTheStage() {
        Fixture f = createFixture(true);
        InterviewDocumentsV2Controller.moveToPostInterview(f.proposal.Id);
        Assert.areEqual('Post-Interview', [SELECT Interview_Stage__c FROM Proposal__c WHERE Id = :f.proposal.Id].Interview_Stage__c);
    }
}