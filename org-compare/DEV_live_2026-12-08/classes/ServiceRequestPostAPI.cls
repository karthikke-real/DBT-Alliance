/**
 * POST /services/apexrest/ServiceRequestPost
 *
 * One JSON body.
 * - Without Active_Grant__c: Service Request from completion / WOHI section fields (optional userDocuments).
 * - With Active_Grant__c: Service Request with grant links + applicant + status (optional completion fields,
 *   required userDocuments array or legacy single-document fields).
 */
@RestResource(urlMapping='/ServiceRequestPost/*')
global without sharing class ServiceRequestPostAPI {

    private static final String USER_DOCUMENTS_KEY = 'userDocuments';
    private static final String FILE_CONTENT_BASE64 = 'fileContentBase64';

    private static final Set<String> COMPLETION_FIELDS = new Set<String>{
        'Request_Type__c',
        'Complete_Type__c',
        'Amount_Requested__c',
        'Completed_Visit_Host_Inst_On__c',
        'Fund_Transfer_to_Ext_Sponsor_Inst__c',
        'Other_Host_Remuneration__c'
    };

    private static final Set<String> GRANT_FIELDS = new Set<String>{
        'Active_Grant__c',
        'Applicant__c',
        'Status__c'
    };

    private static final Set<String> LEGACY_DOCUMENT_ROOT_FIELDS = new Set<String>{
        'User_Document_Name__c',
        'Title__c',
        'Document_Link__c',
        'Upload_Status__c',
        FILE_CONTENT_BASE64
    };

    private static final Set<String> DOCUMENT_ITEM_FIELDS = new Set<String>{
        'User_Document_Name__c',
        'Title__c',
        'Document_Link__c',
        'Upload_Status__c',
        FILE_CONTENT_BASE64
    };

    @HttpPost
    global static void handlePost() {
        createFromBody();
    }

    private static void createFromBody() {
        DocumentResponseWrapper response = new DocumentResponseWrapper();
        Savepoint sp = Database.setSavepoint();
        try {
            if (RestContext.request == null || RestContext.request.requestBody == null
                || String.isBlank(RestContext.request.requestBody.toString())) {
                send(response, 400, 'Request body is required.');
                return;
            }

            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
                RestContext.request.requestBody.toString()
            );
            if (body.isEmpty()) {
                send(response, 400, 'Request body is required.');
                return;
            }

            Boolean grantMode = body.containsKey('Active_Grant__c');
            Set<String> allowedTopLevel = new Set<String>();
            allowedTopLevel.addAll(COMPLETION_FIELDS);
            allowedTopLevel.addAll(GRANT_FIELDS);
            allowedTopLevel.add(USER_DOCUMENTS_KEY);
            allowedTopLevel.addAll(LEGACY_DOCUMENT_ROOT_FIELDS);

            for (String key : body.keySet()) {
                if (!allowedTopLevel.contains(key)) {
                    send(response, 400, 'Unexpected field in body: ' + key + '.');
                    return;
                }
            }

            if (grantMode) {
                for (String requiredField : GRANT_FIELDS) {
                    if (!body.containsKey(requiredField) || String.isBlank(asString(body.get(requiredField)))) {
                        send(response, 400, requiredField + ' is required.');
                        return;
                    }
                }
                if (!body.containsKey('Request_Type__c') || String.isBlank(asString(body.get('Request_Type__c')))) {
                    send(response, 400, 'Request_Type__c is required.');
                    return;
                }
            } else if (!hasAnyCompletionField(body)) {
                send(response, 400, 'At least one Service Request field is required.');
                return;
            }

            String completionError = validateCompletionPicklists(body);
            if (completionError != null) {
                send(response, 400, completionError);
                return;
            }

            Id activeGrantId;
            Id applicantId;
            if (grantMode) {
                activeGrantId = toId(asString(body.get('Active_Grant__c')), Proposal__c.SObjectType);
                applicantId = toId(asString(body.get('Applicant__c')), Contact.SObjectType);
                if (activeGrantId == null) {
                    send(response, 400, 'Active_Grant__c must be a valid Proposal Id.');
                    return;
                }
                if (applicantId == null) {
                    send(response, 400, 'Applicant__c must be a valid Contact Id.');
                    return;
                }
                String status = asString(body.get('Status__c'));
                if (!picklistValues(Service_Request__c.Status__c.getDescribe()).contains(status)) {
                    send(response, 400, 'Invalid Status__c: ' + status);
                    return;
                }
            }

            List<Map<String, Object>> documentInputs = parseUserDocumentInputs(body);
            if (!documentInputs.isEmpty()) {
                String docError = validateDocumentInputs(documentInputs);
                if (docError != null) {
                    send(response, 400, docError);
                    return;
                }
            }

            Service_Request__c sr = buildServiceRequest(body, grantMode, activeGrantId, applicantId);
            Database.insert(sr, AccessLevel.SYSTEM_MODE);

            List<UserDocumentResult> createdDocs = insertUserDocuments(
                documentInputs,
                sr.Id,
                grantMode ? activeGrantId : null,
                grantMode ? applicantId : null,
                sp,
                response
            );
            if (RestContext.response.statusCode >= 400) {
                return;
            }

            response.success = true;
            response.serviceRequestId = sr.Id;
            response.serviceRequestName = sr.Name;
            response.serviceRequestFields = fieldsFromRecord(sr);
            response.userDocuments = createdDocs;
            if (!createdDocs.isEmpty()) {
                response.userDocumentId = createdDocs[0].userDocumentId;
                response.userDocumentName = createdDocs[0].userDocumentName;
                response.contentVersionId = createdDocs[0].contentVersionId;
                response.userDocumentFields = createdDocs[0].fields;
            }
            send(response, 201, 'Service Request created.');
        } catch (JSONException e) {
            Database.rollback(sp);
            send(response, 400, 'Invalid JSON body: ' + e.getMessage());
        } catch (DmlException e) {
            Database.rollback(sp);
            send(response, 400, e.getDmlMessage(0));
        } catch (Exception e) {
            Database.rollback(sp);
            System.debug(LoggingLevel.ERROR, e.getMessage() + '\n' + e.getStackTraceString());
            send(response, 500, 'Unable to create Service Request: ' + e.getMessage());
        }
    }

    private static Boolean hasAnyCompletionField(Map<String, Object> body) {
        for (String field : COMPLETION_FIELDS) {
            if (body.containsKey(field) && body.get(field) != null && String.isNotBlank(asString(body.get(field)))) {
                return true;
            }
        }
        return false;
    }

    private static String validateCompletionPicklists(Map<String, Object> body) {
        String requestType = asString(body.get('Request_Type__c'));
        if (body.containsKey('Request_Type__c') && String.isNotBlank(requestType)
            && !picklistValues(Service_Request__c.Request_Type__c.getDescribe()).contains(requestType)) {
            return 'Invalid Request_Type__c: ' + requestType;
        }

        String completeType = asString(body.get('Complete_Type__c'));
        if (body.containsKey('Complete_Type__c') && String.isNotBlank(completeType)
            && !picklistValues(Service_Request__c.Complete_Type__c.getDescribe()).contains(completeType)) {
            return 'Invalid Complete_Type__c: ' + completeType;
        }

        String fundTransfer = asString(body.get('Fund_Transfer_to_Ext_Sponsor_Inst__c'));
        if (body.containsKey('Fund_Transfer_to_Ext_Sponsor_Inst__c') && String.isNotBlank(fundTransfer)
            && !picklistValues(Service_Request__c.Fund_Transfer_to_Ext_Sponsor_Inst__c.getDescribe()).contains(fundTransfer)) {
            return 'Invalid Fund_Transfer_to_Ext_Sponsor_Inst__c: ' + fundTransfer;
        }

        if (body.containsKey('Completed_Visit_Host_Inst_On__c')
            && body.get('Completed_Visit_Host_Inst_On__c') != null
            && String.isNotBlank(asString(body.get('Completed_Visit_Host_Inst_On__c')))
            && asDate(asString(body.get('Completed_Visit_Host_Inst_On__c'))) == null) {
            return 'Completed_Visit_Host_Inst_On__c must be yyyy-MM-dd.';
        }
        return null;
    }

    private static Service_Request__c buildServiceRequest(
        Map<String, Object> body,
        Boolean grantMode,
        Id activeGrantId,
        Id applicantId
    ) {
        Service_Request__c sr = new Service_Request__c();
        if (body.containsKey('Request_Type__c')) {
            sr.Request_Type__c = asString(body.get('Request_Type__c'));
        }
        if (body.containsKey('Complete_Type__c')) {
            sr.Complete_Type__c = asString(body.get('Complete_Type__c'));
        }
        if (body.containsKey('Amount_Requested__c')) {
            sr.Amount_Requested__c = asDecimal(body.get('Amount_Requested__c'));
        }
        if (body.containsKey('Completed_Visit_Host_Inst_On__c')) {
            sr.Completed_Visit_Host_Inst_On__c = asDate(asString(body.get('Completed_Visit_Host_Inst_On__c')));
        }
        if (body.containsKey('Fund_Transfer_to_Ext_Sponsor_Inst__c')) {
            sr.Fund_Transfer_to_Ext_Sponsor_Inst__c = asString(body.get('Fund_Transfer_to_Ext_Sponsor_Inst__c'));
        }
        if (body.containsKey('Other_Host_Remuneration__c')) {
            sr.Other_Host_Remuneration__c = asString(body.get('Other_Host_Remuneration__c'));
        }
        if (grantMode) {
            sr.Active_Grant__c = activeGrantId;
            sr.Applicant__c = applicantId;
            sr.Status__c = asString(body.get('Status__c'));
        }
        return sr;
    }

    private static List<Map<String, Object>> parseUserDocumentInputs(Map<String, Object> body) {
        if (body.containsKey(USER_DOCUMENTS_KEY) && body.get(USER_DOCUMENTS_KEY) != null) {
            Object raw = body.get(USER_DOCUMENTS_KEY);
            if (!(raw instanceof List<Object>)) {
                throw new JSONException('userDocuments must be a JSON array.');
            }
            List<Map<String, Object>> inputs = new List<Map<String, Object>>();
            for (Object item : (List<Object>) raw) {
                if (!(item instanceof Map<String, Object>)) {
                    throw new JSONException('Each userDocuments entry must be a JSON object.');
                }
                inputs.add((Map<String, Object>) item);
            }
            return inputs;
        }

        String fileBase64 = asString(body.get(FILE_CONTENT_BASE64));
        String documentLink = asString(body.get('Document_Link__c'));
        String userDocumentName = asString(body.get('User_Document_Name__c'));
        if (String.isBlank(fileBase64) && String.isBlank(documentLink) && String.isBlank(userDocumentName)) {
            return new List<Map<String, Object>>();
        }
        return new List<Map<String, Object>>{
            new Map<String, Object>{
                'User_Document_Name__c' => userDocumentName,
                'Title__c' => body.get('Title__c'),
                'Document_Link__c' => documentLink,
                'Upload_Status__c' => body.get('Upload_Status__c'),
                FILE_CONTENT_BASE64 => fileBase64
            }
        };
    }

    private static String validateDocumentInputs(List<Map<String, Object>> inputs) {
        Integer index = 0;
        for (Map<String, Object> docBody : inputs) {
            for (String key : docBody.keySet()) {
                if (!DOCUMENT_ITEM_FIELDS.contains(key)) {
                    return 'Unexpected field in userDocuments[' + index + ']: ' + key + '.';
                }
            }
            String fileBase64 = asString(docBody.get(FILE_CONTENT_BASE64));
            String documentLink = asString(docBody.get('Document_Link__c'));
            String userDocumentName = asString(docBody.get('User_Document_Name__c'));
            if (String.isBlank(fileBase64) && String.isBlank(documentLink)) {
                return 'userDocuments[' + index + ']: provide fileContentBase64 or Document_Link__c.';
            }
            if (String.isNotBlank(fileBase64) && String.isBlank(userDocumentName)) {
                return 'userDocuments[' + index + ']: User_Document_Name__c is required when fileContentBase64 is sent.';
            }
            if (String.isBlank(userDocumentName) && String.isNotBlank(documentLink)) {
                return 'userDocuments[' + index + ']: User_Document_Name__c is required.';
            }
            String uploadStatus = asString(docBody.get('Upload_Status__c'));
            if (String.isNotBlank(uploadStatus)
                && !picklistValues(User_Documents__c.Upload_Status__c.getDescribe()).contains(uploadStatus)) {
                return 'Invalid Upload_Status__c in userDocuments[' + index + ']: ' + uploadStatus;
            }
            index++;
        }
        return null;
    }

    private static List<UserDocumentResult> insertUserDocuments(
        List<Map<String, Object>> inputs,
        Id serviceRequestId,
        Id proposalId,
        Id contactId,
        Savepoint sp,
        DocumentResponseWrapper response
    ) {
        List<UserDocumentResult> results = new List<UserDocumentResult>();
        if (inputs.isEmpty()) {
            return results;
        }

        for (Map<String, Object> docBody : inputs) {
            String fileBase64 = asString(docBody.get(FILE_CONTENT_BASE64));
            String documentLink = asString(docBody.get('Document_Link__c'));
            String userDocumentName = asString(docBody.get('User_Document_Name__c'));
            String uploadStatus = asString(docBody.get('Upload_Status__c'));
            if (String.isBlank(uploadStatus)) {
                uploadStatus = String.isNotBlank(fileBase64) || String.isNotBlank(documentLink)
                    ? 'Submitted/Uploaded'
                    : 'Pending';
            }

            User_Documents__c userDoc = new User_Documents__c(
                Service_Request__c = serviceRequestId,
                User_Document_Name__c = userDocumentName,
                Title__c = asString(docBody.get('Title__c')),
                Document_Link__c = documentLink,
                Upload_Status__c = uploadStatus
            );
            if (proposalId != null) {
                userDoc.Proposal__c = proposalId;
            }
            if (contactId != null) {
                userDoc.Contact__c = contactId;
            }
            Database.insert(userDoc, AccessLevel.SYSTEM_MODE);

            Id contentVersionId;
            if (String.isNotBlank(fileBase64)) {
                Blob fileBlob;
                try {
                    fileBlob = EncodingUtil.base64Decode(fileBase64);
                } catch (Exception e) {
                    Database.rollback(sp);
                    send(response, 400, 'fileContentBase64 is not valid Base64 for ' + userDocumentName + '.');
                    return results;
                }
                if (fileBlob == null || fileBlob.size() == 0) {
                    Database.rollback(sp);
                    send(response, 400, 'fileContentBase64 is empty for ' + userDocumentName + '.');
                    return results;
                }
                ContentVersion version = new ContentVersion(
                    Title = userDocumentName,
                    PathOnClient = userDocumentName,
                    VersionData = fileBlob,
                    FirstPublishLocationId = userDoc.Id
                );
                Database.insert(version, AccessLevel.SYSTEM_MODE);
                contentVersionId = version.Id;
            }

            UserDocumentResult row = new UserDocumentResult();
            row.userDocumentId = userDoc.Id;
            row.userDocumentName = userDoc.Name;
            row.contentVersionId = contentVersionId;
            row.fields = new Map<String, Object>{
                'Service_Request__c' => userDoc.Service_Request__c,
                'Proposal__c' => userDoc.Proposal__c,
                'Contact__c' => userDoc.Contact__c,
                'User_Document_Name__c' => userDoc.User_Document_Name__c,
                'Title__c' => userDoc.Title__c,
                'Document_Link__c' => userDoc.Document_Link__c,
                'Upload_Status__c' => userDoc.Upload_Status__c
            };
            results.add(row);
        }
        return results;
    }

    private static Map<String, Object> fieldsFromRecord(Service_Request__c sr) {
        return new Map<String, Object>{
            'Active_Grant__c' => sr.Active_Grant__c,
            'Applicant__c' => sr.Applicant__c,
            'Status__c' => sr.Status__c,
            'Request_Type__c' => sr.Request_Type__c,
            'Complete_Type__c' => sr.Complete_Type__c,
            'Amount_Requested__c' => sr.Amount_Requested__c,
            'Completed_Visit_Host_Inst_On__c' => sr.Completed_Visit_Host_Inst_On__c,
            'Fund_Transfer_to_Ext_Sponsor_Inst__c' => sr.Fund_Transfer_to_Ext_Sponsor_Inst__c,
            'Other_Host_Remuneration__c' => sr.Other_Host_Remuneration__c
        };
    }

    private static Set<String> picklistValues(Schema.DescribeFieldResult describe) {
        Set<String> values = new Set<String>();
        for (Schema.PicklistEntry entry : describe.getPicklistValues()) {
            if (entry.isActive()) {
                values.add(entry.getValue());
            }
        }
        return values;
    }

    private static String asString(Object value) {
        return value == null ? null : String.valueOf(value).trim();
    }

    private static Decimal asDecimal(Object value) {
        if (value == null) {
            return null;
        }
        try {
            return Decimal.valueOf(String.valueOf(value));
        } catch (Exception e) {
            return null;
        }
    }

    private static Date asDate(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            return Date.valueOf(value);
        } catch (Exception e) {
            return null;
        }
    }

    private static Id toId(String value, Schema.SObjectType expectedType) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            Id recordId = Id.valueOf(value.trim());
            return recordId.getSObjectType() == expectedType ? recordId : null;
        } catch (Exception e) {
            return null;
        }
    }

    private static void send(DocumentResponseWrapper response, Integer statusCode, String message) {
        response.statusCode = statusCode;
        response.message = message;
        if (statusCode >= 400) {
            response.success = false;
        }
        RestContext.response.statusCode = statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(response));
    }

    global class DocumentResponseWrapper {
        public Boolean success = false;
        public Integer statusCode;
        public String message;
        public Id serviceRequestId;
        public String serviceRequestName;
        public Map<String, Object> serviceRequestFields;
        public List<UserDocumentResult> userDocuments;
        public Id userDocumentId;
        public String userDocumentName;
        public Id contentVersionId;
        public Map<String, Object> userDocumentFields;
    }

    global class UserDocumentResult {
        public Id userDocumentId;
        public String userDocumentName;
        public Id contentVersionId;
        public Map<String, Object> fields;
    }
}