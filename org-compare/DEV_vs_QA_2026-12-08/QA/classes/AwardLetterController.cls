public with sharing class AwardLetterController {

    // ContentDocument ids of the proposal's PDF files whose name contains 'Award Letter' (latest first).
    @AuraEnabled
    public static List<String> getAwardLetterDocumentIds(Id proposalId) {
        List<String> documentIds = new List<String>();
        if (proposalId == null) {
            return documentIds;
        }
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :proposalId
              AND ContentDocument.Title LIKE '%Award Letter%'
              AND ContentDocument.FileExtension = 'pdf'
            ORDER BY ContentDocument.CreatedDate DESC
        ]) {
            documentIds.add(link.ContentDocumentId);
        }
        return documentIds;
    }
}