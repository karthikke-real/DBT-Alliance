// Collaborative Applications (CCG / CDG / MCG): interview-stage emails and notifications reach every
// applicant association; other schemes keep their single recipient.
@IsTest
private class CollaborativeInterviewRecipientsTest {

    private class SesMock implements HttpCalloutMock {
        Set<String> recipients = new Set<String>();
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            recipients.add(String.valueOf(((List<Object>) ((Map<String, Object>) body.get('Destination')).get('ToAddresses'))[0]));
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplates() {
        Set<String> names = new Set<String>{ 'Proposal_Invited', 'Proposal_Eligible_For_Post_Interview' };
        for (EmailTemplate existing : [SELECT DeveloperName FROM EmailTemplate WHERE DeveloperName IN :names]) {
            names.remove(existing.DeveloperName);
        }
        List<EmailTemplate> fixtures = new List<EmailTemplate>();
        for (String name : names) {
            fixtures.add(new EmailTemplate(Name = name + ' fixture', DeveloperName = name, FolderId = UserInfo.getUserId(),
                TemplateType = 'custom', IsActive = true, Subject = name, HtmlValue = '<p>{{ApplicantName}}</p>', Body = 'Test'));
        }
        // Email templates are setup records: inserted separately so the test can create other records too.
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert fixtures;
        }
    }

