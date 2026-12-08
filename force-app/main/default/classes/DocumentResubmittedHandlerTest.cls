@IsTest
private class DocumentResubmittedHandlerTest {

    private class Fixture {
        Proposal__c proposal;
        Applicant_Proposal_Association__c apa;
    }

    private static Fixture createFixture(Boolean withTeamMember) {
        Fixture f = new Fixture();
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Grants_Team_Members__c member;
        if (withTeamMember) {
            member = new Grants_Team_Members__c(Yearly_Scheme__c = scheme.Id, User__c = UserInfo.getUserId());
            insert member;
        }
        f.proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert f.proposal;
        // The proposal's Grants Members are the ones behind its Grants_Team_Response__c records (normally
        // created when the proposal is inserted) - make sure the member has one.
        if (withTeamMember && [SELECT COUNT() FROM Grants_Team_Response__c WHERE Proposal__c = :f.proposal.Id] == 0) {
            insert new Grants_Team_Response__c(Proposal__c = f.proposal.Id, Grants_Team_Members__c = member.Id);
        }
        Contact applicant = new Contact(LastName = 'Applicant', Email = 'applicant@example.com');
        insert applicant;
        f.apa = new Applicant_Proposal_Association__c(Proposal__c = f.proposal.Id, Contact__c = applicant.Id, Is_Coordinator__c = true);
        insert f.apa;
        return f;
    }

    private static Publications__c publication(Fixture f, String title, String status) {
        Publications__c pub = new Publications__c(Applicant_Proposal_Association__c = f.apa.Id, Title__c = title, Status__c = status);
        insert pub;
        return pub;
    }

    @IsTest
    static void aDocumentHandedBackAfterAReSubmitRequestNotifiesTheGrantsTeamOnce() {
        Fixture f = createFixture(true);
        Publications__c pub = publication(f, 'A publication', 'Re-Submit');
        DocumentResubmittedHandler.sentCount = 0;

        Test.startTest();
        update new Publications__c(Id = pub.Id, Status__c = 'Submitted/uploaded');
        Test.stopTest();

        Assert.areEqual(1, DocumentResubmittedHandler.sentCount, 'One notification for the one re-submitted document.');
    }

    @IsTest
    static void userDocumentsAndPatentsAreCoveredToo() {
        Fixture f = createFixture(true);
        User_Documents__c doc = new User_Documents__c(
            Applicant_Proposal_Association__c = f.apa.Id, User_Document_Name__c = 'Passport', Upload_Status__c = 'Re-Submit'
        );
        insert doc;
        Patents__c patent = new Patents__c(Applicant_Proposal_Association__c = f.apa.Id, Title__c = 'A patent', Upload_Status__c = 'Re-Submit');
        insert patent;
        DocumentResubmittedHandler.sentCount = 0;

        Test.startTest();
        update new User_Documents__c(Id = doc.Id, Upload_Status__c = 'Submitted/Uploaded');
        update new Patents__c(Id = patent.Id, Upload_Status__c = 'Submitted/uploaded');
        Test.stopTest();

        Assert.areEqual(2, DocumentResubmittedHandler.sentCount);
    }

    @IsTest
    static void otherStatusChangesDoNotNotify() {
        Fixture f = createFixture(true);
        Publications__c pending = publication(f, 'Pending one', 'Pending');
        Publications__c sentBack = publication(f, 'Sent back', 'Re-Submit');
        DocumentResubmittedHandler.sentCount = 0;

        Test.startTest();
        update new Publications__c(Id = pending.Id, Status__c = 'Submitted/uploaded'); // first submission, not a re-submission
        update new Publications__c(Id = sentBack.Id, Status__c = 'Approved');          // reviewer approved it
        Test.stopTest();

        Assert.areEqual(0, DocumentResubmittedHandler.sentCount);
    }

    @IsTest
    static void noGrantsTeamMembersMeansNoNotification() {
        Fixture f = createFixture(false);
        Publications__c pub = publication(f, 'A publication', 'Re-Submit');
        DocumentResubmittedHandler.sentCount = 0;

        Test.startTest();
        update new Publications__c(Id = pub.Id, Status__c = 'Submitted/uploaded');
        Test.stopTest();

        Assert.areEqual(0, DocumentResubmittedHandler.sentCount);
    }

    @IsTest
    static void manyDocumentsInOneTransactionAreSummarisedPerProposal() {
        Fixture f = createFixture(true);
        List<Publications__c> pubs = new List<Publications__c>();
        for (Integer i = 0; i < 12; i++) {
            pubs.add(new Publications__c(Applicant_Proposal_Association__c = f.apa.Id, Title__c = 'Pub ' + i, Status__c = 'Re-Submit'));
        }
        insert pubs;
        DocumentResubmittedHandler.sentCount = 0;

        Test.startTest();
        for (Publications__c pub : pubs) {
            pub.Status__c = 'Submitted/uploaded';
        }
        update pubs;
        Test.stopTest();

        Assert.areEqual(1, DocumentResubmittedHandler.sentCount, 'More than the per-transaction budget -> one summary for the proposal.');
    }

    @IsTest
    static void membersOfTheSchemeButNotAssignedToTheProposalAreNotNotified() {
        Fixture f = createFixture(true);
        delete [SELECT Id FROM Grants_Team_Response__c WHERE Proposal__c = :f.proposal.Id];
        Publications__c pub = publication(f, 'A publication', 'Re-Submit');
        DocumentResubmittedHandler.sentCount = 0;

        Test.startTest();
        update new Publications__c(Id = pub.Id, Status__c = 'Submitted/uploaded');
        Test.stopTest();

        Assert.areEqual(0, DocumentResubmittedHandler.sentCount, 'Only the Grants Members assigned to this proposal are notified.');
    }
}