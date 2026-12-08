@isTest
private class RejoinDateReminderBatchTest {

    private static Service_Request__c sr(Id contactId, String type, String status, Date toDate) {
        return new Service_Request__c(Applicant__c = contactId, Request_Type__c = type, Status__c = status,
            From__c = toDate.addDays(-1), To__c = toDate, Rejoin_Date_Submitted__c = false);
    }

    @isTest
    static void createsOneNotificationOnlyForMatchingRecords() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        Service_Request__c match = sr(c.Id, 'Sickness', 'Accept', Date.today().addDays(-1));
        Service_Request__c notEnded = sr(c.Id, 'Sickness', 'Accept', Date.today());
        Service_Request__c wrongStatus = sr(c.Id, 'Maternity', 'Under Approval', Date.today().addDays(-1));
        insert new List<Service_Request__c>{ match, notEnded, wrongStatus };

        Test.startTest();
        Database.executeBatch(new RejoinDateReminderBatch(), 200);
        Test.stopTest();

        List<Notification__c> notes = [SELECT Service_Request__c, Contact__c, Description__c, Expiry_Date__c FROM Notification__c];
        System.assertEquals(Date.today().addDays(50), notes[0].Expiry_Date__c);
        System.assertEquals(1, notes.size());
        System.assertEquals(match.Id, notes[0].Service_Request__c);
        System.assertEquals(c.Id, notes[0].Contact__c);
        System.assert(notes[0].Description__c.contains('Sickness'));

        // second run must not duplicate
        new RejoinDateReminderBatch().execute(null, [SELECT Id, Applicant__c, Request_Type__c, To__c
                                                     FROM Service_Request__c WHERE Id = :match.Id]);
        System.assertEquals(1, [SELECT COUNT() FROM Notification__c]);
    }

    @isTest
    static void scheduleIsIdempotent() {
        Test.startTest();
        Id first = RejoinDateReminderBatch.scheduleDaily();
        Id second = RejoinDateReminderBatch.scheduleDaily();
        Test.stopTest();
        System.assertEquals(first, second);
    }
}