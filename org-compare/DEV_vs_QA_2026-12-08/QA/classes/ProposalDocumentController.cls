public with sharing class ProposalDocumentController {
    private static final Integer MAX_PAGE_SIZE = 10;
    private static final Integer DEFAULT_PAGE_SIZE = 10;

    public class ProposalPageResponse {
        @AuraEnabled public List<ProposalRow> proposals;
        @AuraEnabled public Boolean hasNext;
        @AuraEnabled public Datetime lastCreatedDate;
        @AuraEnabled public Id lastProposalId;
        public ProposalPageResponse() {
            proposals = new List<ProposalRow>();
            hasNext = false;
        }
    }

    public class ProposalRow {
    @AuraEnabled public Id proposalId;
    @AuraEnabled public String proposalIdentifier;
    @AuraEnabled public Datetime createdDate;
    @AuraEnabled public String applicantName;
    @AuraEnabled public String schemeName;
    @AuraEnabled public String proposalStatus;
    @AuraEnabled public List<DocumentRow> documents;
    @AuraEnabled public Boolean isLoading;

        public ProposalRow(Proposal__c proposal,String applicantName) {
            this.proposalId = proposal.Id;
            this.proposalIdentifier = proposal.Proposal_Id__c;
            this.createdDate = proposal.CreatedDate;
            this.applicantName = applicantName;
            this.schemeName = proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name : '';
            this.proposalStatus = proposal.Proposal_Status__c;
            this.documents = new List<DocumentRow>();
            this.isLoading = false;
        }
    }

    public class DocumentRow {
        @AuraEnabled public Id documentId;
        @AuraEnabled public String formType;
        @AuraEnabled public String documentName;
        @AuraEnabled public String documentUrl;
        @AuraEnabled public String status;
        @AuraEnabled public String objectApiName;
        //@AuraEnabled public String actionValue;
        public DocumentRow() {}
    }

    @AuraEnabled(cacheable=true)
    public static ProposalPageResponse getProposalPage(Integer pageSize,Datetime lastCreatedDate,Id lastProposalId, String searchKey) {
        pageSize = normalizePageSize(pageSize);
        Integer queryLimit = pageSize + 1;
        List<Proposal__c> proposalRecords;

        String searchPattern = '%' + (searchKey == null ? '' : searchKey.trim()) + '%';

            if (lastCreatedDate == null || lastProposalId == null) {
                proposalRecords = [
                    SELECT Id,Proposal_Id__c,CreatedDate,Proposal_Status__c,Yearly_Scheme__r.Scheme_Items__r.Name
                    FROM Proposal__c
                    WHERE Proposal_Status__c = 'Interview' AND Interview_Status__c = 'Pre-Interview' AND Proposal_Id__c LIKE :searchPattern
                    ORDER BY CreatedDate DESC,Id DESC
                    LIMIT :queryLimit
                ];
            } else {
                proposalRecords = [
                    SELECT Id,Proposal_Id__c,CreatedDate,Proposal_Status__c,Yearly_Scheme__r.Scheme_Items__r.Name
                    FROM Proposal__c
                    WHERE Proposal_Status__c = 'Interview' AND Interview_Status__c = 'Pre-Interview' AND Proposal_Id__c LIKE :searchPattern
                    AND (
                        CreatedDate < :lastCreatedDate
                        OR (CreatedDate = :lastCreatedDate AND Id < :lastProposalId)
                    )
                    ORDER BY CreatedDate DESC,Id DESC
                    LIMIT :queryLimit
                ];
            }

        ProposalPageResponse response = new ProposalPageResponse();

        if (proposalRecords.size() > pageSize) {
            response.hasNext = true;
            proposalRecords.remove(proposalRecords.size() - 1);
        }

        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c proposal : proposalRecords) {
            proposalIds.add(proposal.Id);
        }

        Map<Id,String> applicantByProposal = new Map<Id,String>();

        if (!proposalIds.isEmpty()) {
            for (Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c,Contact__r.Name
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds
                AND Is_Coordinator__c = true
            ]) {
                if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                    applicantByProposal.put(apa.Proposal__c,apa.Contact__r != null ? apa.Contact__r.Name : '');
                }
            }
        }

        for (Proposal__c proposal : proposalRecords) {
            response.proposals.add(new ProposalRow(proposal,applicantByProposal.get(proposal.Id)));
        }

        if (!proposalRecords.isEmpty()) {
            Proposal__c lastProposal = proposalRecords[proposalRecords.size() - 1];
            response.lastCreatedDate = lastProposal.CreatedDate;
            response.lastProposalId = lastProposal.Id;
        }

        return response;
    }

    @AuraEnabled(cacheable=true)
    public static List<DocumentRow> getDocumentsForProposal(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }

        List<Applicant_Proposal_Association__c> coordinatorAPAs = [
            SELECT Id, Proposal__c, Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Is_Coordinator__c = true
            LIMIT 1
        ];

        Set<Id> apaIds = new Set<Id>();

        for (Applicant_Proposal_Association__c apa : coordinatorAPAs) {
            apaIds.add(apa.Id);
        }

        List<User_Documents__c> proposalDocuments = [
            SELECT Id,
                Proposal__c,
                Applicant_Proposal_Association__c,
                User_Document_Name__c,
                URL__c,
                Upload_Status__c
            FROM User_Documents__c
            WHERE Proposal__c = :proposalId
        ];

        List<User_Documents__c> apaDocuments = new List<User_Documents__c>();

        if (!apaIds.isEmpty()) {
            apaDocuments = [
                SELECT Id,
                    Proposal__c,
                    Applicant_Proposal_Association__c,
                    User_Document_Name__c,
                    URL__c,
                    Upload_Status__c
                FROM User_Documents__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ];
        }

        List<Publications__c> publications = new List<Publications__c>();

        if (!apaIds.isEmpty()) {
            publications = [
                SELECT Id, Applicant_Proposal_Association__c, Contact__c, Title__c, URL__c, Status__c
                FROM Publications__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ];
        }

        List<Patents__c> patents = new List<Patents__c>();

        if (!apaIds.isEmpty()) {
            patents = [
                SELECT Id, Applicant_Proposal_Association__c, Contact__c, Title__c, URL__c, Status__c, Upload_Status__c
                FROM Patents__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ];
        }

        List<Other_Grants__c> otherGrants = new List<Other_Grants__c>();

        if (!apaIds.isEmpty()) {
            otherGrants = [
                SELECT Id, Applicant_Proposal_Association__c, Name, URL__c, Status__c
                FROM Other_Grants__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ];
        }

        List<Applicant_Host_Association__c> hostAssociations = [
            SELECT Id, Host__c, Host__r.Name
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId
            AND Host__c != null
        ];

        Set<Id> hostAccountIds = new Set<Id>();
        Map<Id, String> hostNameByAccountId = new Map<Id, String>();

        for (Applicant_Host_Association__c hostAssociation : hostAssociations) {
            if (hostAssociation.Host__c != null) {
                hostAccountIds.add(hostAssociation.Host__c);
                hostNameByAccountId.put(hostAssociation.Host__c, hostAssociation.Host__r.Name);
            }
        }

        List<Account_Document__c> accountDocuments = new List<Account_Document__c>();

        if (!hostAccountIds.isEmpty()) {
            accountDocuments = [
                SELECT Id, Account__c, Document_Link__c, Document_status__c, Document_Name__c
                FROM Account_Document__c
                WHERE Account__c IN :hostAccountIds
            ];
        }

        List<DocumentRow> result = new List<DocumentRow>();
        Set<Id> addedDocumentIds = new Set<Id>();

        for (User_Documents__c doc : proposalDocuments) {
            if (!addedDocumentIds.contains(doc.Id)) {
                result.add(buildUserDocumentRow(doc, 'Proposal'));
                addedDocumentIds.add(doc.Id);
            }
        }

        for (User_Documents__c doc : apaDocuments) {
            if (!addedDocumentIds.contains(doc.Id)) {
                result.add(buildUserDocumentRow(doc, 'APA'));
                addedDocumentIds.add(doc.Id);
            }
        }

        for (Publications__c publication : publications) {
            DocumentRow row = new DocumentRow();
            row.documentId = publication.Id;
            row.formType = 'Publication';
            row.documentName = publication.Title__c;
            row.documentUrl = publication.URL__c;
            row.status = publication.Status__c;
            row.objectApiName = 'Publications__c';
            result.add(row);
        }

        for (Patents__c patent : patents) {
            DocumentRow row = new DocumentRow();
            row.documentId = patent.Id;
            row.formType = 'Patent';
            row.documentName = patent.Title__c;
            row.documentUrl = patent.URL__c;
            row.status = patent.Upload_Status__c;
            row.objectApiName = 'Patents__c';
            result.add(row);
        }

        for (Other_Grants__c grant : otherGrants) {
            DocumentRow row = new DocumentRow();
            row.documentId = grant.Id;
            row.formType = 'Other Grant';
            row.documentName = grant.Name;
            row.documentUrl = grant.URL__c;
            row.status = grant.Status__c;
            row.objectApiName = 'Other_Grants__c';
            result.add(row);
        }

        for (Account_Document__c accountDoc : accountDocuments) {
            DocumentRow row = new DocumentRow();
            row.documentId = accountDoc.Id;
            String hostName = hostNameByAccountId.get(accountDoc.Account__c);
            row.formType = 'Host' + (String.isNotBlank(hostName) ? ' - ' + hostName : '');
            row.documentName = accountDoc.Document_Name__c;
            row.documentUrl = accountDoc.Document_Link__c;
            row.status = accountDoc.Document_status__c;
            row.objectApiName = 'Account_Document__c';
            result.add(row);
        }

        return result;
    }

    private static DocumentRow buildUserDocumentRow(User_Documents__c doc, String formType) {
        DocumentRow row = new DocumentRow();
        row.documentId = doc.Id;
        row.formType = formType;
        row.documentName = doc.User_Document_Name__c;
        row.documentUrl = doc.URL__c;
        row.status = doc.Upload_Status__c;
        row.objectApiName = 'User_Documents__c';
        return row;
    }

    @AuraEnabled
    public static void updateDocumentStatus(Id documentId, String objectApiName, String status) {
        if (documentId == null) {
            throw new AuraHandledException('Document Id is required.');
        }

        if (String.isBlank(status)) {
            throw new AuraHandledException('Status is required.');
        }

        if (status != 'Re-submit' && status != 'Approved') {
            throw new AuraHandledException('Invalid status. Only Re-submit and Approved are allowed.');
        }

        if (objectApiName == 'User_Documents__c') {
            User_Documents__c doc = [SELECT Id, Upload_Status__c FROM User_Documents__c WHERE Id = :documentId LIMIT 1];
            doc.Upload_Status__c = status;
            update doc;
        } else if (objectApiName == 'Publications__c') {
            Publications__c doc = [SELECT Id, Status__c FROM Publications__c WHERE Id = :documentId LIMIT 1];
            doc.Status__c = status;
            update doc;
        } else if (objectApiName == 'Patents__c') {
            Patents__c doc = [SELECT Id, Upload_Status__c FROM Patents__c WHERE Id = :documentId LIMIT 1];
            doc.Upload_Status__c = status;
            update doc;
        } else if (objectApiName == 'Other_Grants__c') {
            Other_Grants__c doc = [SELECT Id, Status__c FROM Other_Grants__c WHERE Id = :documentId LIMIT 1];
            doc.Status__c = status;
            update doc;
        } else if (objectApiName == 'Account_Document__c') {
            Account_Document__c doc = [SELECT Id, Document_status__c FROM Account_Document__c WHERE Id = :documentId LIMIT 1];
            doc.Document_status__c = status;
            update doc;
        } else {
            throw new AuraHandledException('Unsupported document type: ' + objectApiName);
        }
    }

    private static Integer normalizePageSize(Integer pageSize) {
        if (pageSize == null || pageSize <= 0) {
            return DEFAULT_PAGE_SIZE;
        }

        if (pageSize > MAX_PAGE_SIZE) {
            return MAX_PAGE_SIZE;
        }

        return pageSize;
    }
}