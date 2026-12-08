// Pre-Interview Docs "Return": comments are appended (comma separated) and the documentation is marked Returned.
@IsTest
private class PreInterviewReturnCommentTest {

    private static Id createProposal() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Return comment test');
        insert proposal;
        return proposal.Id;
    }

    private static Proposal__c reload(Id proposalId) {
        return [SELECT Pre_Interview_Doc_Return_Comment__c, Pre_Interview_Documentation_Verified__c
                FROM Proposal__c WHERE Id = :proposalId];
    }

    private static Boolean isRejected(Id proposalId, String comment) {
        try {
            InterviewDocumentsV2Controller.returnPreInterviewDocumentation(proposalId, comment);
            return false;
        } catch (AuraHandledException e) {
            return true;
        }
    }

    @IsTest static void firstCommentIsSavedAndLaterOnesAreAppended() {
        Id proposalId = createProposal();
        System.assertEquals(null, InterviewDocumentsV2Controller.getPreInterviewReturnComment(proposalId));

        Test.startTest();
        InterviewDocumentsV2Controller.returnPreInterviewDocumentation(proposalId, '  Upload a signed copy  ');
        System.assertEquals('Upload a signed copy', reload(proposalId).Pre_Interview_Doc_Return_Comment__c);
        System.assertEquals('Returned', reload(proposalId).Pre_Interview_Documentation_Verified__c);

        InterviewDocumentsV2Controller.returnPreInterviewDocumentation(proposalId, 'Date is missing, please add it');
        Test.stopTest();

        System.assertEquals('Upload a signed copy, Date is missing, please add it',
            InterviewDocumentsV2Controller.getPreInterviewReturnComment(proposalId));
    }

    @IsTest static void aBlankCommentChangesNothing() {
        Id proposalId = createProposal();
        System.assert(isRejected(proposalId, '   '));
        System.assert(isRejected(proposalId, null));
        System.assert(isRejected(null, 'Comment'));
        System.assertEquals(null, reload(proposalId).Pre_Interview_Doc_Return_Comment__c);
        System.assertNotEquals('Returned', reload(proposalId).Pre_Interview_Documentation_Verified__c);
    }

    @IsTest static void commentsBeyondTheFieldLengthAreRejected() {
        Id proposalId = createProposal();
        Integer maxLength = Proposal__c.Pre_Interview_Doc_Return_Comment__c.getDescribe().getLength();
        update new Proposal__c(Id = proposalId, Pre_Interview_Doc_Return_Comment__c = 'a'.repeat(maxLength - 5));
        System.assert(isRejected(proposalId, 'too long'));
        System.assertEquals(maxLength - 5, reload(proposalId).Pre_Interview_Doc_Return_Comment__c.length());
    }
}