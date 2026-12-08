/**
 * Backs the "Verify Docs" popup for Collaborative Grants (applicantDocumentsViewerV2: MCG / CCG / CDG,
 * which have several applicants per proposal). Clone of InterviewDocumentsController - the approve /
 * re-submit / notify / move-to-pre-award actions are unchanged; what differs is getInterviewDocuments:
 * CV, Publications, Patents and Other-grants supporting documents come back per applicant (one column
 * each), followed by the Host Institution documents and every User_Documents__c of the proposal.
 *
 * Original description (single-applicant version) - given a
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
public with sharing class InterviewDocumentsV2Controller {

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

        List<Contact> applicants = documentRecipients(proposalId);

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

            // ---- 2) one in-app notification per recipient (the existing flow adds the Unread status record)
            String proposalNumber = String.isBlank(proposal.Proposal_Id__c) ? '' : proposal.Proposal_Id__c;
            List<String> descriptionLines = new List<String>{
                'The Grants Team has asked you to re-submit the following for proposal ' + proposalNumber + ':'
            };
            Integer position = 1;
            for (ResubmitRow row : rows) {
                descriptionLines.add(position + '. ' + row.title + ' (' + row.typeLabel + ') - ' + row.reason);
                position++;
            }
            List<Notification__c> notifications = new List<Notification__c>();
            List<ResubmitEmailQueueable.EmailData> emails = new List<ResubmitEmailQueueable.EmailData>();
            Set<Id> notified = new Set<Id>();
            Set<String> emailed = new Set<String>();
            for (Contact applicant : applicants) {
                if (notified.add(applicant.Id)) {
                    notifications.add(new Notification__c(
                        Contact__c = applicant.Id,
                        Title__c = 'Documents to be re-submitted - ' + proposalNumber,
                        Description__c = String.join(descriptionLines, '\n'),
                        Expiry_Date__c = Date.today().addDays(NOTIFICATION_VALID_DAYS)
                    ));
                }
                if (String.isBlank(applicant.Email) || !emailed.add(applicant.Email.trim().toLowerCase())) {
                    continue;
                }
                // ---- 3) one email per recipient (SES callouts, so queued)
                ResubmitEmailQueueable.EmailData email = new ResubmitEmailQueueable.EmailData();
                email.toAddress = applicant.Email;
                email.mergeValues = new Map<String, String>{
                    'ApplicantName' => buildContactName(applicant),
                    'ProposalId' => proposalNumber,
                    'ProjectTitle' => String.isBlank(proposal.Project_Title__c) ? '' : proposal.Project_Title__c,
                    'Documents_Table_HTML' => buildDocumentsTableRows(rows),
                    'LoginLink' => buildDocumentsLink()
                };
                emails.add(email);
            }
            insert notifications;
            System.enqueueJob(new ResubmitEmailQueueable(emails));
            String applicantName = buildContactName(applicants[0])
                + (emails.size() > 1 ? ' and ' + (emails.size() - 1) + ' other applicant(s)' : '');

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
                WHERE Id IN :userDocIds
                AND (Applicant_Proposal_Association__r.Proposal__c = :proposalId OR Proposal__c = :proposalId)
            ]) {
                String title = String.isNotBlank(doc.Documen_type__c) ? doc.Documen_type__c
                    : (String.isNotBlank(doc.User_Document_Name__c) ? doc.User_Document_Name__c : 'Document');
                String name = doc.User_Document_Name__c == null ? '' : doc.User_Document_Name__c.trim();
                String type = (name == 'CV' || name.containsIgnoreCase('Curriculum Vitae')) ? 'CV' : 'Document';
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
    // Who is told about documents to re-submit. Collaborative Grants: every applicant association of the
    // proposal. Other schemes: the coordinator, otherwise the Team Lead PI (one person).
    private static List<Contact> documentRecipients(Id proposalId) {
        Boolean collaborative = ![
            SELECT Id FROM Proposal__c
            WHERE Id = :proposalId AND RecordType.DeveloperName IN :CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES
        ].isEmpty();
        List<Contact> recipients = new List<Contact>();
        Boolean hasEmail = false;
        for (Applicant_Proposal_Association__c apa : [
            SELECT Contact__c, Contact__r.Email, Contact__r.Title__c, Contact__r.Salutation,
                   Contact__r.FirstName, Contact__r.LastName
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Contact__c != null
            AND (Is_Coordinator__c = true OR PI_Role__c = 'Team Lead PI'
                 OR Proposal__r.RecordType.DeveloperName IN :CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES)
            ORDER BY Is_Coordinator__c DESC, CreatedDate
        ]) {
            recipients.add(apa.Contact__r);
            hasEmail = hasEmail || String.isNotBlank(apa.Contact__r.Email);
            if (!collaborative) {
                break;
            }
        }
        if (!hasEmail) {
            throw fail(collaborative
                ? 'No applicant with an email address was found for this proposal.'
                : 'No coordinator / Team Lead PI applicant with an email address was found for this proposal.');
        }
        return recipients;
    }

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

    // 'Eligible for Pre-Award' button on the Pre-Interview Details popup (collaborativePreInterviewDocs,
    // Committee Pack tab) - marks the Proposal ready for Post-Interview/Pre-Award and advances it
    // straight to the Post-Interview stage. Does its own update rather than delegating to
    // setPostAwardDecision, since that method's own 'Approved' path (Panel Ratings) no longer
    // touches Interview_Stage__c.
    @AuraEnabled
    public static void markEligibleForPostInterviewPreAward(Id proposalId) {
        if (proposalId == null) {
            throw fail('proposalId is required.');
        }
        try {
            update new Proposal__c(
                Id = proposalId,
                Eligible_For_Post_Interview_Pre_Award__c = 'Approved',
                Interview_Stage__c = 'Post-Interview'
            );
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    // Committee Pack buttons: Approved / Waitlisted / Reject. Saves the decision on
    // Proposal__c.Eligible_For_Post_Interview_Pre_Award__c (a picklist with exactly these three values).
    // 'Reject' also sets Proposal_Status__c to 'Rejected'; 'Approved' / 'Waitlisted' only save the value.
    @AuraEnabled
    public static void setPostAwardDecision(Id proposalId, String decision, String reason) {
        if (proposalId == null) {
            throw fail('proposalId is required.');
        }
        if (decision != 'Approved' && decision != 'Waitlisted' && decision != 'Reject') {
            throw fail('Unknown decision: ' + decision);
        }
        // validation rule Reason_is_mandatory_when_stage_is_reject: a Rejected proposal needs Reason_for_Rejection__c
        if (decision == 'Reject' && String.isBlank(reason)) {
            throw fail('Enter the Reason for Rejection.');
        }
        try {
            Proposal__c proposal = new Proposal__c(Id = proposalId, Eligible_For_Post_Interview_Pre_Award__c = decision);
            if (decision == 'Reject') {
                // Reject also closes the proposal: Proposal Status becomes Rejected
                proposal.Proposal_Status__c = 'Rejected';
                // Reason_for_Rejection__c is a rich text field: keep the typed text and its line breaks safely
                proposal.Reason_for_Rejection__c = reason.trim().escapeHtml4().replace('\n', '<br>');
            }
            update proposal;
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    // "Return" / "Verified" buttons on Pre-Interview Details (collaborativePreInterviewDocs) -
    // sets Pre_Interview_Documentation_Verified__c on the Proposal to 'Returned' or 'Verified',
    // then emails + notifies the applicant(s). 'Verified' first requires every Host Institution
    // document (Account_Document__c) to already be Document_status__c = 'Approved'.
    @AuraEnabled
    public static void updatePreInterviewDocumentationVerification(Id proposalId, String status) {
        if (proposalId == null || String.isBlank(status)) {
            throw fail('proposalId and status are required.');
        }
        if (status != 'Returned' && status != 'Verified') {
            throw fail('Unknown status: ' + status);
        }
        if (status == 'Verified') {
            assertHostDocumentsApproved(proposalId);
        }
        try {
            update new Proposal__c(Id = proposalId, Pre_Interview_Documentation_Verified__c = status);
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
        notifyPreInterviewDocumentationStatus(proposalId, status);
    }

    // Return popup: the comments already saved on the Proposal, shown read-only.
    @AuraEnabled
    public static String getPreInterviewReturnComment(Id proposalId) {
        if (proposalId == null) {
            throw fail('proposalId is required.');
        }
        return [SELECT Pre_Interview_Doc_Return_Comment__c FROM Proposal__c WHERE Id = :proposalId]
            .Pre_Interview_Doc_Return_Comment__c;
    }

    // Return popup "Save": appends the new comment to Pre_Interview_Doc_Return_Comment__c
    // (comma separated, earlier comments are never changed), marks the documentation 'Returned',
    // then emails + notifies the applicant(s).
    @AuraEnabled
    public static void returnPreInterviewDocumentation(Id proposalId, String returnComment) {
        if (proposalId == null) {
            throw fail('proposalId is required.');
        }
        if (String.isBlank(returnComment)) {
            throw fail('Please enter return comment.');
        }
        // Locked so that two people returning at the same time cannot overwrite each other's comment.
        Proposal__c proposal = [
            SELECT Id, Pre_Interview_Doc_Return_Comment__c FROM Proposal__c WHERE Id = :proposalId FOR UPDATE
        ];
        String comments = String.isBlank(proposal.Pre_Interview_Doc_Return_Comment__c)
            ? returnComment.trim()
            : proposal.Pre_Interview_Doc_Return_Comment__c + ', ' + returnComment.trim();
        Integer maxLength = Proposal__c.Pre_Interview_Doc_Return_Comment__c.getDescribe().getLength();
        if (comments.length() > maxLength) {
            throw fail('The return comment is too long. The saved comments cannot exceed ' + maxLength + ' characters in total.');
        }
        try {
            update new Proposal__c(Id = proposalId, Pre_Interview_Documentation_Verified__c = 'Returned',
                Pre_Interview_Doc_Return_Comment__c = comments);
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
        notifyPreInterviewDocumentationStatus(proposalId, 'Returned');
    }

    // 'Verified' gate: every Account_Document__c of the proposal's Host Institution(s) must
    // already be Approved, otherwise the click is rejected with an informative message naming
    // how many documents are still pending.
    private static void assertHostDocumentsApproved(Id proposalId) {
        Set<Id> hostAccountIds = new Set<Id>();
        for (Applicant_Host_Association__c aha : [
            SELECT Host__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId
            AND Host__c != null
        ]) {
            hostAccountIds.add(aha.Host__c);
        }
        if (hostAccountIds.isEmpty()) {
            return;
        }
        Integer pendingCount = 0;
        Integer totalCount = 0;
        for (Account_Document__c doc : [
            SELECT Id, Document_status__c
            FROM Account_Document__c
            WHERE Account__c IN :hostAccountIds
        ]) {
            totalCount++;
            if (doc.Document_status__c != 'Approved') {
                pendingCount++;
            }
        }
        if (pendingCount > 0) {
            throw fail('All Host Institution documents must be Approved before marking Verified. '
                + pendingCount + ' of ' + totalCount + ' document' + (totalCount == 1 ? '' : 's') + ' still pending.');
        }
    }

    // Emails + notifies every applicant on the proposal that Pre-Interview documentation was
    // Returned or Verified - same login-link pattern as
    // MyEligibilityChecksController.sendPostInterviewEligibilityEmails.
    private static void notifyPreInterviewDocumentationStatus(Id proposalId, String status) {
        Proposal__c proposal = [SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId];

        List<Notification__c> notificationsToInsert = new List<Notification__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND (Is_Coordinator__c = true OR Proposal__r.RecordType.DeveloperName IN :CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES)
            AND Contact__c != null
        ]) {
            String applicationId = String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : '';
            Notification__c notif = new Notification__c();
            notif.For_all__c = false;
            notif.Contact__c = apa.Contact__c;
            notif.Title__c = status == 'Returned' ? 'Pre-Interview Documents Returned' : 'Pre-Interview Documents Verified';
            notif.Description__c = status == 'Returned'
                ? 'Your Pre-Interview Documentation is Returned, recheck it and make the required changes.'
                : 'Your Pre-Interview documentation for proposal ' + applicationId + ' has been verified.';
            notif.Expiry_Date__c = Date.today().addDays(10);
            notificationsToInsert.add(notif);
        }
        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }

        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c) ? reactSiteLink.URL_Value__c.trim() : '';
        while (baseUrl.endsWith('/')) {
            baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
        }
        Map<Id, String> loginLinks = new Map<Id, String>{ proposalId => baseUrl + '/login' };
        String jobType = status == 'Returned' ? 'PRE_INTERVIEW_DOCS_RETURNED' : 'PRE_INTERVIEW_DOCS_VERIFIED';
        String templateName = status == 'Returned' ? 'Proposal_Pre_Interview_Docs_Returned' : 'Proposal_Pre_Interview_Docs_Verified';
        System.enqueueJob(new EmailNotificationQueueable(jobType, new List<Id>{ proposalId }, loginLinks, templateName));
    }

    // "Make Host as NFP" button (collaborativePreInterviewDocs, Host Institution Documents section) -
    // sets Account.Not_for_Profit__c = true on the proposal's Host Institution(s), but only once every
    // Account_Document__c of that Host is Document_status__c = 'Approved'.
    @AuraEnabled
    public static void makeHostNotForProfit(Id proposalId) {
        if (proposalId == null) {
            throw fail('proposalId is required.');
        }
        Set<Id> hostAccountIds = new Set<Id>();
        for (Applicant_Host_Association__c aha : [
            SELECT Host__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId
            AND Host__c != null
        ]) {
            hostAccountIds.add(aha.Host__c);
        }
        if (hostAccountIds.isEmpty()) {
            throw fail('No Host Institution found for this proposal.');
        }

        List<Account_Document__c> docs = [
            SELECT Id, Document_status__c
            FROM Account_Document__c
            WHERE Account__c IN :hostAccountIds
        ];
        if (docs.isEmpty()) {
            throw fail('No Host Institution documents found.');
        }
        for (Account_Document__c doc : docs) {
            if (doc.Document_status__c != 'Approved') {
                throw fail('All Host Institution documents must be Approved first.');
            }
        }

        List<Account> toUpdate = new List<Account>();
        for (Id hostAccountId : hostAccountIds) {
            toUpdate.add(new Account(Id = hostAccountId, Not_for_Profit__c = true));
        }
        try {
            update toUpdate;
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

        // One column per applicant (PI) on the proposal - Team Lead PI first, then the others in the
        // order they were added.
        Map<Id, ApplicantColumn> columnByApa = new Map<Id, ApplicantColumn>();
        List<ApplicantColumn> leadColumns = new List<ApplicantColumn>();
        List<ApplicantColumn> otherColumns = new List<ApplicantColumn>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, PI_Role__c, Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Type__c = 'Applicant'
            AND Contact__c != null
            ORDER BY CreatedDate ASC
        ]) {
            ApplicantColumn column = new ApplicantColumn(apa.Id, apa.Contact__r.Name);
            columnByApa.put(apa.Id, column);
            if (apa.PI_Role__c == 'Team Lead PI') {
                leadColumns.add(column);
            } else {
                otherColumns.add(column);
            }
        }
        result.applicants.addAll(leadColumns);
        result.applicants.addAll(otherColumns);
        Set<Id> apaIds = columnByApa.keySet();

        Set<Id> hostAccountIds = new Set<Id>();
        for (Applicant_Host_Association__c aha : [
            SELECT Host__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId
            AND Host__c != null
        ]) {
            hostAccountIds.add(aha.Host__c);
        }

        if (!hostAccountIds.isEmpty()) {
            for (Account_Document__c doc : [
                SELECT Id, Name, Document_Name__c, Document_Link__c, Document_status__c, File_Name__c
                FROM Account_Document__c
                WHERE Account__c IN :hostAccountIds
            ]) {
                DocumentWrapper w = new DocumentWrapper(
                    doc.Id,
                    String.isNotBlank(doc.Document_Name__c) ? doc.Document_Name__c : doc.Name,
                    doc.Document_Link__c, doc.Document_status__c, null
                );
                w.fileName = doc.File_Name__c;
                result.accountDocuments.add(w);
            }
            List<String> hostAccountNames = new List<String>();
            for (Account host : [SELECT Id, Name, Not_for_Profit__c FROM Account WHERE Id IN :hostAccountIds]) {
                hostAccountNames.add(host.Name);
                if (host.Not_for_Profit__c == true) {
                    result.hostNotForProfit = true;
                }
            }
            result.hostAccountName = String.join(hostAccountNames, ', ');
        }

        Set<Id> cvIds = new Set<Id>();
        if (!apaIds.isEmpty()) {
            for (User_Documents__c doc : [
                SELECT Id, Applicant_Proposal_Association__c, User_Document_Name__c, Document_Link__c, URL__c, Upload_Status__c
                FROM User_Documents__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
                AND (User_Document_Name__c IN ('CV', 'Curriculum Vitae', 'CV / Curriculum Vitae')
                     OR User_Document_Name__c LIKE '%Curriculum Vitae%')
            ]) {
                cvIds.add(doc.Id);
                columnByApa.get(doc.Applicant_Proposal_Association__c).cvDocuments.add(new DocumentWrapper(
                    doc.Id, doc.User_Document_Name__c,
                    String.isNotBlank(doc.URL__c) ? doc.URL__c : doc.Document_Link__c,
                    doc.Upload_Status__c, null
                ));
            }

            for (Publications__c pub : [
                SELECT Id, Applicant_Proposal_Association__c, Title__c, Journal_Name__c, Author_Names__c, URL__c, Citation__c, Status__c
                FROM Publications__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ]) {
                columnByApa.get(pub.Applicant_Proposal_Association__c).publications.add(new PublicationWrapper(
                    pub.Id, pub.Title__c, pub.Journal_Name__c, pub.Author_Names__c, pub.URL__c, pub.Citation__c, pub.Status__c
                ));
            }

            for (Patents__c pat : [
                SELECT Id, Applicant_Proposal_Association__c, Title__c, Patent_Number__c, Granting_Agency_Country__c, URL__c, Upload_Status__c
                FROM Patents__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
            ]) {
                columnByApa.get(pat.Applicant_Proposal_Association__c).patents.add(new PatentWrapper(
                    pat.Id, pat.Title__c, pat.Patent_Number__c, pat.Granting_Agency_Country__c, pat.URL__c, pat.Upload_Status__c
                ));
            }

            // Other_Grants__c holds two kinds of row, told apart by Grants_Type__c - only the
            // "Other grants" supporting documents are shown here.
            for (Other_Grants__c og : [
                SELECT Id, Applicant_Proposal_Association__c, Grants_Type__c, Ongoing_Project_Title__c,
                       Name_of_Ongoing_funding_agency_Scheme__c, Type_of_funding__c, Your_Role_on_the_Application__c,
                       Expected_date_of_decision__c, URL__c, Status__c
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
                    columnByApa.get(og.Applicant_Proposal_Association__c).otherGrants.add(w);
                }
            }
        }

        // Proposal Documents: the User_Documents__c tagged to the proposal itself whose Interview Status
        // is Pre-Interview (the CVs already shown in the applicant tabs are not repeated).
        for (User_Documents__c doc : [
            SELECT Id, Documen_type__c, User_Document_Name__c, Document_Link__c, URL__c, Upload_Status__c
            FROM User_Documents__c
            WHERE Proposal__c = :proposalId
            AND Interview_Status__c = 'Pre-Interview'
            ORDER BY CreatedDate
        ]) {
            if (cvIds.contains(doc.Id)) {
                continue;
            }
            String title = String.isNotBlank(doc.Documen_type__c)
                ? doc.Documen_type__c.trim()
                : (String.isNotBlank(doc.User_Document_Name__c) ? doc.User_Document_Name__c.trim() : 'Document');
            result.proposalDocuments.add(new DocumentWrapper(
                doc.Id, title,
                String.isNotBlank(doc.URL__c) ? doc.URL__c : doc.Document_Link__c,
                doc.Upload_Status__c, null
            ));
        }

        attachReasons(result);
        return result;
    }

    // One extra read per object that actually has rows: fills in the saved Resubmit_Reason__c.
    private static void attachReasons(ResultWrapper result) {
        Map<Id, String> reasonById = new Map<Id, String>();
        Map<String, Set<Id>> idsByObject = new Map<String, Set<Id>>();
        List<DocumentWrapper> documents = new List<DocumentWrapper>();
        List<PublicationWrapper> publications = new List<PublicationWrapper>();
        List<PatentWrapper> patents = new List<PatentWrapper>();

        documents.addAll(result.accountDocuments);
        documents.addAll(result.proposalDocuments);
        for (ApplicantColumn column : result.applicants) {
            documents.addAll(column.cvDocuments);
            documents.addAll(column.otherGrants);
            publications.addAll(column.publications);
            patents.addAll(column.patents);
        }

        for (DocumentWrapper doc : documents) {
            collectId(idsByObject, doc.id);
        }
        for (PublicationWrapper pub : publications) {
            collectId(idsByObject, pub.id);
        }
        for (PatentWrapper pat : patents) {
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
        for (PublicationWrapper pub : publications) {
            pub.reason = reasonById.get(pub.id);
        }
        for (PatentWrapper pat : patents) {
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
        // One entry per applicant (PI) - rendered as one column each, headed by the contact name.
        @AuraEnabled public List<ApplicantColumn> applicants = new List<ApplicantColumn>();
        @AuraEnabled public List<DocumentWrapper> accountDocuments = new List<DocumentWrapper>();
        // Every User_Documents__c tagged to the proposal itself.
        @AuraEnabled public List<DocumentWrapper> proposalDocuments = new List<DocumentWrapper>();
        // True once any of the proposal's Host Institution(s) already has Not_for_Profit__c = true -
        // disables "Make Host as NFP" so it isn't re-run.
        @AuraEnabled public Boolean hostNotForProfit = false;
        // Name(s) of the proposal's Host Institution(s), comma-separated when there's more than one.
        @AuraEnabled public String hostAccountName;
    }

    public class ApplicantColumn {
        @AuraEnabled public Id apaId;
        @AuraEnabled public String contactName;
        @AuraEnabled public List<DocumentWrapper> cvDocuments = new List<DocumentWrapper>();
        @AuraEnabled public List<PublicationWrapper> publications = new List<PublicationWrapper>();
        @AuraEnabled public List<PatentWrapper> patents = new List<PatentWrapper>();
        @AuraEnabled public List<DocumentWrapper> otherGrants = new List<DocumentWrapper>();

        public ApplicantColumn(Id apaId, String contactName) {
            this.apaId = apaId;
            this.contactName = contactName;
        }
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
        // Account_Document__c.File_Name__c - the uploaded file's own name (Host Institution documents only).
        @AuraEnabled public String fileName;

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