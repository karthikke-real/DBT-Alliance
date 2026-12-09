/**
 * Backs the reusable "Verify Docs" popup (applicantDocumentsViewer) - given a
 * Proposal Id, gathers every document link a reviewer needs to check before/
 * during an interview, from four different places:
 *   - Proposal -> Applicant_Host_Association__c -> Host__c (Account) -> Account_Document__c
 *     (every Host linked to the Proposal, not just one)
 *   - User_Documents__c tagged to the Proposal's Applicant_Proposal_Association__c(s)
 *     where the document name is exactly 'CV' or 'Curriculum Vitae'
 *   - Publications__c tied to the same APA(s) - URL__c is directly on the object
 *   - Patents__c tied to the same APA(s) - URL__c is directly on the object
 * No status filtering anywhere - every record is returned regardless of
 * Status__c/Upload_Status__c/Document_status__c, per instruction.
 * Not cacheable - opened on demand from a button click, same reasoning as
 * ProposalApplicantDetailsController.getProposalDetails (always wants the
 * live state, not a stale cached response).
 */
public with sharing class InterviewDocumentsController {

    // Each of the 4 objects this component shows has its own status field
    // name, but they all share the same 'Approved'/'Re-Submit' picklist
    // values - so a single generic update works off just the record Id's
    // own SObjectType, no separate "which kind of record is this" param
    // needed from the client.
    private static final Map<String, String> STATUS_FIELD_BY_OBJECT = new Map<String, String>{
        'Account_Document__c' => 'Document_status__c',
        'User_Documents__c' => 'Upload_Status__c',
        'Publications__c' => 'Status__c',
        'Patents__c' => 'Upload_Status__c',
        'Other_Grants__c' => 'Status__c'
    };

    @AuraEnabled
    public static void updateDocumentStatus(Id recordId, String status) {
        if (recordId == null || String.isBlank(status)) {
            throw fail('recordId and status are required.');
        }
        // Re-Submit needs a reason and one combined email/notification - see notifyApplicant.
        if (status == 'Re-Submit') {
            throw fail('Use Notify Applicant to send documents back for re-submission.');
        }

        String objectName = recordId.getSObjectType().getDescribe().getName();
        String statusField = STATUS_FIELD_BY_OBJECT.get(objectName);
        if (String.isBlank(statusField)) {
            throw fail('Unsupported object for a status update: ' + objectName);
        }

        SObject record = recordId.getSObjectType().newSObject(recordId);
        record.put(statusField, status);
        update record;
    }

    public class NotifyResult {
        @AuraEnabled public Integer documentCount;
        @AuraEnabled public String applicantName;
    }

    private class ResubmitRow {
        Id recordId;
        String objectName;
        String title;
        String typeLabel;
        String currentStatus;
        String reason;
    }

    private static final Integer MAX_REASON_LENGTH = 2000;
    private static final Integer NOTIFICATION_VALID_DAYS = 30;

    /**
     * "Notify Applicant" on the Verify Docs popup. Re-Submit clicks in the popup are only collected on the
     * screen; this is the one place they are saved: every selected record gets Status = Re-Submit and its
     * Resubmit_Reason__c, then the proposal's coordinator applicant gets ONE in-app notification and ONE
     * email (table of Document | Type | Reason) covering all of them.
     */
    @AuraEnabled
    public static NotifyResult notifyApplicant(Id proposalId, Map<String, String> reasonByRecordId) {
        if (proposalId == null || reasonByRecordId == null || reasonByRecordId.isEmpty()) {
            throw fail('Select at least one document to re-submit.');
        }

        // ---- validate input (record Id -> reason; a plain map is what Lightning passes most reliably)
        Map<Id, String> reasonById = new Map<Id, String>();
        for (String rawId : reasonByRecordId.keySet()) {
            Id recordId;
            try {
                recordId = Id.valueOf(rawId);
            } catch (Exception e) {
                throw fail('"' + rawId + '" is not a valid record Id.');
            }
            String reason = reasonByRecordId.get(rawId);
            if (String.isBlank(reason)) {
                throw fail('A reason is required for every document sent back for re-submission.');
            }
            if (reason.trim().length() > MAX_REASON_LENGTH) {
                throw fail('A reason can be at most ' + MAX_REASON_LENGTH + ' characters.');
            }
            String objectName = recordId.getSObjectType().getDescribe().getName();
            if (!STATUS_FIELD_BY_OBJECT.containsKey(objectName)) {
                throw fail('Unsupported record type for re-submission: ' + objectName);
            }
            reasonById.put(recordId, reason.trim());
        }

        // ---- proposal + the coordinator applicant who will be notified
        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Id__c, Project_Title__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1
        ];
        if (proposals.isEmpty()) {
            throw fail('Proposal not found.');
        }
        Proposal__c proposal = proposals[0];

        List<Applicant_Proposal_Association__c> coordinators = [
            SELECT Id, Contact__c, Contact__r.Email, Contact__r.Title__c, Contact__r.Salutation,
                   Contact__r.FirstName, Contact__r.LastName
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true AND Contact__c != null
            ORDER BY CreatedDate
            LIMIT 1
        ];
        if (coordinators.isEmpty() || String.isBlank(coordinators[0].Contact__r.Email)) {
            throw fail('No coordinator applicant with an email address was found for this proposal.');
        }
        Contact applicant = coordinators[0].Contact__r;

        // ---- every record must belong to this proposal; collect titles for the message
        List<ResubmitRow> rows = loadResubmitRows(proposalId, reasonById);
        if (rows.size() != reasonById.size()) {
            throw fail('Some of the selected documents do not belong to this proposal.');
        }
        for (ResubmitRow row : rows) {
            if (row.currentStatus == 'Approved') {
                throw fail('"' + row.title + '" is already Approved and cannot be sent back.');
            }
        }

        Savepoint sp = Database.setSavepoint();
        try {
            // The Other Grants per-row notification (OtherGrantTrigger) would duplicate the combined one below.
            ResubmitNotificationHandler.bypass = true;

            // ---- 1) status + reason on each record
            Datetime requestedOn = Datetime.now();
            Map<String, List<SObject>> updatesByObject = new Map<String, List<SObject>>();
            for (ResubmitRow row : rows) {
                SObject record = row.recordId.getSObjectType().newSObject(row.recordId);
                record.put(STATUS_FIELD_BY_OBJECT.get(row.objectName), 'Re-Submit');
                record.put('Resubmit_Reason__c', row.reason);
                record.put('Resubmit_Requested_On__c', requestedOn);
                if (!updatesByObject.containsKey(row.objectName)) {
                    updatesByObject.put(row.objectName, new List<SObject>());
                }
                updatesByObject.get(row.objectName).add(record);
            }
            for (List<SObject> toUpdate : updatesByObject.values()) {
                update toUpdate;
            }

            // ---- 2) one in-app notification (the existing flow adds the Unread status record)
            String proposalNumber = String.isBlank(proposal.Proposal_Id__c) ? '' : proposal.Proposal_Id__c;
            List<String> descriptionLines = new List<String>{
                'The Grants Team has asked you to re-submit the following for proposal ' + proposalNumber + ':'
            };
            Integer position = 1;
            for (ResubmitRow row : rows) {
                descriptionLines.add(position + '. ' + row.title + ' (' + row.typeLabel + ') - ' + row.reason);
                position++;
            }
            insert new Notification__c(
                Contact__c = applicant.Id,
                Title__c = 'Documents to be re-submitted - ' + proposalNumber,
                Description__c = String.join(descriptionLines, '\n'),
                Expiry_Date__c = Date.today().addDays(NOTIFICATION_VALID_DAYS)
            );

            // ---- 3) one email (SES callout, so queued)
            String applicantName = buildContactName(applicant);
            ResubmitEmailQueueable.EmailData email = new ResubmitEmailQueueable.EmailData();
            email.toAddress = applicant.Email;
            email.mergeValues = new Map<String, String>{
                'ApplicantName' => applicantName,
                'ProposalId' => proposalNumber,
                'ProjectTitle' => String.isBlank(proposal.Project_Title__c) ? '' : proposal.Project_Title__c,
                'Documents_Table_HTML' => buildDocumentsTableRows(rows),
                'LoginLink' => buildDocumentsLink()
            };
            System.enqueueJob(new ResubmitEmailQueueable(new List<ResubmitEmailQueueable.EmailData>{ email }));

            NotifyResult result = new NotifyResult();
            result.documentCount = rows.size();
            result.applicantName = applicantName;
            return result;
        } catch (Exception e) {
            Database.rollback(sp);
            throw fail(e.getMessage());
        } finally {
            ResubmitNotificationHandler.bypass = false;
        }
    }

    // Looks the selected records up per object, but only those that belong to the proposal
    // (own records via their Applicant_Proposal_Association__c, host documents via the proposal's hosts).
    private static List<ResubmitRow> loadResubmitRows(Id proposalId, Map<Id, String> reasonById) {
        Map<String, Set<Id>> idsByObject = new Map<String, Set<Id>>();
        for (Id recordId : reasonById.keySet()) {
            String objectName = recordId.getSObjectType().getDescribe().getName();
            if (!idsByObject.containsKey(objectName)) {
                idsByObject.put(objectName, new Set<Id>());
            }
            idsByObject.get(objectName).add(recordId);
        }

        List<ResubmitRow> rows = new List<ResubmitRow>();

        Set<Id> userDocIds = idsByObject.get('User_Documents__c');
        if (userDocIds != null) {
            for (User_Documents__c doc : [
                SELECT Id, Documen_type__c, User_Document_Name__c, Upload_Status__c
                FROM User_Documents__c
                WHERE Id IN :userDocIds AND Applicant_Proposal_Association__r.Proposal__c = :proposalId
            ]) {
                String title = String.isNotBlank(doc.Documen_type__c) ? doc.Documen_type__c
                    : (String.isNotBlank(doc.User_Document_Name__c) ? doc.User_Document_Name__c : 'Document');
                String name = doc.User_Document_Name__c == null ? '' : doc.User_Document_Name__c.trim();
                String type = (name == 'CV' || name == 'Curriculum Vitae') ? 'CV' : 'Document';
                rows.add(newRow(doc.Id, 'User_Documents__c', title.trim(), type, doc.Upload_Status__c, reasonById));
            }
        }

        Set<Id> accountDocIds = idsByObject.get('Account_Document__c');
        if (accountDocIds != null) {
            Set<Id> hostAccountIds = new Set<Id>();
            for (Applicant_Host_Association__c aha : [
                SELECT Host__c FROM Applicant_Host_Association__c WHERE Proposal__c = :proposalId AND Host__c != null
            ]) {
                hostAccountIds.add(aha.Host__c);
            }
            for (Account_Document__c doc : [
                SELECT Id, Name, Document_Name__c, Document_status__c
                FROM Account_Document__c
                WHERE Id IN :accountDocIds AND Account__c IN :hostAccountIds
            ]) {
                String title = String.isNotBlank(doc.Document_Name__c) ? doc.Document_Name__c : doc.Name;
                rows.add(newRow(doc.Id, 'Account_Document__c', title, 'Host Institution Document', doc.Document_status__c, reasonById));
            }
        }

        Set<Id> publicationIds = idsByObject.get('Publications__c');
        if (publicationIds != null) {
            for (Publications__c pub : [
                SELECT Id, Title__c, Status__c
                FROM Publications__c
                WHERE Id IN :publicationIds AND Applicant_Proposal_Association__r.Proposal__c = :proposalId
            ]) {
                rows.add(newRow(pub.Id, 'Publications__c', String.isBlank(pub.Title__c) ? 'Untitled publication' : pub.Title__c,
                    'Publication', pub.Status__c, reasonById));
            }
        }

        Set<Id> patentIds = idsByObject.get('Patents__c');
        if (patentIds != null) {
            for (Patents__c pat : [
                SELECT Id, Title__c, Upload_Status__c
                FROM Patents__c
                WHERE Id IN :patentIds AND Applicant_Proposal_Association__r.Proposal__c = :proposalId
            ]) {
                rows.add(newRow(pat.Id, 'Patents__c', String.isBlank(pat.Title__c) ? 'Untitled patent' : pat.Title__c,
                    'Patent', pat.Upload_Status__c, reasonById));
            }
        }

        Set<Id> otherGrantIds = idsByObject.get('Other_Grants__c');
        if (otherGrantIds != null) {
            for (Other_Grants__c og : [
                SELECT Id, Grants_Type__c, Ongoing_Project_Title__c, Previous_Application_Project_Title__c,
                       Previous_Scheme__c, Status__c
                FROM Other_Grants__c
                WHERE Id IN :otherGrantIds AND Applicant_Proposal_Association__r.Proposal__c = :proposalId
            ]) {
                Boolean isPrevious = og.Grants_Type__c != null && og.Grants_Type__c.trim().toLowerCase() == 'previous dbt grants';
                String title = stripHtml(isPrevious
                    ? (String.isNotBlank(og.Previous_Application_Project_Title__c) ? og.Previous_Application_Project_Title__c : og.Previous_Scheme__c)
                    : og.Ongoing_Project_Title__c);
                rows.add(newRow(og.Id, 'Other_Grants__c', String.isBlank(title) ? 'Untitled entry' : title,
                    isPrevious ? 'DBT IA Grant' : 'Other Grant', og.Status__c, reasonById));
            }
        }
        return rows;
    }

    private static ResubmitRow newRow(Id recordId, String objectName, String title, String typeLabel, String currentStatus, Map<Id, String> reasonById) {
        ResubmitRow row = new ResubmitRow();
        row.recordId = recordId;
        row.objectName = objectName;
        row.title = title;
        row.typeLabel = typeLabel;
        row.currentStatus = currentStatus;
        row.reason = reasonById.get(recordId);
        return row;
    }

    // <tr> rows for the {{Documents_Table_HTML}} placeholder of the Documents_Resubmit_Request template.
    private static String buildDocumentsTableRows(List<ResubmitRow> rows) {
        String cell = 'padding:10px 15px; border-bottom:1px solid #eeeeee; vertical-align:top;';
        List<String> html = new List<String>();
        Integer position = 1;
        for (ResubmitRow row : rows) {
            html.add(
                '<tr>' +
                '<td style="' + cell + '">' + position + '</td>' +
                '<td style="' + cell + '">' + escapeHtml(row.title) + '</td>' +
                '<td style="' + cell + '">' + escapeHtml(row.typeLabel) + '</td>' +
                '<td style="' + cell + '">' + escapeHtml(row.reason).replace('\n', '<br>') + '</td>' +
                '</tr>'
            );
            position++;
        }
        return String.join(html, '');
    }

    // AuraHandledException only exposes its message to getMessage() (tests, logs) once setMessage is called;
    // the client already receives it either way.
    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    private static String escapeHtml(String value) {
        if (value == null) {
            return '';
        }
        return value.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;').replace('\'', '&#39;');
    }

    private static String buildContactName(Contact applicant) {
        List<String> nameParts = new List<String>();
        if (String.isNotBlank(applicant.Title__c)) {
            nameParts.add(applicant.Title__c.trim());
        } else if (String.isNotBlank(applicant.Salutation)) {
            nameParts.add(applicant.Salutation.trim());
        }
        if (String.isNotBlank(applicant.FirstName)) {
            nameParts.add(applicant.FirstName.trim());
        }
        if (String.isNotBlank(applicant.LastName)) {
            nameParts.add(applicant.LastName.trim());
        }
        return String.join(nameParts, ' ');
    }

    // Portal documents page (same React_Site_Link metadata the other applicant emails use).
    private static String buildDocumentsLink() {
        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c) ? reactSiteLink.URL_Value__c.trim() : '';
        while (baseUrl.endsWith('/')) {
            baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
        }
        return String.isBlank(baseUrl) ? '' : baseUrl + '/documents';
    }

    // 'Move to Pre-Award' button on the Verify Docs popup - advances the Proposal's
    // Interview_Stage__c to 'Post-Interview'.
    @AuraEnabled
    public static void moveToPostInterview(Id proposalId) {
        if (proposalId == null) {
            throw fail('proposalId is required.');
        }
        try {
            update new Proposal__c(Id = proposalId, Interview_Stage__c = 'Post-Interview');
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    @AuraEnabled
    public static ResultWrapper getInterviewDocuments(Id proposalId) {
        ResultWrapper result = new ResultWrapper();
        if (proposalId == null) {
            return result;
        }

        Set<Id> apaIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
        ]) {
            apaIds.add(apa.Id);
        }

        Set<Id> hostAccountIds = new Set<Id>();
        List<String> hostNames = new List<String>();
        for (Applicant_Host_Association__c aha : [
            SELECT Host__c, Host__r.Name
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId
            AND Host__c != null
        ]) {
            if (hostAccountIds.add(aha.Host__c) && String.isNotBlank(aha.Host__r.Name)) {
                hostNames.add(aha.Host__r.Name);
            }
        }
        // shown in the popup header
        result.hostName = String.join(hostNames, ', ');

        if (!hostAccountIds.isEmpty()) {
            for (Account_Document__c doc : [
                SELECT Id, Name, Document_Name__c, Document_Link__c, Document_status__c
                FROM Account_Document__c
                WHERE Account__c IN :hostAccountIds
            ]) {
                result.accountDocuments.add(new DocumentWrapper(
                    doc.Id,
                    String.isNotBlank(doc.Document_Name__c) ? doc.Document_Name__c : doc.Name,
                    doc.Document_Link__c, doc.Document_status__c, null
                ));
            }
        }

        if (!apaIds.isEmpty()) {
            for (User_Documents__c doc : [
                SELECT Id, User_Document_Name__c, Document_Link__c, Upload_Status__c
                FROM User_Documents__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
                AND User_Document_Name__c IN ('CV', 'Curriculum Vitae')
            ]) {
                result.cvDocuments.add(new DocumentWrapper(
                    doc.Id, doc.User_Document_Name__c, doc.Document_Link__c, doc.Upload_Status__c, null
                ));
            }

            for (Publications__c pub : [
                SELECT Id, Title__c, Journal_Name__c, Author_Names__c, URL__c, Citation__c, Status__c
                FROM Publications__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ]) {
                result.publications.add(new PublicationWrapper(
                    pub.Id, pub.Title__c, pub.Journal_Name__c, pub.Author_Names__c, pub.URL__c, pub.Citation__c, pub.Status__c
                ));
            }

            for (Patents__c pat : [
                SELECT Id, Title__c, Patent_Number__c, Granting_Agency_Country__c, URL__c, Upload_Status__c
                FROM Patents__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ]) {
                result.patents.add(new PatentWrapper(
                    pat.Id, pat.Title__c, pat.Patent_Number__c, pat.Granting_Agency_Country__c, pat.URL__c, pat.Upload_Status__c
                ));
            }

            // "Required for your interview": the applicant's own User_Documents__c for the
            // Proposal's current Interview_Stage__c, minus the award-stage documents that
            // DocumentforProposal__mdt lists (Salesforce stamps those Pre-Interview too) and
            // minus the CVs already shown in their own section.
            List<Proposal__c> proposals = [
                SELECT Interview_Stage__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1
            ];
            String stage = proposals.isEmpty() ? null : proposals[0].Interview_Stage__c;
            if (String.isNotBlank(stage)) {
                List<String> preGrantNames = new List<String>();
                for (DocumentforProposal__mdt m : [
                    SELECT MasterLabel FROM DocumentforProposal__mdt WHERE Active__c = true
                ]) {
                    preGrantNames.add(normalizeName(m.MasterLabel));
                }
                Set<Id> cvIds = new Set<Id>();
                for (DocumentWrapper cv : result.cvDocuments) {
                    cvIds.add(cv.id);
                }
                for (User_Documents__c doc : [
                    SELECT Id, Documen_type__c, User_Document_Name__c, Document_Link__c, URL__c, Upload_Status__c
                    FROM User_Documents__c
                    WHERE Applicant_Proposal_Association__c IN :apaIds
                    AND Interview_Status__c = :stage
                ]) {
                    if (cvIds.contains(doc.Id)) {
                        continue;
                    }
                    String title = String.isNotBlank(doc.Documen_type__c)
                        ? doc.Documen_type__c.trim()
                        : (String.isNotBlank(doc.User_Document_Name__c) ? doc.User_Document_Name__c.trim() : 'Document');
                    if (isPreGrantDocument(title, preGrantNames)) {
                        continue;
                    }
                    result.requiredDocuments.add(new DocumentWrapper(
                        doc.Id, title,
                        String.isNotBlank(doc.URL__c) ? doc.URL__c : doc.Document_Link__c,
                        doc.Upload_Status__c, null
                    ));
                }
            }

            // Other_Grants__c holds two kinds of row, told apart by Grants_Type__c.
            for (Other_Grants__c og : [
                SELECT Id, Grants_Type__c, Ongoing_Project_Title__c, Name_of_Ongoing_funding_agency_Scheme__c,
                       Type_of_funding__c, Your_Role_on_the_Application__c, Expected_date_of_decision__c,
                       Previous_Application_Project_Title__c, Previous_Application_Reference_Number__c,
                       Previous_Scheme__c, Decision_on_previous_application__c, URL__c, Status__c
                FROM Other_Grants__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
                ORDER BY CreatedDate
            ]) {
                String type = og.Grants_Type__c == null ? '' : og.Grants_Type__c.trim().toLowerCase();
                if (type == 'other grants') {
                    String title = stripHtml(og.Ongoing_Project_Title__c);
                    DocumentWrapper w = new DocumentWrapper(
                        og.Id, String.isNotBlank(title) ? title : 'Untitled entry', og.URL__c, og.Status__c, null
                    );
                    w.description = joinMeta(new List<String>{
                        og.Name_of_Ongoing_funding_agency_Scheme__c,
                        og.Type_of_funding__c,
                        og.Your_Role_on_the_Application__c,
                        og.Expected_date_of_decision__c == null ? null
                            : 'decision expected ' + DateTime.newInstance(og.Expected_date_of_decision__c, Time.newInstance(0, 0, 0, 0)).format('dd MMM yyyy')
                    });
                    result.otherGrants.add(w);
                } else if (type == 'previous dbt grants') {
                    String title = stripHtml(og.Previous_Application_Project_Title__c);
                    if (String.isBlank(title)) {
                        title = stripHtml(og.Previous_Scheme__c);
                    }
                    DocumentWrapper w = new DocumentWrapper(
                        og.Id, String.isNotBlank(title) ? title : 'Untitled entry', og.URL__c, og.Status__c, null
                    );
                    w.description = joinMeta(new List<String>{
                        og.Previous_Application_Reference_Number__c,
                        og.Previous_Scheme__c,
                        og.Decision_on_previous_application__c
                    });
                    result.previousDbtGrants.add(w);
                }
            }
        }

        attachReasons(result);
        return result;
    }

    // One extra read per object that actually has rows: fills in the saved Resubmit_Reason__c.
    private static void attachReasons(ResultWrapper result) {
        Map<Id, String> reasonById = new Map<Id, String>();
        List<List<DocumentWrapper>> documentLists = new List<List<DocumentWrapper>>{
            result.accountDocuments, result.cvDocuments, result.requiredDocuments, result.otherGrants, result.previousDbtGrants
        };
        Map<String, Set<Id>> idsByObject = new Map<String, Set<Id>>();
        List<DocumentWrapper> documents = new List<DocumentWrapper>();
        for (List<DocumentWrapper> docs : documentLists) {
            documents.addAll(docs);
        }
        for (DocumentWrapper doc : documents) {
            collectId(idsByObject, doc.id);
        }
        for (PublicationWrapper pub : result.publications) {
            collectId(idsByObject, pub.id);
        }
        for (PatentWrapper pat : result.patents) {
            collectId(idsByObject, pat.id);
        }

        for (String objectName : idsByObject.keySet()) {
            Set<Id> ids = idsByObject.get(objectName);
            for (SObject record : Database.query('SELECT Id, Resubmit_Reason__c FROM ' + objectName + ' WHERE Id IN :ids')) {
                reasonById.put(record.Id, (String) record.get('Resubmit_Reason__c'));
            }
        }
        for (DocumentWrapper doc : documents) {
            doc.reason = reasonById.get(doc.id);
        }
        for (PublicationWrapper pub : result.publications) {
            pub.reason = reasonById.get(pub.id);
        }
        for (PatentWrapper pat : result.patents) {
            pat.reason = reasonById.get(pat.id);
        }
    }

    private static void collectId(Map<String, Set<Id>> idsByObject, Id recordId) {
        if (recordId == null) {
            return;
        }
        String objectName = recordId.getSObjectType().getDescribe().getName();
        if (!idsByObject.containsKey(objectName)) {
            idsByObject.put(objectName, new Set<Id>());
        }
        idsByObject.get(objectName).add(recordId);
    }

    private static String normalizeName(String value) {
        return String.isBlank(value) ? '' : value.trim().toLowerCase();
    }

    // Same loose match the applicant page uses: equal, or one name starts with the other.
    private static Boolean isPreGrantDocument(String title, List<String> preGrantNames) {
        String left = normalizeName(title);
        if (String.isBlank(left)) {
            return false;
        }
        for (String right : preGrantNames) {
            if (String.isNotBlank(right) && (left == right || left.startsWith(right) || right.startsWith(left))) {
                return true;
            }
        }
        return false;
    }

    // Some of these fields are rich text - values can arrive wrapped in markup.
    private static String stripHtml(String value) {
        if (String.isBlank(value)) {
            return '';
        }
        return value.replaceAll('<[^>]+>', ' ').replace('&nbsp;', ' ').replaceAll('\\s+', ' ').trim();
    }

    private static String joinMeta(List<String> parts) {
        List<String> kept = new List<String>();
        for (String part : parts) {
            String cleaned = stripHtml(part);
            if (String.isNotBlank(cleaned)) {
                kept.add(cleaned);
            }
        }
        return String.join(kept, ' · ');
    }

    public class ResultWrapper {
        // Host institution (Account) name(s) of the Proposal, for the popup header
        @AuraEnabled public String hostName;
        @AuraEnabled public List<DocumentWrapper> accountDocuments = new List<DocumentWrapper>();
        @AuraEnabled public List<DocumentWrapper> cvDocuments = new List<DocumentWrapper>();
        @AuraEnabled public List<PublicationWrapper> publications = new List<PublicationWrapper>();
        @AuraEnabled public List<PatentWrapper> patents = new List<PatentWrapper>();
        // Mirrors the applicant-facing Pre-Interview Documentation page's sections.
        @AuraEnabled public List<DocumentWrapper> requiredDocuments = new List<DocumentWrapper>();
        @AuraEnabled public List<DocumentWrapper> otherGrants = new List<DocumentWrapper>();
        @AuraEnabled public List<DocumentWrapper> previousDbtGrants = new List<DocumentWrapper>();
    }

    public class DocumentWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String url;
        @AuraEnabled public String status;
        // Host Account name for Account Documents (lets the UI show which Host
        // a document came from, when multiple Hosts are linked) - null for CVs.
        @AuraEnabled public String sourceName;
        // Resubmit_Reason__c - why the Grants team sent this back (only meaningful while status is Re-Submit).
        @AuraEnabled public String reason;
        // One-line summary shown under the title (Other Grants rows) - null elsewhere.
        @AuraEnabled public String description;

        public DocumentWrapper(Id id, String name, String url, String status, String sourceName) {
            this.id = id;
            this.name = name;
            this.url = url;
            this.status = status;
            this.sourceName = sourceName;
        }
    }

    public class PublicationWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String title;
        @AuraEnabled public String journalName;
        @AuraEnabled public String authorNames;
        @AuraEnabled public String url;
        @AuraEnabled public String citation;
        @AuraEnabled public String status;
        @AuraEnabled public String reason;

        public PublicationWrapper(Id id, String title, String journalName, String authorNames, String url, String citation, String status) {
            this.id = id;
            this.title = title;
            this.journalName = journalName;
            this.authorNames = authorNames;
            this.url = url;
            this.citation = citation;
            this.status = status;
        }
    }

    public class PatentWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String title;
        @AuraEnabled public String patentNumber;
        @AuraEnabled public String grantingAgencyCountry;
        @AuraEnabled public String url;
        @AuraEnabled public String status;
        @AuraEnabled public String reason;

        public PatentWrapper(Id id, String title, String patentNumber, String grantingAgencyCountry, String url, String status) {
            this.id = id;
            this.title = title;
            this.patentNumber = patentNumber;
            this.grantingAgencyCountry = grantingAgencyCountry;
            this.url = url;
            this.status = status;
        }
    }
}