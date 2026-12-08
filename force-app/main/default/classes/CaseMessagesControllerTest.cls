@IsTest
private class CaseMessagesControllerTest {

    // Unique tokens so assertions target our own records, not any rows created
    // by org automation (Flows / triggers) on Case or Case_Message__c.
    // Body__c is a rich-text (long text) field and cannot be filtered in SOQL,
    // so we match it in-memory.
    private static final String INBOUND_TOKEN = 'CMTEST-inbound-move-the-interview';
    private static final String REPLY_TOKEN = 'CMTEST-reply-2-to-5-pm';

    @TestSetup
    static void setup() {
        Committee_Master__c cm = new Committee_Master__c(
            First_Name__c = 'Test',
            Last_Name__c = 'Reviewer',
            Organisation_Name__c = 'NII New Delhi'
        );
        insert cm;

        Case c = new Case(
            Subject = 'Interview Reschedule',
            Committee_Master__c = cm.Id
        );
        insert c;

        insert new Case_Message__c(
            Case__c = c.Id,
            Body__c = '<p>' + INBOUND_TOKEN + '</p>',
            Sender_Type__c = CaseMessagesController.SENDER_TYPE_COMMITTEE,
            Direction__c = CaseMessagesController.DIRECTION_INBOUND,
            Sent_DateTime__c = System.now().addHours(-1),
            Is_Read__c = false
        );
    }

    private static CaseMessagesController.Message wrapperByToken(
        CaseMessagesController.Conversation conv, String token
    ) {
        for (CaseMessagesController.Message m : conv.messages) {
            if (m.body != null && m.body.contains(token)) {
                return m;
            }
        }
        return null;
    }

    private static Case_Message__c storedByToken(Id caseId, String token) {
        for (Case_Message__c m : [
            SELECT Id, Body__c, Is_Read__c, Read_DateTime__c,
                   Read_By_Committee__c, Read_By_Committee_DateTime__c,
                   Direction__c, Sender_Type__c, Sender_User__c
            FROM Case_Message__c
            WHERE Case__c = :caseId
        ]) {
            if (m.Body__c != null && m.Body__c.contains(token)) {
                return m;
            }
        }
        return null;
    }

    @IsTest
    static void getConversation_returnsMessagesAndMarksRead() {
        Case c = [SELECT Id FROM Case LIMIT 1];

        Test.startTest();
        CaseMessagesController.Conversation conv =
            CaseMessagesController.getConversation(c.Id, true);
        Test.stopTest();

        CaseMessagesController.Message inbound = wrapperByToken(conv, INBOUND_TOKEN);
        System.assertNotEquals(null, inbound, 'seeded inbound message should be returned');
        System.assertEquals('Test Reviewer', inbound.senderName,
            'inbound sender name should come from Committee Master');
        System.assertEquals(true, inbound.inbound, 'message should be inbound');
        System.assertEquals(true, inbound.isRead, 'inbound message flagged read');
        System.assertEquals('NII New Delhi', conv.committeeMemberOrg);

        Case_Message__c stored = storedByToken(c.Id, INBOUND_TOKEN);
        System.assertNotEquals(null, stored);
        System.assertEquals(true, stored.Is_Read__c);
        System.assertNotEquals(null, stored.Read_DateTime__c);
    }

    @IsTest
    static void getConversation_skipsMarkReadWhenFalse() {
        Case c = [SELECT Id FROM Case LIMIT 1];

        Test.startTest();
        CaseMessagesController.getConversation(c.Id, false);
        Test.stopTest();

        Case_Message__c stored = storedByToken(c.Id, INBOUND_TOKEN);
        System.assertNotEquals(null, stored);
        System.assertEquals(false, stored.Is_Read__c, 'seeded inbound message should stay unread');
    }

