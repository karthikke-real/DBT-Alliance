@IsTest
private class InterviewInvitationHandlerTest {

    private class OkMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{}');
            return res;
        }
    }

    private static Proposal__c createProposal(String status, String stage) {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = status, Interview_Stage__c = stage);
        insert proposal;

        Contact applicant = new Contact(LastName = 'Applicant', Email = 'applicant@example.com');
        insert applicant;
        insert new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id,
            Contact__c = applicant.Id,
            Is_Coordinator__c = true
        );
        return proposal;
    }

    private static Integer invitationJobs() {
        return [SELECT COUNT() FROM AsyncApexJob WHERE ApexClass.Name = 'InterviewInvitationQueueable'];
    }

    @IsTest
    static void newInterviewNeverSendsAnInvitationAutomatically() {
        Proposal__c proposal = createProposal('Interview', 'Interview Scheduled');
        Test.setMock(HttpCalloutMock.class, new OkMock());

        Test.startTest();
        insert new Interview__c(Proposal__c = proposal.Id, Start_Date_Time__c = Datetime.now().addDays(1), Status__c = 'Upcoming');
        // a reschedule = a second Interview on a Proposal that is already 'Interview Scheduled'
        insert new Interview__c(Proposal__c = proposal.Id, Start_Date_Time__c = Datetime.now().addDays(2), Status__c = 'Upcoming');
        Test.stopTest();

        // InterviewTrigger no longer calls the handler: invitations go out only from the "Send Email" button
        Assert.areEqual(0, invitationJobs(), 'Creating or rescheduling an Interview must not email the applicant.');
    }

    @IsTest
    static void noInvitationUnlessInterviewScheduled() {
        Proposal__c proposal = createProposal('Interview', 'Pre-Interview');
        Test.setMock(HttpCalloutMock.class, new OkMock());

        Test.startTest();
        insert new Interview__c(Proposal__c = proposal.Id, Start_Date_Time__c = Datetime.now().addDays(1), Status__c = 'Upcoming');
        Test.stopTest();

        Assert.areEqual(0, invitationJobs(), 'No invitation while the stage is not Interview Scheduled.');
    }
}