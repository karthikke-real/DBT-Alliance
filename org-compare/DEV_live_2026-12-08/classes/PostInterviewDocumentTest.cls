// Documents from Post_Interview_Document__mdt: added to a proposal that moves to Award, and attached in the Award "Send Email" popup.
@IsTest
private class PostInterviewDocumentTest {

    private static String publicLink() {
        ContentVersion source = new ContentVersion(Title = 'Source file', PathOnClient = 'source.pdf', VersionData = Blob.valueOf('%PDF-1.4 test'));
        insert source;
        ContentDistribution distribution = new ContentDistribution(Name = 'Source link', ContentVersionId = source.Id);
        insert distribution;
        return [SELECT DistributionPublicUrl FROM ContentDistribution WHERE Id = :distribution.Id].DistributionPublicUrl;
    }

    private static Proposal__c proposal() {
        Proposal__c record = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Post interview documents');
        insert record;
        return record;
    }

    private static List<ContentDocumentLink> files(Id proposalId) {
        return [SELECT ContentDocumentId, ContentDocument.Title, ContentDocument.FileExtension FROM ContentDocumentLink WHERE LinkedEntityId = :proposalId];
    }

    @IsTest static void movingToAwardAddsTheDocumentsOnceAndTheEmailAttachesThem() {
        String url = publicLink();
        PostInterviewDocumentHandler.configOverride = new List<PostInterviewDocumentHandler.Config>{
            new PostInterviewDocumentHandler.Config('Guidelines', url),
            new PostInterviewDocumentHandler.Config('PDF_1', url)
        };
        Proposal__c record = proposal();

        Test.startTest();
        update new Proposal__c(Id = record.Id, Proposal_Status__c = 'Award');
        Test.stopTest();

        Set<String> titles = new Set<String>();
        for (ContentDocumentLink link : files(record.Id)) {
            if (PostInterviewDocumentHandler.documentNames().contains(link.ContentDocument.Title)) {
                titles.add(link.ContentDocument.Title);
                System.assertEquals('pdf', link.ContentDocument.FileExtension);
            }
        }
        System.assertEquals(new Set<String>{ 'Guidelines', 'PDF_1' }, titles);

        Integer before = files(record.Id).size();
        PostInterviewDocumentHandler.create(new Set<Id>{ record.Id });
        System.assertEquals(before, files(record.Id).size(), 'Not added twice.');

        SendAwardEmailController.EmailDefaults defaults = SendAwardEmailController.getEmailDefaults(record.Id);
        System.assertEquals(2, defaults.postInterviewDocuments.size());
    }

    @IsTest static void aLinkThatIsNotAFileHereDoesNotBlockTheAward() {
        PostInterviewDocumentHandler.configOverride = new List<PostInterviewDocumentHandler.Config>{
            new PostInterviewDocumentHandler.Config('Guidelines', 'https://example.invalid/nothing.pdf')
        };
        Proposal__c record = proposal();
        Test.startTest();
        update new Proposal__c(Id = record.Id, Proposal_Status__c = 'Award');
        Test.stopTest();
        System.assertEquals('Award', [SELECT Proposal_Status__c FROM Proposal__c WHERE Id = :record.Id].Proposal_Status__c);
        System.assertEquals(0, SendAwardEmailController.getEmailDefaults(record.Id).postInterviewDocuments.size());
    }
}