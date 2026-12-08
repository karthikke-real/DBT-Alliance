/**
 * POST /services/apexrest/EquipmentModificationRequest
 *
 * Creates an Equipment Modification Service Request from proposalId.
 * Applicant is taken from the proposal (coordinator / lead PI). contactId is optional.
 * Service Request Id is created by this API — do not send it in the body.
 *
 * Body:
 * {
 *   "proposalId": "a0m...",
 *   "What_is_the_change_proposed__c": "Replace existing equipment | Add equipment | Remove equipment",
 *   "Details_of_change_requested__c": "<html>",
 *   "additional_funds_required_for_change__c": "<html>",
 *   "Amount_Requested__c": 50000,
 *   "supervisorLetter": [
 *     { "Document_Link__c": "https://storage.example/letter.pdf", "User_Document_Name__c": "letter.pdf" }
 *   ]
 * }
 */
@RestResource(urlMapping='/EquipmentModificationRequest/*')
global without sharing class EquipmentModificationRequestAPI {

    private static final String REQUEST_TYPE = 'Equipment Modification';
    private static final String TITLE_SUPERVISOR_LETTER = 'Letter from supervisor';
    private static final String UPLOAD_SUBMITTED = 'Submitted/Uploaded';
    private static final String CHANGE_NONE = 'None';
    private static final Set<String> CHANGE_VALUES = new Set<String>{
        'Replace existing equipment', 'Add equipment', 'Remove equipment', CHANGE_NONE
    };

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
        global Id equipmentId;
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
                'What_is_the_change_proposed__c', 'whatIsTheChangeProposed'
            }));
            if (String.isBlank(changeProposed) || !CHANGE_VALUES.contains(changeProposed)) {
                changeProposed = CHANGE_NONE;
            }

            Id equipmentId = resolveEquipment(
                proposalId,
                asString(first(body, new List<String>{ 'Equipment__c', 'equipmentId' }))
            );
            if (equipmentId == null) {
                return fail(response, 'No Equipment found for this proposal.');
            }

            Id applicantId = resolveApplicant(proposalId, asString(body.get('contactId')));
            if (applicantId == null) {
                return fail(response, 'No applicant Contact found on this proposal. Set a coordinator/lead PI on the grant.');
            }

            List<Object> supervisorLetters = asList(first(body, new List<String>{
                'supervisorLetter', 'supervisorLetters', 'letterFromSupervisor'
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
                What_is_the_change_proposed__c = changeProposed,
                Details_of_change_requested__c = asString(first(body, new List<String>{
                    'Details_of_change_requested__c', 'detailsOfChangeRequested'
                })),
                additional_funds_required_for_change__c = asString(first(body, new List<String>{
                    'additional_funds_required_for_change__c', 'additionalFundsRequiredForChange'
                })),
                Equipment__c = equipmentId
            );
            Object amountRequested = first(body, new List<String>{
                'Amount_Requested__c', 'amountRequested'
            });
            if (amountRequested != null && String.isNotBlank(String.valueOf(amountRequested))) {
                sr.Amount_Requested__c = asDecimal(amountRequested);
            }
            Database.insert(sr, AccessLevel.SYSTEM_MODE);

            List<User_Documents__c> docs = toUserDocuments(
                supervisorLetters, sr.Id, proposalId, applicantId, TITLE_SUPERVISOR_LETTER
            );
            if (!docs.isEmpty()) {
                Database.insert(docs, AccessLevel.SYSTEM_MODE);
            }

            response.success = true;
            response.message = 'Service Request created successfully.';
            response.serviceRequestId = sr.Id;
            response.serviceRequestName = [SELECT Name FROM Service_Request__c WHERE Id = :sr.Id].Name;
            response.applicantId = applicantId;
            response.equipmentId = equipmentId;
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

    private static Id resolveEquipment(Id proposalId, String equipmentOverride) {
        Id overrideId = toId(equipmentOverride, Equipment__c.SObjectType);
        if (overrideId != null) {
            List<Equipment__c> matches = [
                SELECT Id
                FROM Equipment__c
                WHERE Id = :overrideId
                AND Applicant_Proposal_Association__r.Proposal__c = :proposalId
                LIMIT 1
            ];
            if (!matches.isEmpty()) {
                return matches[0].Id;
            }
        }
        List<Equipment__c> rows = [
            SELECT Id
            FROM Equipment__c
            WHERE Applicant_Proposal_Association__r.Proposal__c = :proposalId
            ORDER BY CreatedDate DESC, Id DESC
            LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0].Id;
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