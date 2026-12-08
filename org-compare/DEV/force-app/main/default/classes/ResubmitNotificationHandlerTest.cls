@IsTest
private class ResubmitNotificationHandlerTest {

    private static Publications__c createPublication() {
        Proposal__c proposal = new Proposal__c();
        insert proposal;
        Contact applicant = new Contact(LastName = 'Applicant', Email = 'applicant@example.com');
        insert applicant;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Is_Coordinator__c = true
        );
        insert apa;
        Publications__c publication = new Publications__c(
            Applicant_Proposal_Association__c = apa.Id, Title__c = 'A publication', Status__c = 'Pending'
        );
        insert publication;
        return publication;
    }

    @IsTest
    static void aManualReSubmitCreatesOneApplicantNotification() {
        Publications__c publication = createPublication();

        Test.startTest();
        update new Publications__c(Id = publication.Id, Status__c = 'Re-Submit');
        Test.stopTest();

        List<Notification__c> notifications = [SELECT Title__c, Description__c, Expiry_Date__c FROM Notification__c];
        Assert.areEqual(1, notifications.size());
        Assert.isTrue(notifications[0].Title__c.contains('Re-Submit Requested'));
        Assert.isTrue(notifications[0].Description__c.contains('A publication'));
    }

    @IsTest
    static void theBypassFlagSuppressesIt() {
        Publications__c publication = createPublication();
        ResubmitNotificationHandler.bypass = true;

        Test.startTest();
        update new Publications__c(Id = publication.Id, Status__c = 'Re-Submit');
        Test.stopTest();
        ResubmitNotificationHandler.bypass = false;

        Assert.areEqual(0, [SELECT COUNT() FROM Notification__c]);
    }
}