@IsTest
private class AwardLetterControllerTest {

    private static void attach(Id proposalId, String title, String extension) {
        ContentVersion version = new ContentVersion(
            Title = title, PathOnClient = title + '.' + extension, VersionData = Blob.valueOf('test')
        );
        insert version;
        Id documentId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id].ContentDocumentId;
        insert new ContentDocumentLink(ContentDocumentId = documentId, LinkedEntityId = proposalId, ShareType = 'V');
    }

    @IsTest
    static void returnsOnlyAwardLetterPdfs() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        attach(proposal.Id, 'Signed Award Letter 2026', 'pdf');
        attach(proposal.Id, 'Award Letter draft', 'docx');
        attach(proposal.Id, 'Budget sheet', 'pdf');

        List<String> ids = AwardLetterController.getAwardLetterDocumentIds(proposal.Id);
        System.assertEquals(1, ids.size());
    }

    @IsTest
    static void returnsEmptyWhenNoLetterOrNoProposal() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        System.assert(AwardLetterController.getAwardLetterDocumentIds(proposal.Id).isEmpty());
        System.assert(AwardLetterController.getAwardLetterDocumentIds(null).isEmpty());
    }
}