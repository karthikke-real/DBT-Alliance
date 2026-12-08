/**
 * @description POST API for an Extension Request Service Request (the "Raise New Service Request" page, type Extension Request).
 *
 * POST /services/apexrest/SaveExtensionRequest
 *
 * Body (all-or-nothing: any error rolls the whole request back):
 * {
 *   "proposalId": "a0Y...",                     // required: the active grant (Service_Request__c.Active_Grant__c)
 *   "applicantContactId": "003...",             // optional: Service_Request__c.Applicant__c, default = proposal coordinator
 *   "serviceRequestId": "a1S...",               // optional: update this request instead of creating a new one
 *   "proposalExtendedDate": "2027-06-24",       // Extension requested to -> Proposal_Extended_Date__c
 *   "justification": "<p>...</p>",              // the "Justification (500 words)" box -> Justification_for_Extension__c
 *   "justificationForExtension": "<p>...</p>",  // "Justify the extension request..." box -> Justification_the_extension_request__c (rich text)
 *   "explanationForDelay": "...",               // -> Provide_an_explanation_for_delay__c
 *   "transitionPlan": "...",                    // -> Transition_plan_of_research_activity__c
 *   "fundReallocation": "Yes",                  // -> Any_fund_re_allocation__c (a picklist value)
 *   "aims": [ { "aim": "...", "months": [ { "month": 1, "description": "..." } ] } ],   // Extended_Request__c + Monthly_Wise_Plan__c
 *   "financialSupport": [ { "financeHead": "Staff", "estimatedExpTillCurrentEndDate": 20000, "projectExpExtensionPeriod": 0 } ],
 *   "documents": [ { "title": "...", "fileName": "...", "documentLink": "...", "documentType": "..." } ]   // User_Documents__c
 * }
 *
 * Request_Type__c = 'Extension Request', Status__c = 'Under Approval'. No Project Milestone is tagged.
 * A scalar field that is not sent (null) is left untouched on update. On update, `aims` and `financialSupport` replace the
 * existing rows when the key is sent (an empty array clears them); `documents` are always added to the existing ones.
 */
