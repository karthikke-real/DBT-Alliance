/**
 * @description REST API returning the "Notes & Attachments" (Files) linked to a Proposal record.
 *              Source: ContentDocumentLink.LinkedEntityId = proposalId -> latest ContentVersion.
 *              Enhanced Notes (FileType = SNOTE) are flagged with isNote = true.
 */
@RestResource(urlMapping='/InstitutionProposalNotesAttachmentsAPI/*')
global without sharing class InstitutionProposalNotesAttachmentsAPI {

    private static final String NOTE_FILE_TYPE = 'SNOTE';

    @HttpGet
    global static ResponseWrapper getNotesAndAttachments() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            String proposalIdParam = req.params.get('proposalId');

            if (String.isBlank(proposalIdParam)) {
                response.success = false;
                response.message = 'proposalId is required.';
                return response;
            }

            Id proposalRecordId;
            try {
                proposalRecordId = (Id) proposalIdParam;
                if (proposalRecordId.getSObjectType() != Proposal__c.SObjectType) {
                    response.success = false;
                    response.message = 'Invalid proposalId: not a Proposal Id.';
                    return response;
                }
            } catch (Exception e) {
                response.success = false;
                response.message = 'Invalid proposalId format.';
                return response;
            }

            // Step 1: files linked to the proposal.
            Set<Id> documentIds = new Set<Id>();
            for (ContentDocumentLink cdl : [
                SELECT ContentDocumentId
                FROM ContentDocumentLink
                WHERE LinkedEntityId = :proposalRecordId
            ]) {
                documentIds.add(cdl.ContentDocumentId);
            }

            List<FileItem> files = new List<FileItem>();

            if (!documentIds.isEmpty()) {
                // Step 2: latest version of each document, newest first.
                List<ContentDocument> documents = [
                    SELECT Id, Title, FileExtension, FileType, ContentSize, CreatedDate,
                           LastModifiedDate, CreatedBy.Name, LatestPublishedVersionId
                    FROM ContentDocument
                    WHERE Id IN :documentIds
                    ORDER BY CreatedDate DESC
                ];

                // Step 3: public view/download links for those versions.
                Map<Id, ContentDistribution> versionToDistribution = getOrCreateDistributions(documents);

                for (ContentDocument cd : documents) {
                    FileItem item = new FileItem();
                    item.contentDocumentId = cd.Id;
                    item.contentVersionId  = cd.LatestPublishedVersionId;
                    item.title             = cd.Title;
                    item.fileExtension     = cd.FileExtension;
                    item.fileType          = cd.FileType;
                    item.sizeInBytes       = cd.ContentSize;
                    item.isNote            = cd.FileType == NOTE_FILE_TYPE;
                    ContentDistribution dist = versionToDistribution.get(cd.LatestPublishedVersionId);
                    item.viewUrl           = dist != null ? dist.DistributionPublicUrl : null;
                    item.downloadUrl       = dist != null ? dist.ContentDownloadUrl : null;
                    item.createdBy         = cd.CreatedBy.Name;
                    item.createdDate       = cd.CreatedDate;
                    item.lastModifiedDate  = cd.LastModifiedDate;
                    files.add(item);
                }
            }

            response.success = true;
            response.message = 'Notes and attachments retrieved successfully.';
            response.data    = files;
            return response;

        } catch (Exception e) {
            response.success = false;
            response.message = 'Error: ' + e.getMessage();
            return response;
        }
    }

    // Reuses an existing ContentDistribution per latest ContentVersion, creating the missing ones
    // (no expiry, view-in-browser allowed). Failures are skipped so one bad file can't break the list.
    private static Map<Id, ContentDistribution> getOrCreateDistributions(List<ContentDocument> documents) {
        Set<Id> versionIds = new Set<Id>();
        Map<Id, String> versionToTitle = new Map<Id, String>();
        for (ContentDocument cd : documents) {
            versionIds.add(cd.LatestPublishedVersionId);
            versionToTitle.put(cd.LatestPublishedVersionId, cd.Title);
        }

        Map<Id, ContentDistribution> result = new Map<Id, ContentDistribution>();
        for (ContentDistribution existing : [
            SELECT Id, ContentVersionId, DistributionPublicUrl, ContentDownloadUrl
            FROM ContentDistribution
            WHERE ContentVersionId IN :versionIds
        ]) {
            if (!result.containsKey(existing.ContentVersionId)) {
                result.put(existing.ContentVersionId, existing);
            }
        }

        List<ContentDistribution> toInsert = new List<ContentDistribution>();
        for (Id versionId : versionIds) {
            if (!result.containsKey(versionId)) {
                toInsert.add(new ContentDistribution(
                    Name = versionToTitle.get(versionId),
                    ContentVersionId = versionId,
                    PreferencesAllowViewInBrowser = true,
                    PreferencesNotifyOnVisit = false
                ));
            }
        }

        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false);
            // Re-query: the public URLs are only populated after insert.
            for (ContentDistribution created : [
                SELECT Id, ContentVersionId, DistributionPublicUrl, ContentDownloadUrl
                FROM ContentDistribution
                WHERE ContentVersionId IN :versionIds
            ]) {
                if (!result.containsKey(created.ContentVersionId)) {
                    result.put(created.ContentVersionId, created);
                }
            }
        }
        return result;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global List<FileItem> data;
    }

    global class FileItem {
        global String contentDocumentId;
        global String contentVersionId;  // latest version, e.g. for /sfc/servlet.shepherd/version/download/<id>
        global String title;
        global String fileExtension;
        global String fileType;
        global Integer sizeInBytes;
        global Boolean isNote;           // true for enhanced Notes (SNOTE)
        global String viewUrl;           // public preview page (ContentDistribution.DistributionPublicUrl)
        global String downloadUrl;       // direct download (ContentDistribution.ContentDownloadUrl)
        global String createdBy;
        global Datetime createdDate;
        global Datetime lastModifiedDate;
    }
}