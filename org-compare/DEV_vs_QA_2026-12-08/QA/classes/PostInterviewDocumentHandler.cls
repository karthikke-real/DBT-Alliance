/*
 * When a Proposal moves to 'Award', adds the documents listed in Post_Interview_Document__mdt to the proposal's
 * Notes & Attachments: one file per metadata record, named Document_Name__c, with the content of the file behind
 * Document_URL__c. The URL must be a public link (Content Delivery, ".../sfc/p/.../a/...") of a file in this org.
 * A proposal that already has a file with that name does not get it again.
 */
public without sharing class PostInterviewDocumentHandler {

    public class Config {
        public String name;
        public String url;
        public Config(String name, String url) {
            this.name = name;
            this.url = url;
        }
    }

    // Custom metadata records cannot be created in tests.
    @TestVisible private static List<Config> configOverride;

    public static List<Config> configs() {
        if (configOverride != null) {
            return configOverride;
        }
        List<Config> result = new List<Config>();
        for (Post_Interview_Document__mdt record : Post_Interview_Document__mdt.getAll().values()) {
            if (String.isNotBlank(record.Document_Name__c) && String.isNotBlank(record.Document_URL__c)) {
                result.add(new Config(record.Document_Name__c.trim(), record.Document_URL__c.trim()));
            }
        }
        return result;
    }

    public static Set<String> documentNames() {
        Set<String> names = new Set<String>();
        for (Config config : configs()) {
            names.add(config.name);
        }
        return names;
    }

    // after update: proposals whose Proposal_Status__c has just become 'Award'
    public static void onAward(List<Proposal__c> newRecords, Map<Id, Proposal__c> oldMap) {
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c proposal : newRecords) {
            if (proposal.Proposal_Status__c == 'Award' && oldMap.get(proposal.Id).Proposal_Status__c != 'Award') {
                proposalIds.add(proposal.Id);
            }
        }
        if (!proposalIds.isEmpty() && !configs().isEmpty()) {
            System.enqueueJob(new CreateDocuments(proposalIds));
        }
    }

    // File contents are handled outside the trigger transaction, so a bad link never blocks the move to Award.
    public class CreateDocuments implements Queueable {
        private Set<Id> proposalIds;
        public CreateDocuments(Set<Id> proposalIds) {
            this.proposalIds = proposalIds;
        }
        public void execute(QueueableContext context) {
            create(proposalIds);
        }
    }

    public static void create(Set<Id> proposalIds) {
        List<Config> wanted = configs();
        Map<String, ContentVersion> sourceByUrl = sourceFiles(wanted);

        Set<String> existing = new Set<String>();
        for (ContentDocumentLink link : [
            SELECT LinkedEntityId, ContentDocument.Title FROM ContentDocumentLink WHERE LinkedEntityId IN :proposalIds
        ]) {
            existing.add(link.LinkedEntityId + '|' + link.ContentDocument.Title);
        }

        List<ContentVersion> files = new List<ContentVersion>();
        for (Id proposalId : proposalIds) {
            for (Config config : wanted) {
                ContentVersion source = sourceByUrl.get(config.url);
                if (source == null) {
                    System.debug(LoggingLevel.ERROR, 'Post Interview Document "' + config.name + '": no file found for ' + config.url);
                    continue;
                }
                if (!existing.add(proposalId + '|' + config.name)) {
                    continue;
                }
                String extension = String.isBlank(source.FileExtension) ? '' : '.' + source.FileExtension;
                files.add(new ContentVersion(
                    Title = config.name,
                    PathOnClient = config.name.removeEndIgnoreCase(extension) + extension,
                    VersionData = source.VersionData,
                    FirstPublishLocationId = proposalId
                ));
            }
        }
        if (!files.isEmpty()) {
            insert files;
        }
    }

    // URL -> the file version it is the public link of. The segment after "/a/" is the ContentDistribution Id without its "05D" prefix.
    private static Map<String, ContentVersion> sourceFiles(List<Config> wanted) {
        Pattern linkPattern = Pattern.compile('/sfc/p/[^/]+/a/([A-Za-z0-9]{12})/');
        Set<String> distributionIds = new Set<String>();
        for (Config config : wanted) {
            Matcher match = linkPattern.matcher(config.url);
            if (match.find()) {
                distributionIds.add('05D' + match.group(1));
            }
        }
        Map<String, Id> versionByUrl = new Map<String, Id>();
        if (!distributionIds.isEmpty()) {
            for (ContentDistribution distribution : [
                SELECT ContentVersionId, DistributionPublicUrl FROM ContentDistribution WHERE Id IN :distributionIds
            ]) {
                versionByUrl.put(distribution.DistributionPublicUrl, distribution.ContentVersionId);
            }
        }
        Map<Id, ContentVersion> versions = new Map<Id, ContentVersion>([
            SELECT Id, FileExtension, VersionData FROM ContentVersion WHERE Id IN :versionByUrl.values()
        ]);
        Map<String, ContentVersion> result = new Map<String, ContentVersion>();
        for (Config config : wanted) {
            Id versionId = versionByUrl.get(config.url);
            if (versionId != null && versions.containsKey(versionId)) {
                result.put(config.url, versions.get(versionId));
            }
        }
        return result;
    }
}