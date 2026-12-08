public with sharing class SendAwardEmailController {

    // Messaging.SingleEmailMessage allows 10 MB of attachments in total
    private static final Integer MAX_ATTACHMENT_BYTES = 10 * 1024 * 1024;

    public class AttachmentInfo {
        @AuraEnabled public String documentId;
        @AuraEnabled public String title;
        @AuraEnabled public String fileName;
        @AuraEnabled public Integer size;
    }

    public class EmailDefaults {
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public String toAddress;
        @AuraEnabled public String ccAddress;
        @AuraEnabled public String subject;
        @AuraEnabled public String body;
        @AuraEnabled public List<AttachmentInfo> awardLetters = new List<AttachmentInfo>();
        // the proposal's files named in Post_Interview_Document__mdt (Document_Name__c)
        @AuraEnabled public List<AttachmentInfo> postInterviewDocuments = new List<AttachmentInfo>();
    }

    // Pre-filled values for the Send Email popup: recipients, subject, body and the Award Letter PDF(s).
    // Collaborative Grants: To = Team Lead PI, CC = every other applicant association. Other schemes: To = coordinator.
    @AuraEnabled
    public static EmailDefaults getEmailDefaults(Id proposalId) {
        EmailDefaults defaults = new EmailDefaults();
        List<Proposal__c> proposals = [SELECT Proposal_Id__c, RecordType.DeveloperName FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
        if (proposals.isEmpty()) {
            throw fail('Proposal not found.');
        }
        defaults.proposalNumber = proposals[0].Proposal_Id__c;

        String applicantName = 'Applicant';
        Set<String> collaborativeTypes = CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES;
        if (collaborativeTypes.contains(proposals[0].RecordType.DeveloperName)) {
            applicantName = fillCollaborativeRecipients(proposalId, defaults);
        } else {
            for (Applicant_Proposal_Association__c apa : [
                SELECT Contact__r.Name, Contact__r.Email
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true AND Contact__c != null
                LIMIT 1
            ]) {
                defaults.toAddress = apa.Contact__r.Email;
                applicantName = apa.Contact__r.Name;
            }
        }

        defaults.subject = 'Award Letter - ' + defaults.proposalNumber;
        defaults.body = '<p>Dear ' + applicantName.escapeHtml4() + ',</p>'
            + '<p>Congratulations! Please find attached the Award Letter for your proposal '
            + String.valueOf(defaults.proposalNumber).escapeHtml4() + '.</p>'
            + '<p>Kind regards,<br/>India Alliance</p>';

        // latest version of each Award Letter PDF on the proposal, newest first
        Set<Id> documentIds = new Set<Id>();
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
        defaults.awardLetters = describeDocuments(documentIds);

        // the newest file of each Post_Interview_Document__mdt name on the proposal
        Map<String, Id> documentByName = new Map<String, Id>();
        Set<String> names = PostInterviewDocumentHandler.documentNames();
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId, ContentDocument.Title
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :proposalId
            ORDER BY ContentDocument.CreatedDate DESC
        ]) {
            String title = link.ContentDocument.Title;
            if (names.contains(title) && !documentByName.containsKey(title) && !documentIds.contains(link.ContentDocumentId)) {
                documentByName.put(title, link.ContentDocumentId);
            }
        }
        defaults.postInterviewDocuments = describeDocuments(new Set<Id>(documentByName.values()));
        return defaults;
    }

    // To = the Team Lead PI's email; CC = the email of every other applicant association (each address once).
    // Returns the name to greet. Without a Team Lead PI email, To is left for the user to fill in.
    private static String fillCollaborativeRecipients(Id proposalId, EmailDefaults defaults) {
        List<Applicant_Proposal_Association__c> team = [
            SELECT PI_Role__c, Contact__r.Name, Contact__r.Email
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Contact__c != null
            ORDER BY CreatedDate ASC
        ];
        String leadName = 'Applicant';
        Set<String> used = new Set<String>();
        for (Applicant_Proposal_Association__c apa : team) {
            if (apa.PI_Role__c == 'Team Lead PI' && String.isNotBlank(apa.Contact__r.Email)) {
                defaults.toAddress = apa.Contact__r.Email;
                leadName = apa.Contact__r.Name;
                used.add(apa.Contact__r.Email.trim().toLowerCase());
                break;
            }
        }
        List<String> others = new List<String>();
        for (Applicant_Proposal_Association__c apa : team) {
            String email = apa.Contact__r.Email;
            if (String.isNotBlank(email) && used.add(email.trim().toLowerCase())) {
                others.add(email.trim());
            }
        }
        defaults.ccAddress = String.join(others, ', ');
        return leadName;
    }

    // Name/size of files (used for the attachment chips, also for files the user uploads in the popup).
    @AuraEnabled
    public static List<AttachmentInfo> getAttachmentInfo(List<String> documentIds) {
        Set<Id> ids = new Set<Id>();
        for (String documentId : documentIds == null ? new List<String>() : documentIds) {
            ids.add((Id) documentId);
        }
        return describeDocuments(ids);
    }

    private static List<AttachmentInfo> describeDocuments(Set<Id> documentIds) {
        List<AttachmentInfo> result = new List<AttachmentInfo>();
        if (documentIds.isEmpty()) {
            return result;
        }
        Map<Id, ContentDocument> documents = new Map<Id, ContentDocument>([
            SELECT Id, Title, FileExtension, ContentSize FROM ContentDocument WHERE Id IN :documentIds
        ]);
        for (Id documentId : documentIds) {
            ContentDocument document = documents.get(documentId);
            if (document == null) {
                continue;
            }
            AttachmentInfo info = new AttachmentInfo();
            info.documentId = document.Id;
            info.title = document.Title;
            info.fileName = document.Title + (String.isBlank(document.FileExtension) ? '' : '.' + document.FileExtension);
            info.size = document.ContentSize;
            result.add(info);
        }
        return result;
    }

    @AuraEnabled
    public static String sendEmail(
        Id proposalId, String toAddresses, String ccAddresses, String bccAddresses,
        String subject, String body, List<String> documentIds
    ) {
        List<String> toList = parseAddresses(toAddresses, 'To');
        List<String> ccList = parseAddresses(ccAddresses, 'CC');
        List<String> bccList = parseAddresses(bccAddresses, 'BCC');
        if (toList.isEmpty()) {
            throw fail('Enter at least one recipient in To.');
        }
        if (String.isBlank(subject)) {
            throw fail('Subject is required.');
        }
        if (String.isBlank(body) || String.isBlank(body.stripHtmlTags().trim())) {
            throw fail('Email body is required.');
        }

        // newest version of every attached file
        Set<Id> documentIdSet = new Set<Id>();
        for (String documentId : documentIds == null ? new List<String>() : documentIds) {
            documentIdSet.add((Id) documentId);
        }
        List<ContentVersion> versions = [
            SELECT Id, ContentDocumentId, Title, FileExtension, VersionData, ContentSize
            FROM ContentVersion
            WHERE ContentDocumentId IN :documentIdSet AND IsLatest = true
        ];
        Integer totalBytes = 0;
        List<Messaging.EmailFileAttachment> attachments = new List<Messaging.EmailFileAttachment>();
        for (ContentVersion version : versions) {
            totalBytes += version.ContentSize;
            Messaging.EmailFileAttachment attachment = new Messaging.EmailFileAttachment();
            attachment.setFileName(version.Title + (String.isBlank(version.FileExtension) ? '' : '.' + version.FileExtension));
            attachment.setBody(version.VersionData);
            attachments.add(attachment);
        }
        if (totalBytes > MAX_ATTACHMENT_BYTES) {
            throw fail('Attachments are larger than the 10 MB email limit. Remove some files.');
        }

        Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
        message.setToAddresses(toList);
        if (!ccList.isEmpty()) {
            message.setCcAddresses(ccList);
        }
        if (!bccList.isEmpty()) {
            message.setBccAddresses(bccList);
        }
        message.setSubject(subject.trim());
        message.setHtmlBody(body);
        message.setSaveAsActivity(false);
        if (!attachments.isEmpty()) {
            message.setFileAttachments(attachments);
        }

        try {
            Messaging.SendEmailResult[] results = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ message });
            if (!results[0].isSuccess()) {
                throw fail('The email could not be sent: ' + results[0].getErrors()[0].getMessage());
            }
        } catch (System.EmailException e) {
            throw fail('The email could not be sent: ' + e.getMessage());
        }

        return logEmail(proposalId, toList, ccList, bccList, subject.trim(), body, documentIdSet);
    }

    // History on the proposal (EmailMessage + the attached files). A logging problem never fails an email that was already sent.
    private static String logEmail(
        Id proposalId, List<String> toList, List<String> ccList, List<String> bccList,
        String subject, String body, Set<Id> documentIds
    ) {
        try {
            EmailMessage record = new EmailMessage(
                RelatedToId = proposalId,
                Status = '3',
                Incoming = false,
                FromAddress = UserInfo.getUserEmail(),
                FromName = UserInfo.getName(),
                ToAddress = String.join(toList, '; '),
                CcAddress = String.join(ccList, '; '),
                BccAddress = String.join(bccList, '; '),
                Subject = subject,
                HtmlBody = body,
                MessageDate = System.now()
            );
            insert record;
            List<ContentDocumentLink> links = new List<ContentDocumentLink>();
            for (Id documentId : documentIds) {
                links.add(new ContentDocumentLink(ContentDocumentId = documentId, LinkedEntityId = record.Id, ShareType = 'V'));
            }
            if (!links.isEmpty()) {
                insert links;
            }
            return 'logged';
        } catch (Exception e) {
            return 'not logged: ' + e.getMessage();
        }
    }

    private static List<String> parseAddresses(String raw, String label) {
        List<String> addresses = new List<String>();
        if (String.isBlank(raw)) {
            return addresses;
        }
        Pattern emailPattern = Pattern.compile('^[A-Za-z0-9._%+\\-\']+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
        for (String part : raw.split('[,;\\s]+')) {
            String address = part.trim();
            if (String.isBlank(address)) {
                continue;
            }
            if (!emailPattern.matcher(address).matches()) {
                throw fail('"' + address + '" in ' + label + ' is not a valid email address.');
            }
            addresses.add(address);
        }
        return addresses;
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}