@RestResource(urlMapping='/SaveExtensionRequest/*')
global without sharing class SaveExtensionRequestAPI {

    private static final String REQUEST_TYPE = 'Extension Request';
    private static final String REQUEST_STATUS = 'Under Approval';
    private static final String DOCUMENT_STATUS = 'Submitted/Uploaded';

    @HttpPost
    global static ResponseWrapper save() {
        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint();

        try {
            RequestWrapper reqBody = (RequestWrapper) JSON.deserialize(
                RestContext.request.requestBody.toString(), RequestWrapper.class
            );

            if (String.isBlank(reqBody.proposalId)) {
                return fail(response, 'proposalId is required.');
            }
            Id proposalId = toId(reqBody.proposalId, Proposal__c.SObjectType, 'proposalId');
            if ([SELECT COUNT() FROM Proposal__c WHERE Id = :proposalId] == 0) {
                return fail(response, 'Proposal record could not be found.');
            }

            Id applicantId = resolveApplicant(reqBody.applicantContactId, proposalId);
            if (applicantId == null) {
                return fail(response, 'applicantContactId is required (no coordinator found on the Proposal).');
            }

            Id serviceRequestId = null;
            if (String.isNotBlank(reqBody.serviceRequestId)) {
                serviceRequestId = toId(reqBody.serviceRequestId, Service_Request__c.SObjectType, 'serviceRequestId');
                if ([SELECT COUNT() FROM Service_Request__c WHERE Id = :serviceRequestId AND Active_Grant__c = :proposalId] == 0) {
                    return fail(response, 'serviceRequestId ' + reqBody.serviceRequestId + ' does not belong to this Proposal.');
                }
            } else if (reqBody.proposalExtendedDate == null) {
                return fail(response, 'proposalExtendedDate is required.');
            }

            // Validate everything before anything is written
            String fundReallocation = null;
            if (String.isNotBlank(reqBody.fundReallocation)) {
                fundReallocation = matchPicklist(Service_Request__c.Any_fund_re_allocation__c.getDescribe(), reqBody.fundReallocation, 'fundReallocation');
            }
            if (reqBody.aims != null) {
                for (AimInput a : reqBody.aims) {
                    if (a == null || String.isBlank(a.aim)) {
                        return fail(response, 'Every aims entry needs an aim.');
                    }
                    if (a.months != null) {
                        for (MonthInput m : a.months) {
                            if (m == null || m.month == null || m.month < 1 || m.month > 99) {
                                return fail(response, 'Every months entry needs a month number (1-99).');
                            }
                        }
                    }
                }
            }
            if (reqBody.financialSupport != null) {
                for (FinanceInput f : reqBody.financialSupport) {
                    if (f == null || String.isBlank(f.financeHead)) {
                        return fail(response, 'Every financialSupport entry needs a financeHead.');
                    }
                    f.financeHead = matchPicklist(Financial_Support__c.Finance_Head__c.getDescribe(), f.financeHead, 'financeHead');
                }
            }
            if (reqBody.documents != null) {
                for (DocumentInput d : reqBody.documents) {
                    if (d == null || String.isBlank(d.fileName) || String.isBlank(d.documentLink)) {
                        return fail(response, 'Every documents entry needs fileName and documentLink.');
                    }
                }
            }

            // 1. Service Request
            Service_Request__c sr = new Service_Request__c(
                Request_Type__c = REQUEST_TYPE,
                Status__c = REQUEST_STATUS,
                Active_Grant__c = proposalId,
                Applicant__c = applicantId
            );
            if (reqBody.proposalExtendedDate != null) { sr.Proposal_Extended_Date__c = reqBody.proposalExtendedDate; }
            if (reqBody.justificationForExtension != null) { sr.Justification_the_extension_request__c = reqBody.justificationForExtension; }
            if (reqBody.justification != null) { sr.Justification_for_Extension__c = reqBody.justification; }
            if (reqBody.explanationForDelay != null) { sr.Provide_an_explanation_for_delay__c = reqBody.explanationForDelay; }
            if (reqBody.transitionPlan != null) { sr.Transition_plan_of_research_activity__c = reqBody.transitionPlan; }
            if (fundReallocation != null) { sr.Any_fund_re_allocation__c = fundReallocation; }
            if (serviceRequestId == null) {
                insert sr;
                serviceRequestId = sr.Id;
            } else {
                sr.Id = serviceRequestId;
                update sr;
            }
            response.serviceRequestId = serviceRequestId;

            // 2. Aims and their monthly plan (replaced when `aims` is sent)
            if (reqBody.aims != null) {
                delete [SELECT Id FROM Extended_Request__c WHERE Service_Request__c = :serviceRequestId];
                List<Extended_Request__c> aimRows = new List<Extended_Request__c>();
                for (AimInput a : reqBody.aims) {
                    aimRows.add(new Extended_Request__c(Service_Request__c = serviceRequestId, Aim__c = a.aim));
                }
                insert aimRows;

                List<Monthly_Wise_Plan__c> monthRows = new List<Monthly_Wise_Plan__c>();
                for (Integer i = 0; i < aimRows.size(); i++) {
                    List<MonthInput> months = reqBody.aims[i].months;
                    if (months == null) {
                        continue;
                    }
                    for (MonthInput m : months) {
                        monthRows.add(new Monthly_Wise_Plan__c(
                            Extended_Request__c = aimRows[i].Id,
                            Month__c = m.month,
                            Description__c = m.description
                        ));
                    }
                }
                insert monthRows;
                response.aimsSaved = aimRows.size();
                response.monthsSaved = monthRows.size();
            }

            // 3. Financial support (replaced when `financialSupport` is sent)
            if (reqBody.financialSupport != null) {
                delete [SELECT Id FROM Financial_Support__c WHERE Service_Request__c = :serviceRequestId];
                List<Financial_Support__c> financeRows = new List<Financial_Support__c>();
                for (FinanceInput f : reqBody.financialSupport) {
                    financeRows.add(new Financial_Support__c(
                        Service_Request__c = serviceRequestId,
                        Finance_Head__c = f.financeHead,
                        Estimated_Exp_Till_Current_End_Date__c = f.estimatedExpTillCurrentEndDate,
                        Project_Exp_Extension_Period__c = f.projectExpExtensionPeriod
                    ));
                }
                insert financeRows;
                response.financialSupportSaved = financeRows.size();
            }

            // 4. Documents (always added)
            if (reqBody.documents != null && !reqBody.documents.isEmpty()) {
                List<User_Documents__c> docRows = new List<User_Documents__c>();
                for (DocumentInput d : reqBody.documents) {
                    docRows.add(new User_Documents__c(
                        Service_Request__c = serviceRequestId,
                        Title__c = d.title,
                        User_Document_Name__c = d.fileName,
                        Document_Link__c = d.documentLink,
                        Documen_type__c = d.documentType,
                        Upload_Status__c = DOCUMENT_STATUS
                    ));
                }
                insert docRows;
                response.documentsSaved = docRows.size();
            }

            response.success = true;
            response.message = 'Extension request saved successfully.';
        } catch (Exception ex) {
            Database.rollback(sp);
            response.success = false;
            response.message = 'Error saving extension request: ' + ex.getMessage();
            response.serviceRequestId = null;
            response.aimsSaved = null;
            response.monthsSaved = null;
            response.financialSupportSaved = null;
            response.documentsSaved = null;
        }
        return response;
    }

    // applicantContactId from the body, else the proposal's coordinator
    private static Id resolveApplicant(String applicantContactId, Id proposalId) {
        if (String.isNotBlank(applicantContactId)) {
            return toId(applicantContactId, Contact.SObjectType, 'applicantContactId');
        }
        for (Applicant_Proposal_Association__c apa : [
            SELECT Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true AND Contact__c != null
            ORDER BY CreatedDate ASC
            LIMIT 1
        ]) {
            return apa.Contact__c;
        }
        return null;
    }

    // The picklist's own spelling of a value (matched case-insensitively), or an error listing nothing
    private static String matchPicklist(Schema.DescribeFieldResult describe, String value, String fieldName) {
        for (Schema.PicklistEntry entry : describe.getPicklistValues()) {
            if (entry.isActive() && (entry.getValue().equalsIgnoreCase(value.trim()) || entry.getLabel().equalsIgnoreCase(value.trim()))) {
                return entry.getValue();
            }
        }
        throw new SaveException('Invalid ' + fieldName + ': ' + value);
    }

    private static Id toId(String value, Schema.SObjectType expectedType, String fieldName) {
        try {
            Id recordId = (Id) value;
            if (recordId.getSObjectType() == expectedType) {
                return recordId;
            }
        } catch (Exception e) {
            // falls through to the error below
        }
        throw new SaveException('Invalid ' + fieldName + ': ' + value);
    }

    private static ResponseWrapper fail(ResponseWrapper response, String message) {
        response.success = false;
        response.message = message;
        return response;
    }

    global class SaveException extends Exception {}

    global class RequestWrapper {
        public String proposalId;
        public String applicantContactId;
        public String serviceRequestId;
        public Date proposalExtendedDate;
        public String justification;
        public String justificationForExtension;
        public String explanationForDelay;
        public String transitionPlan;
        public String fundReallocation;
        public List<AimInput> aims;
        public List<FinanceInput> financialSupport;
        public List<DocumentInput> documents;
    }

    global class AimInput {
        public String aim;
        public List<MonthInput> months;
    }

    global class MonthInput {
        public Integer month;
        public String description;
    }

    global class FinanceInput {
        public String financeHead;
        public Decimal estimatedExpTillCurrentEndDate;
        public Decimal projectExpExtensionPeriod;
    }

    global class DocumentInput {
        public String title;
        public String fileName;
        public String documentLink;
        public String documentType;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id serviceRequestId;
        public Integer aimsSaved;
        public Integer monthsSaved;
        public Integer financialSupportSaved;
        public Integer documentsSaved;
    }
}