    // A proposal with a coordinator, a Team Lead PI and two further investigators.
    private static Proposal__c createProposal(String recordType, String stage) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Project_Title__c = 'Recipient test', Proposal_Status__c = 'Interview', Interview_Stage__c = stage);
        Test.setMock(HttpCalloutMock.class, new SesMock());
        insert proposal;
        List<Contact> people = new List<Contact>();
        for (String key : new List<String>{ 'coord', 'lead', 'member1', 'member2' }) {
            people.add(new Contact(FirstName = key, LastName = 'Recipient', Email = key + '-' + recordType.right(3) + '@example.invalid'));
        }
        insert people;
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = people[0].Id, Type__c = 'Applicant', Is_Coordinator__c = true, Notify_through_Email__c = false),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = people[1].Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = people[2].Id, Type__c = 'Applicant', PI_Role__c = 'Team PI', Notify_through_Email__c = false),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = people[3].Id, Type__c = 'Applicant', PI_Role__c = 'Co-Investigator', Notify_through_Email__c = false)
        };
        return proposal;
    }

    private static Integer notifications(String title) {
        return [SELECT count() FROM Notification__c WHERE Title__c = :title AND Contact__r.LastName = 'Recipient'];
    }

    private static void assertInvitation(String recordType, Integer expectedNotifications) {
        ensureTemplates();
        Proposal__c proposal = createProposal(recordType, 'Interview Scheduled');
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Proposal__c saved = [SELECT Proposal_Status__c, Interview_Stage__c FROM Proposal__c WHERE Id = :proposal.Id];
        System.assertEquals('Interview Interview Scheduled', saved.Proposal_Status__c + ' ' + saved.Interview_Stage__c, 'Test data');
        Test.startTest();
        System.assertEquals(1, MyEligibilityChecksController.sendInterviewInvitationEmails(new List<Id>{ proposal.Id }));
        Test.stopTest();
        System.assertEquals(expectedNotifications, notifications('Interview Invitation'));
    }

    @IsTest static void mcgNotifiesEveryApplicant() { assertInvitation('Multi_institutional_Collaborative_Grants_MCG', 4); }
    @IsTest static void ccgNotifiesEveryApplicant() { assertInvitation('Catalytic_Collaborative_Grants_CCG', 4); }
    @IsTest static void cdgNotifiesEveryApplicant() { assertInvitation('Career_Development_Grants_CDG', 4); }
    @IsTest static void fellowshipStillNotifiesOnlyTheCoordinator() { assertInvitation('Early_Career_Fellowship_Basic_ECF', 1); }

    @IsTest static void theEmailJobReachesEveryApplicant() {
        ensureTemplates();
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG', 'Pre-Interview');
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        System.enqueueJob(new EmailNotificationQueueable('POST_INTERVIEW_ELIGIBLE', new List<Id>{ proposal.Id },
            new Map<Id, String>{ proposal.Id => 'https://example.invalid/login' }, 'Proposal_Eligible_For_Post_Interview'));
        Test.stopTest();
        System.assertEquals(4, mock.recipients.size());
    }

    private static InterviewDocumentsV2Controller.NotifyResult requestResubmit(String recordType) {
        Proposal__c proposal = createProposal(recordType, 'Pre-Interview');
        User_Documents__c document = new User_Documents__c(
            Applicant_Proposal_Association__c = [SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c = :proposal.Id AND Is_Coordinator__c = true LIMIT 1].Id,
            User_Document_Name__c = 'Passport', Upload_Status__c = 'Submitted/Uploaded');
        insert document;
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        InterviewDocumentsV2Controller.NotifyResult result = InterviewDocumentsV2Controller.notifyApplicant(
            proposal.Id, new Map<String, String>{ String.valueOf(document.Id) => 'Scan is not readable' });
        Test.stopTest();
        return result;
    }

    private static Integer resubmitNotifications() {
        return [SELECT count() FROM Notification__c WHERE Title__c LIKE 'Documents to be re-submitted%' AND Contact__r.LastName = 'Recipient'];
    }

    @IsTest static void aCollaborativeResubmitRequestGoesToEveryApplicant() {
        InterviewDocumentsV2Controller.NotifyResult result = requestResubmit('Multi_institutional_Collaborative_Grants_MCG');
        System.assert(result.applicantName.endsWith('and 3 other applicant(s)'), result.applicantName);
        System.assertEquals(4, resubmitNotifications());
    }

    @IsTest static void aFellowshipResubmitRequestStillGoesToOnePerson() {
        InterviewDocumentsV2Controller.NotifyResult result = requestResubmit('Early_Career_Fellowship_Basic_ECF');
        System.assert(!result.applicantName.contains('other applicant'), result.applicantName);
        System.assertEquals(1, resubmitNotifications());
    }

    @IsTest static void aLargeSelectionIsSentInGroups() {
        List<Id> ids = new List<Id>();
        for (Integer i = 1; i <= 12; i++) {
            ids.add(Id.valueOf(Proposal__c.SObjectType.getDescribe().getKeyPrefix() + String.valueOf(i).leftPad(12, '0')));
        }
        EmailNotificationQueueable job = new EmailNotificationQueueable('INTERVIEW_INVITATION', ids, new Map<Id, String>(), 'Proposal_Invited');
        System.assertEquals(12 - EmailNotificationQueueable.APPLICANT_JOB_PROPOSALS, job.takeFirstProposals().size());
        EmailNotificationQueueable other = new EmailNotificationQueueable('REVIEWER_MAPPING_APPROVED', ids, new Map<Id, String>(), 'Proposal_Invited');
        System.assertEquals(0, other.takeFirstProposals().size());
    }

    @IsTest static void theBudgetRevisionIsMarkedSubmitted() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG', 'Post-Interview');
        Test.startTest();
        CollabBudgetRevisionCtrl.saveBudget(proposal.Id, '[]');
        Test.stopTest();
        System.assertEquals('Submitted', [SELECT Budget_Revision_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Budget_Revision_Status__c);
    }

    @IsTest static void theCollaborativeListCarriesTheNewColumns() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = createProposal('Catalytic_Collaborative_Grants_CCG', 'Pre-Interview');
        Grants_Team_Members__c member = new Grants_Team_Members__c(User__c = UserInfo.getUserId(), Yearly_Scheme__c = year.Id);
        insert member;
        insert new Grants_Team_Response__c(Proposal__c = proposal.Id, Grants_Team_Members__c = member.Id);
        update new Proposal__c(Id = proposal.Id, Pre_Interview_Documentation_Verified__c = 'Verified', DCM_Assignment_Status__c = 'Assigned');
        List<CollaborativeApplicationsController.EligibilityCheckWrapper> rows = CollaborativeApplicationsController.getMyEligibilityChecks();
        System.assertEquals(1, rows.size());
        System.assertEquals('Verified', rows[0].preInterviewDocumentationVerified);
        System.assertEquals('Assigned', rows[0].dcmAssignmentStatus);
    }
}