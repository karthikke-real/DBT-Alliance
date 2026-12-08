/**
 * POST /services/apexrest/StaffModificationRequest
 *
 * Creates a Staff Modification Service Request from proposalId.
 * Applicant is taken from the proposal (coordinator / lead PI). contactId is optional.
 * Service Request Id is created by this API — do not send it in the body.
 *
 * Body:
 * {
 *   "proposalId": "a0m...",
 *   "What_is_the_change_proposeds__c": "any text",
 *   "Reallocation_Plan_Impact__c": "<p>...</p>",
 *   "Detail_Justification_for_staff_change__c": "<p>...</p>",
 *   "Enter_the_amount_required__c": 50000,
 *   "What_specific_change_is_being_proposed__c": "<p>...</p>",
 *   "Staff_Budget__c": "a0s...",
 *   "Reason_for_Time_Commitment_Change__c": "reason text",
 *   "supervisorLetter": [
 *     { "Document_Link__c": "https://storage.example/supervisor-letter.pdf", "User_Document_Name__c": "supervisor-letter.pdf" }
 *   ]
 * }
 */
@RestResource(urlMapping='/StaffModificationRequest/*')
global without sharing class StaffModificationRequestAPI {

    private static final String REQUEST_TYPE = 'Staff Modification';
    private static final String TITLE_SUPERVISOR_LETTER = 'Supervisor Letter';
    private static final String UPLOAD_SUBMITTED = 'Submitted/Uploaded';
    private static final String CHANGE_NONE = 'None';

    global class DocumentResult {
        global Id userDocumentId;
        global String title;
        global String documentLink;
    }

    global class ResponseWrapper {
        global Boolean success = false;
        global String message;
        global Id serviceRequestId;
        global String serviceRequestName;
        global Id applicantId;
        global List<DocumentResult> userDocuments = new List<DocumentResult>();
    }

    @HttpPost
    global static ResponseWrapper handlePost() {
        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint();
        try {
            RestRequest req = RestContext.request;
            if (req == null || req.requestBody == null || String.isBlank(req.requestBody.toString())) {
                return fail(response, 'Request body is required.');
            }

            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(req.requestBody.toString());
            Id proposalId = toId(asString(body.get('proposalId')), Proposal__c.SObjectType);
            if (proposalId == null) {
                return fail(response, 'proposalId must be a valid Proposal Id.');
            }
            if ([SELECT COUNT() FROM Proposal__c WHERE Id = :proposalId] == 0) {
                return fail(response, 'No Proposal found for proposalId.');
            }

            String changeProposed = asString(first(body, new List<String>{
                'What_is_the_change_proposeds__c', 'Change_proposed_for_staff__c', 'changeProposedForStaff'
            }));
            if (String.isBlank(changeProposed)) {
                changeProposed = CHANGE_NONE;
            }

            Id staffBudgetId = toId(
                asString(first(body, new List<String>{ 'Staff_Budget__c', 'staffBudgetId' })),
                Staff_Budget__c.SObjectType
            );
            // if (staffBudgetId == null) {
            //     return fail(response, 'Staff_Budget__c must be a real Staff Budget record Id (not a placeholder).');
            // }
            // List<Staff_Budget__c> budgets = [
            //     SELECT Id, Applicant_Proposal_Association__r.Proposal__c
            //     FROM Staff_Budget__c
            //     WHERE Id = :staffBudgetId
            //     LIMIT 1
            // ];
            // if (budgets.isEmpty()) {
            //     return fail(response, 'Staff_Budget__c was not found.');
            // }
            // if (budgets[0].Applicant_Proposal_Association__r.Proposal__c != proposalId) {
            //     return fail(response, 'Staff_Budget__c does not belong to this proposal.');
            // }

            Id applicantId = resolveApplicant(proposalId, asString(body.get('contactId')));
            if (applicantId == null) {
                return fail(response, 'No applicant Contact found on this proposal. Set a coordinator/lead PI on the grant.');
            }

            List<Object> supervisorLetters = asList(first(body, new List<String>{
                'supervisorLetter', 'supervisorLetters', 'supervisorLetterDocuments'
            }));
            if (isBlankDocs(supervisorLetters)) {
                return fail(response, 'supervisorLetter is required (at least one real Document_Link__c URL).');
            }
            String letterError = validateDocs(supervisorLetters, 'supervisorLetter');
            if (letterError != null) {
                return fail(response, letterError);
            }

            Service_Request__c sr = new Service_Request__c(
                Active_Grant__c = proposalId,
                Applicant__c = applicantId,
                Request_Type__c = REQUEST_TYPE,
                Status__c = 'Under Approval',
                What_is_the_change_proposeds__c = changeProposed,
                Reallocation_Plan_Impact__c = asString(first(body, new List<String>{
                    'Reallocation_Plan_Impact__c', 'reallocationPlanImpact'
                })),
                Detail_Justification_for_staff_change__c = asString(first(body, new List<String>{
                    'Detail_Justification_for_staff_change__c', 'detailJustificationForStaffChange'
                })),
                Enter_the_amount_required__c = asDecimal(first(body, new List<String>{
                    'Enter_the_amount_required__c', 'enterTheAmountRequired'
                })),
                What_specific_change_is_being_proposed__c = asString(first(body, new List<String>{
                    'What_specific_change_is_being_proposed__c', 'whatSpecificChangeIsBeingProposed'
                }))
               // Staff_Budget__c = staffBudgetId
            );
            String timeCommitmentReason = asString(first(body, new List<String>{
                'Reason_for_Time_Commitment_Change__c', 'reasonForTimeCommitmentChange'
            }));
            if (String.isNotBlank(timeCommitmentReason)) {
                sr.Reason_for_Time_Commitment_Change__c = timeCommitmentReason;
            }
            Database.insert(sr, AccessLevel.SYSTEM_MODE);

            List<User_Documents__c> docs = new List<User_Documents__c>();
            docs.addAll(toUserDocuments(supervisorLetters, sr.Id, proposalId, applicantId, TITLE_SUPERVISOR_LETTER));
            if (!docs.isEmpty()) {
                Database.insert(docs, AccessLevel.SYSTEM_MODE);
            }

            response.success = true;
            response.message = 'Service Request created successfully.';
            response.serviceRequestId = sr.Id;
            response.serviceRequestName = [SELECT Name FROM Service_Request__c WHERE Id = :sr.Id].Name;
            response.applicantId = applicantId;
            for (User_Documents__c doc : docs) {
                DocumentResult row = new DocumentResult();
                row.userDocumentId = doc.Id;
                row.title = doc.Title__c;
                row.documentLink = doc.Document_Link__c;
                response.userDocuments.add(row);
            }
            RestContext.response.statusCode = 201;
            return response;
        } catch (JSONException e) {
            Database.rollback(sp);
            return fail(response, 'Invalid JSON body: ' + e.getMessage());
        } catch (DmlException e) {
            Database.rollback(sp);
            return fail(response, e.getDmlMessage(0));
        } catch (Exception e) {
            Database.rollback(sp);
            return fail(response, e.getMessage());
        }
    }

    private static Id resolveApplicant(Id proposalId, String contactOverride) {
        Id overrideId = toId(contactOverride, Contact.SObjectType);
        if (overrideId != null) {
            return overrideId;
        }
        List<Applicant_Proposal_Association__c> rows = [
            SELECT Contact__c, Is_Coordinator__c, Type__c, PI_Role__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Contact__c != null
            ORDER BY CreatedDate ASC
        ];
        Id coordinator;
        Id leadPi;
        Id anyApplicant;
        for (Applicant_Proposal_Association__c row : rows) {
            if (coordinator == null && row.Is_Coordinator__c == true) {
                coordinator = row.Contact__c;
            }
            if (leadPi == null && row.Type__c == 'Applicant' && row.PI_Role__c == 'Team Lead PI') {
                leadPi = row.Contact__c;
            }
            if (anyApplicant == null && row.Type__c == 'Applicant') {
                anyApplicant = row.Contact__c;
            }
        }
        if (coordinator != null) {
            return coordinator;
        }
        if (leadPi != null) {
            return leadPi;
        }
        if (anyApplicant != null) {
            return anyApplicant;
        }
        return rows.isEmpty() ? null : rows[0].Contact__c;
    }

    private static Boolean isBlankDocs(List<Object> docs) {
        if (docs == null || docs.isEmpty()) {
            return true;
        }
        for (Object raw : docs) {
            if (isHttpUrl(documentLinkOf(asMap(raw)))) {
                return false;
            }
        }
        return true;
    }

    private static String validateDocs(List<Object> docs, String key) {
        Integer i = 0;
        for (Object raw : docs) {
            String link = documentLinkOf(asMap(raw));
            if (!isHttpUrl(link)) {
                return key + '[' + i + ']: Document_Link__c must be a real http(s) URL.';
            }
            i++;
        }
        return null;
    }

    private static Boolean isHttpUrl(String value) {
        if (String.isBlank(value)) {
            return false;
        }
        String lower = value.trim().toLowerCase();
        if (lower == 'https://...' || lower == 'http://...') {
            return false;
        }
        return lower.startsWith('http://') || lower.startsWith('https://');
    }

    private static List<User_Documents__c> toUserDocuments(
        List<Object> inputs, Id serviceRequestId, Id proposalId, Id contactId, String title
    ) {
        List<User_Documents__c> rows = new List<User_Documents__c>();
        if (inputs == null) {
            return rows;
        }
        for (Object raw : inputs) {
            Map<String, Object> input = asMap(raw);
            String link = documentLinkOf(input);
            if (!isHttpUrl(link)) {
                continue;
            }
            String fileName = asString(first(input, new List<String>{ 'User_Document_Name__c', 'fileName' }));
            if (String.isBlank(fileName)) {
                fileName = fileNameFromUrl(link);
            }
            rows.add(new User_Documents__c(
                Service_Request__c = serviceRequestId,
                Proposal__c = proposalId,
                Contact__c = contactId,
                Title__c = title,
                Documen_type__c = title,
                User_Document_Name__c = fileName,
                Document_Link__c = link,
                Upload_Status__c = UPLOAD_SUBMITTED
            ));
        }
        return rows;
    }

    private static String documentLinkOf(Map<String, Object> input) {
        if (input == null) {
            return null;
        }
        return asString(first(input, new List<String>{ 'Document_Link__c', 'documentLink', 'user_document_url' }));
    }

    private static String fileNameFromUrl(String url) {
        String path = url.substringBefore('?').substringBefore('#');
        String file = path.substringAfterLast('/');
        return String.isBlank(file) ? 'document' : file;
    }

    private static Object first(Map<String, Object> source, List<String> keys) {
        if (source == null) {
            return null;
        }
        for (String key : keys) {
            if (source.containsKey(key) && source.get(key) != null) {
                return source.get(key);
            }
        }
        return null;
    }

    private static String asString(Object value) {
        if (value == null) {
            return null;
        }
        String text = String.valueOf(value).trim();
        return String.isBlank(text) ? null : text;
    }

    private static Decimal asDecimal(Object value) {
        if (value == null || value == '') {
            return null;
        }
        if (value instanceof Decimal) {
            return (Decimal) value;
        }
        if (value instanceof Integer) {
            return Decimal.valueOf((Integer) value);
        }
        if (value instanceof Long) {
            return Decimal.valueOf((Long) value);
        }
        return Decimal.valueOf(String.valueOf(value));
    }

    private static Id toId(String value, Schema.SObjectType expectedType) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            Id recordId = Id.valueOf(value);
            return recordId.getSObjectType() == expectedType ? recordId : null;
        } catch (Exception e) {
            return null;
        }
    }

    private static List<Object> asList(Object value) {
        return value instanceof List<Object> ? (List<Object>) value : null;
    }

    private static Map<String, Object> asMap(Object value) {
        return value instanceof Map<String, Object> ? (Map<String, Object>) value : null;
    }

    private static ResponseWrapper fail(ResponseWrapper response, String message) {
        response.success = false;
        response.message = message;
        if (RestContext.response != null) {
            RestContext.response.statusCode = 400;
        }
        return response;
    }
}