    @IsTest
    static void sendReply_insertsOutboundAndMovesStatus() {
        Case c = [SELECT Id FROM Case LIMIT 1];
        Integer before = [SELECT COUNT() FROM Case_Message__c WHERE Case__c = :c.Id];

        Test.startTest();
        CaseMessagesController.Conversation conv =
            CaseMessagesController.sendReply(c.Id, '<p>' + REPLY_TOKEN + '</p>');
        Test.stopTest();

        Integer afterCount = [SELECT COUNT() FROM Case_Message__c WHERE Case__c = :c.Id];
        System.assertEquals(before + 1, afterCount, 'exactly one reply should be inserted');

        CaseMessagesController.Message reply = wrapperByToken(conv, REPLY_TOKEN);
        System.assertNotEquals(null, reply, 'reply should be in the returned conversation');
        System.assertEquals(false, reply.inbound, 'reply should be outbound');

        Case reloaded = [
            SELECT Status, Last_Message__c, Sender_Type__c, Last_Message_DateTime__c
            FROM Case WHERE Id = :c.Id
        ];
        System.assertEquals(CaseMessagesController.CASE_STATUS_IN_PROGRESS, reloaded.Status);
        System.assertEquals(CaseMessagesController.SENDER_TYPE_GRANT_TEAM, reloaded.Sender_Type__c);
        System.assert(reloaded.Last_Message__c.contains(REPLY_TOKEN),
            'preview should be stripped of HTML and contain the reply text');
        System.assertNotEquals(null, reloaded.Last_Message_DateTime__c);

        Case_Message__c outbound = storedByToken(c.Id, REPLY_TOKEN);
        System.assertNotEquals(null, outbound);
        System.assertEquals(CaseMessagesController.SENDER_TYPE_GRANT_TEAM, outbound.Sender_Type__c);
        System.assertEquals(CaseMessagesController.DIRECTION_OUTBOUND, outbound.Direction__c);
        System.assertEquals(UserInfo.getUserId(), outbound.Sender_User__c);
        System.assertEquals(false, outbound.Is_Read__c, 'outbound is not "read by Grant Team"');
        System.assertEquals(false, outbound.Read_By_Committee__c, 'not seen by committee yet');
        System.assertEquals(false, reply.readByCommittee, 'wrapper reflects unseen state');
    }

    @IsTest
    static void markReadByCommittee_flagsOutboundMessages() {
        Case c = [SELECT Id FROM Case LIMIT 1];
        CaseMessagesController.sendReply(c.Id, '<p>' + REPLY_TOKEN + '</p>');

        Test.startTest();
        Integer updated = CaseMessagesController.markReadByCommittee(c.Id);
        Integer updatedAgain = CaseMessagesController.markReadByCommittee(c.Id);
        Test.stopTest();

        System.assert(updated >= 1, 'at least our outbound reply is marked seen');
        System.assertEquals(0, updatedAgain, 'already-seen messages are not re-updated');

        Case_Message__c outbound = storedByToken(c.Id, REPLY_TOKEN);
        System.assertEquals(true, outbound.Read_By_Committee__c);
        System.assertNotEquals(null, outbound.Read_By_Committee_DateTime__c);

        Case_Message__c inbound = storedByToken(c.Id, INBOUND_TOKEN);
        System.assertEquals(false, inbound.Read_By_Committee__c,
            'inbound (from committee) is not touched');
    }

    @IsTest
    static void markReadByCommittee_nullCaseThrows() {
        Boolean threw = false;
        try {
            CaseMessagesController.markReadByCommittee(null);
        } catch (Exception e) {
            threw = true;
        }
        System.assertEquals(true, threw);
    }

    @IsTest
    static void sendReply_blankBodyThrows() {
        Case c = [SELECT Id FROM Case LIMIT 1];

        Test.startTest();
        Boolean threw = false;
        try {
            CaseMessagesController.sendReply(c.Id, '<p><br></p>');
        } catch (Exception e) {
            threw = true;
        }
        Test.stopTest();

        System.assertEquals(true, threw, 'blank reply should be rejected');
    }

    @IsTest
    static void getConversation_nullCaseThrows() {
        Boolean threw = false;
        try {
            CaseMessagesController.getConversation(null, false);
        } catch (Exception e) {
            threw = true;
        }
        System.assertEquals(true, threw, 'null Case Id should be rejected');
    }
}