// Pre-Award Declaration popup: the Return and Verified buttons.
@IsTest
private class PreAwardDeclarationReturnTest {

    private static Id createProposal() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId(),
            Project_Title__c = 'Pre-Award return test');
        insert proposal;
        return proposal.Id;
    }

    private static String status(Id proposalId) {
        return [SELECT Pre_Award_Docs_Verification_Status__c FROM Proposal__c WHERE Id = :proposalId].Pre_Award_Docs_Verification_Status__c;
    }

    @IsTest static void returnSavesTheReturnStatus() {
        Id proposalId = createProposal();
        PreAwardDeclarationController.markDocsReturned(proposalId, 'Needs correction');
        System.assertEquals('Return', status(proposalId));
    }

    @IsTest static void verifiedCanFollowAReturn() {
        Id proposalId = createProposal();
        PreAwardDeclarationController.markDocsReturned(proposalId, 'Needs correction');
        PreAwardDeclarationController.markDocsVerified(proposalId);
        System.assertEquals('Verified', status(proposalId));
    }

    @IsTest static void aProposalIsRequired() {
        try {
            PreAwardDeclarationController.markDocsReturned(null, null);
            System.assert(false, 'Expected an error.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest static void returnCommentsAreAppendedWithAComma() {
        Id proposalId = createProposal();
        PreAwardDeclarationController.markDocsReturned(proposalId, 'First');
        System.assertEquals('First', PreAwardDeclarationController.getReturnComment(proposalId));
        PreAwardDeclarationController.markDocsReturned(proposalId, 'Second');
        System.assertEquals('First, Second', PreAwardDeclarationController.getReturnComment(proposalId));
    }

    @IsTest static void aCommentThatOverflowsTheFieldIsRejected() {
        Id proposalId = createProposal();
        try {
            PreAwardDeclarationController.markDocsReturned(proposalId, 'x'.repeat(256));
            System.assert(false, 'Expected an error.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    // Return -> the applicant (coordinator APA) gets a portal notification carrying the latest comment, and the email job is queued
    @IsTest static void returnNotifiesTheApplicantWithTheLatestComment() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        Contact applicant = new Contact(LastName = 'Returned Applicant', Email = 'returned.applicant@example.invalid');
        insert applicant;
        insert new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Is_Coordinator__c = true, Notify_through_Email__c = false);

        Test.startTest();
        PreAwardDeclarationController.markDocsReturned(proposal.Id, 'First comment');
        PreAwardDeclarationController.markDocsReturned(proposal.Id, 'Latest comment');
        Test.stopTest();

        List<Notification__c> notifications = [
            SELECT Title__c, Description__c FROM Notification__c
            WHERE Contact__c = :applicant.Id AND Title__c = 'Pre-Award Declaration Returned' ORDER BY CreatedDate, Id];
        System.assertEquals(2, notifications.size());
        System.assert(notifications[1].Description__c.contains('Comment: Latest comment'), notifications[1].Description__c);
        System.assert(!notifications[1].Description__c.contains('First comment'), 'Only the latest comment is sent.');
    }

    @IsTest static void theCurrentStatusConfirmationComesFromTheApa() {
        Proposal__c proposal = new Proposal__c(Project_Title__c = 'Current status confirmation');
        insert proposal;
        Contact applicant = new Contact(LastName = 'Confirm Applicant', Email = 'confirm.applicant@example.invalid');
        insert applicant;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);
        insert apa;
        System.assertEquals(false, PreAwardDeclarationController.getPreAwardDetails(proposal.Id).confirmCurrentStatus);

        update new Applicant_Proposal_Association__c(Id = apa.Id, I_confirm_current_status__c = true);
        System.assertEquals(true, PreAwardDeclarationController.getPreAwardDetails(proposal.Id).confirmCurrentStatus);
    }
}