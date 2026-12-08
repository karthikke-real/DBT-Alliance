// Returns an applicant's Service Requests, each with only the fields its own Request Type's form uses (the sections of
// the Service Request page layout). GET /GetServiceRequestByType?contactId=...
// Optional: requestType (only that type), serviceRequestId (one request), proposalId (requests on one Proposal).
// Without requestType every type comes back in one list, and each record's `values` carries that record's own type's
// fields, keyed by apiName (lookups also get `<apiName>_Name`). For lookups to Equipment, Staff Budget, WOHI Visit,
// WOHI Collaboration and Project Milestone, the record's `related` holds that record's own fields (and, for
// Equipment / Staff Budget, the old record it replaces).
@RestResource(urlMapping='/GetServiceRequestByType/*')
global without sharing class GetServiceRequestByTypeAPI {

    // Fields every request type shows (Information section)
    private static final List<String> COMMON_FIELDS = new List<String>{
        'Name', 'Request_Type__c', 'Status__c', 'Rejection_Reason__c', 'Applicant__c', 'Active_Grant__c', 'CreatedDate'
    };

    private static final List<String> LEAVE_FIELDS = new List<String>{
        'From__c', 'To__c', 'Leave_Duration_in_Days__c', 'Rejoin_Date__c', 'Justification_for_Extension__c'
    };

    private static final List<String> MATERNITY_FIELDS = new List<String>{
        'From__c', 'To__c', 'Leave_Duration_in_Days__c', 'Rejoin_Date__c', 'Justification_Reason__c'
    };

    // Request Type picklist value -> its own fields, in layout order
    private static final Map<String, List<String>> TYPE_FIELDS = new Map<String, List<String>>{
        'Work Outside Host Institution (WOHI) - Date Change' => new List<String>{
            'WOHI_Collaborator_Visit__c'
        },
        // Drop: the visit being dropped. Replace: the NEW visit (related.oldValues = the visit it replaces)
        'WOHI Visit Modification' => new List<String>{
            'Drop_Replace_Visit__c', 'Justification_Reason__c', 'WOHI_Collaborator_Visit__c'
        },
        'External Sponsor Modification (WOHI)' => new List<String>{
            'Drop_replace_external_sponsor__c', 'WOHI_Collaboration__c'
        },
        'Maternity' => MATERNITY_FIELDS,
        'Sickness' => LEAVE_FIELDS,
        'Host Institution Transfer (HIT)' => new List<String>{
            'Name_of_Proposed_New_Host_institution__c', 'Department__c', 'City_Town__c', 'State__c', 'Country__c',
            'Proposed_Start_Date_in_NHI__c', 'Considerations_led_for_this_institution__c', 'Existing_infrastructure_useful__c',
            'Transition_plan_of_research_activity__c', 'Name_of_Sponsor_at_NHI__c', 'lFellowship_Supervisor_Name_at_NHI__c'
        },
        'Extension Request' => new List<String>{
            'Project_Milestone__c', 'Extension_requested_From__c', 'Extension_requested_To__c', 'Work_plan_summary__c',
            'Justification_the_extension_request__c', 'Provide_an_explanation_for_delay__c',
            'Transition_plan_of_research_activity__c', 'Any_fund_re_allocation__c', 'Justification_Reason__c'
        },
        'Staff Modification' => new List<String>{
            'What_is_the_change_proposeds__c', 'Change_proposed_for_staff__c', 'Target_Budget_Head_for_Reallocation__c', 'Enter_the_amount_required__c',
            'Reallocation_Plan_Impact__c', 'What_specific_change_is_being_proposed__c',
            'Detail_Justification_for_staff_change__c', 'Staff_Budget__c',
            'Reason_for_Time_Commitment_Change__c'
        },
        'Equipment Modification' => new List<String>{
            'What_is_the_change_proposed__c', 'additional_funds_required_for_change__c', 'Details_of_change_requested__c',
            'Target_Budget_Head_for_Reallocation__c', 'Enter_the_amount_required__c', 'Equipment__c',
            'Amount_Requested__c'
        },
        'Transfer Funds' => new List<String>{
            'FromBudgetHead__c', 'To_Budget_Head__c', 'Amount_INR__c', 'Justification_Reason__c'
        },
        'Ethics Approval Management' => new List<String>{
            'From__c', 'To__c', 'Ref_No_Communication_no_of_Final_IEC__c', 'Name_of_the_Institution_where_the_work__c',
            'Nature_of_Work_Type_of_Study__c', 'Acknowledgement_Declaration__c'
        },
        'Joining Report' => new List<String>{
            'Support_Joining_at__c', 'Joined_Date__c', 'Name_of_organization__c', 'Designation__c', 'Gross_monthly_salary__c'
        },
        'Closure of Grant' => new List<String>{
            'Fellowship_Closure_date__c', 'Enter_the_amount_required__c'
        }
    };

    // Lookup on Service Request (same name as its object) -> the fields of that record to return
    private static final Map<String, List<String>> RELATED_FIELDS = new Map<String, List<String>>{
        'Equipment__c' => new List<String>{
            'Name', 'Equipment_Name__c', 'Quantity__c', 'Cost_per_Item__c', 'Total_Charges__c', 'Maintain_Charges__c',
            'Contribution_from_other_sources__c', 'Year_Required__c', 'Equipment_Status__c', 'Status__c', 'Change_Request__c'
        },
        'Staff_Budget__c' => new List<String>{
            'Name', 'Job_Title__c', 'Other_Job_title__c', 'Year_1__c', 'Year_2__c', 'Year_3__c', 'Year_4__c', 'Year_5__c',
            'Total__c', 'Start_Date__c', 'End_Date__c', 'Status__c', 'Change_Request__c', 'Status_for_Change_Request__c'
        },
        'WOHI_Collaborator_Visit__c' => new List<String>{
            'Name', 'Name__c', 'Position__c', 'Organisation__c', 'Year__c', 'Travel_type__c', 'Duration_of_visit_in_months__c',
            'Start_Date__c', 'End_Date__c', 'New_Start_Date__c', 'New_End_Date__c', 'Service_Request_Status__c',
            'Service_Request_Status_Updated_Date__c', 'Change_Request__c', 'Service_Request_Status2__c'
        },
        'WOHI_Collaboration__c' => new List<String>{
            'Name', 'Full_Name__c', 'Title__c', 'Organisation__c', 'Department__c', 'Current_Position__c', 'Email__c', 'Type__c',
            'Status__c', 'WOHI_Status__c', 'Change_Request__c'
        },
        'Project_Milestone__c' => new List<String>{
            'Name', 'Milestone__c', 'Deliverables_mapped_to_the_objective__c', 'Start_Date__c', 'End_Date__c', 'New_Start_Date__c',
            'New_End_Date__c', 'Status__c', 'Service_Request_Status__c', 'Service_Request_Status_Updated_Date__c'
        }
    };

    // Lookups whose record points at an older record it replaces: the lookup field on that record
    private static final Map<String, String> OLD_LOOKUP = new Map<String, String>{
        'Equipment__c' => 'Old_Equipment_Id__c',
        'Staff_Budget__c' => 'Staff_Budget_replaced_with__c',
        'WOHI_Collaborator_Visit__c' => 'WOHI_Collaborator_Visit_Replaced_With__c',
        // Replace sponsor: the request points at the NEW Collaboration, which points at the old one it replaces
        'WOHI_Collaboration__c' => 'WOHI_Collaboration_Replace_With__c'
    };

    // "General Request (Any Other)": matched by prefix because the picklist value has non-ASCII characters in it
    private static final List<String> GENERAL_FIELDS = new List<String>{ 'General_Request_Type__c', 'Details__c' };

    // The body is written as JSON directly: an @HttpGet return type can't carry the mixed-type `values` map
    @HttpGet
    global static void getServiceRequests() {
        RestResponse res = RestContext.response;
        res.addHeader('Content-Type', 'application/json');
        res.responseBody = Blob.valueOf(JSON.serialize(buildResponse(RestContext.request)));
    }

    @TestVisible
    private static ServiceRequestResponse buildResponse(RestRequest req) {
        ServiceRequestResponse response = new ServiceRequestResponse();
        response.records = new List<RequestRecord>();

        try {
            String contactId = req.params.get('contactId');
            String requestType = req.params.get('requestType');
            String serviceRequestId = req.params.get('serviceRequestId');
            String proposalId = req.params.get('proposalId');

            if (String.isBlank(contactId)) {
                return fail(response, 'contactId is required.');
            }

            // A given type must be one of the picklist's own values
            String matchedType;
            if (String.isNotBlank(requestType)) {
                for (Schema.PicklistEntry entry : Service_Request__c.Request_Type__c.getDescribe().getPicklistValues()) {
                    if (entry.isActive() && entry.getValue() == requestType) {
                        matchedType = entry.getValue();
                    }
                }
                if (matchedType == null) {
                    return fail(response, 'Unknown requestType: ' + requestType);
                }
            }

            // One query carries every field any returned type needs; each record then keeps only its own type's
            List<String> queryTypes = new List<String>();
            if (matchedType != null) {
                queryTypes.add(matchedType);
            } else {
                for (Schema.PicklistEntry entry : Service_Request__c.Request_Type__c.getDescribe().getPicklistValues()) {
                    if (entry.isActive()) {
                        queryTypes.add(entry.getValue());
                    }
                }
            }
            List<String> apiNames = new List<String>();
            Set<String> seen = new Set<String>();
            for (String type : queryTypes) {
                for (String apiName : fieldsFor(type)) {
                    if (seen.add(apiName)) {
                        apiNames.add(apiName);
                    }
                }
            }

            Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.Service_Request__c.fields.getMap();
            List<String> selectParts = new List<String>();
            Map<String, String> lookupNamePath = new Map<String, String>();
            for (String apiName : apiNames) {
                Schema.DescribeFieldResult d = fieldMap.get(apiName.toLowerCase()).getDescribe();
                selectParts.add(apiName);
                if (d.getType() == Schema.DisplayType.REFERENCE) {
                    String nameField = apiName == 'Active_Grant__c' ? 'Proposal_Id__c' : 'Name';
                    String path = d.getRelationshipName() + '.' + nameField;
                    selectParts.add(path);
                    lookupNamePath.put(apiName, path);
                }
            }

            String soql = 'SELECT Id, ' + String.join(selectParts, ', ') + ' FROM Service_Request__c WHERE Applicant__c = :contactId';
            if (matchedType != null) {
                soql += ' AND Request_Type__c = :matchedType';
            }
            if (String.isNotBlank(serviceRequestId)) {
                soql += ' AND Id = :serviceRequestId';
            }
            if (String.isNotBlank(proposalId)) {
                soql += ' AND Active_Grant__c = :proposalId';
            }
            soql += ' ORDER BY CreatedDate DESC';

            List<Service_Request__c> requests = Database.query(soql);
            for (Service_Request__c sr : requests) {
                RequestRecord rec = new RequestRecord();
                rec.id = sr.Id;
                rec.values = new Map<String, Object>();
                rec.related = new Map<String, RelatedRecord>();
                rec.documents = new List<DocumentInfo>();
                for (String apiName : fieldsFor(sr.Request_Type__c)) {
                    rec.values.put(apiName, sr.get(apiName));
                    String path = lookupNamePath.get(apiName);
                    if (path != null) {
                        rec.values.put(apiName + '_Name', readPath(sr, path));
                    }
                }
                response.records.add(rec);
            }
            for (String lookup : RELATED_FIELDS.keySet()) {
                addRelated(lookup, requests, response);
            }
            addDocuments(requests, response);

            response.success = true;
            response.requestType = matchedType;
            response.message = 'Service requests retrieved successfully.';
        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving service requests: ' + ex.getMessage();
        }
        return response;
    }

    // Common fields plus the ones that Request Type's form uses
    private static List<String> fieldsFor(String requestType) {
        List<String> fields = new List<String>(COMMON_FIELDS);
        List<String> typeFields = requestType == null ? null : TYPE_FIELDS.get(requestType);
        if (typeFields == null && requestType != null && requestType.startsWith('General Request')) {
            typeFields = GENERAL_FIELDS;
        }
        if (typeFields != null) {
            fields.addAll(typeFields);
        }
        return fields;
    }

    // Fills `related` for one lookup on every record: the linked record's fields, plus the record it replaces (if any)
    private static void addRelated(String lookup, List<Service_Request__c> requests, ServiceRequestResponse response) {
        Set<Id> ids = new Set<Id>();
        for (Service_Request__c sr : requests) {
            if (fieldsFor(sr.Request_Type__c).contains(lookup) && sr.get(lookup) != null) {
                ids.add((Id) sr.get(lookup));
            }
        }
        if (ids.isEmpty()) {
            return;
        }

        List<String> fields = RELATED_FIELDS.get(lookup);
        String oldLookup = OLD_LOOKUP.get(lookup);
        String baseQuery = 'SELECT Id, ' + String.join(fields, ', ') + (oldLookup == null ? '' : ', ' + oldLookup) + ' FROM ' + lookup;
        Map<Id, SObject> rows = new Map<Id, SObject>(Database.query(baseQuery + ' WHERE Id IN :ids'));

        Map<Id, SObject> oldRows = new Map<Id, SObject>();
        if (oldLookup != null) {
            Set<Id> oldIds = new Set<Id>();
            for (SObject row : rows.values()) {
                if (row.get(oldLookup) != null) {
                    oldIds.add((Id) row.get(oldLookup));
                }
            }
            if (!oldIds.isEmpty()) {
                oldRows = new Map<Id, SObject>(Database.query(baseQuery + ' WHERE Id IN :oldIds'));
            }
        }

        for (Integer i = 0; i < requests.size(); i++) {
            Boolean usesLookup = fieldsFor(requests[i].Request_Type__c).contains(lookup) && requests[i].get(lookup) != null;
            SObject row = usesLookup ? rows.get((Id) requests[i].get(lookup)) : null;
            if (row == null) {
                continue;
            }
            RelatedRecord related = new RelatedRecord();
            related.id = row.Id;
            related.values = valuesOf(row, fields);
            SObject oldRow = oldLookup == null || row.get(oldLookup) == null ? null : oldRows.get((Id) row.get(oldLookup));
            if (oldRow != null) {
                related.oldId = oldRow.Id;
                related.oldValues = valuesOf(oldRow, fields);
            }
            response.records[i].related.put(lookup, related);
        }
    }

    // Fills `documents` on every record with the User Documents uploaded against that Service Request
    private static void addDocuments(List<Service_Request__c> requests, ServiceRequestResponse response) {
        Map<Id, RequestRecord> recordById = new Map<Id, RequestRecord>();
        for (RequestRecord rec : response.records) {
            recordById.put(rec.id, rec);
        }
        if (recordById.isEmpty()) {
            return;
        }
        for (User_Documents__c doc : [
            SELECT Id, Service_Request__c, Title__c, User_Document_Name__c, Documen_type__c, Document_Link__c,
                   Upload_Status__c, Description__c
            FROM User_Documents__c
            WHERE Service_Request__c IN :recordById.keySet()
            ORDER BY CreatedDate
        ]) {
            DocumentInfo info = new DocumentInfo();
            info.id = doc.Id;
            info.title = doc.Title__c;
            info.fileName = doc.User_Document_Name__c;
            info.documentType = doc.Documen_type__c;
            info.documentLink = doc.Document_Link__c;
            info.uploadStatus = doc.Upload_Status__c;
            info.description = doc.Description__c;
            recordById.get(doc.Service_Request__c).documents.add(info);
        }
    }

    private static Map<String, Object> valuesOf(SObject row, List<String> fields) {
        Map<String, Object> values = new Map<String, Object>();
        for (String apiName : fields) {
            values.put(apiName, row.get(apiName));
        }
        return values;
    }

    private static Object readPath(SObject rec, String path) {
        List<String> parts = path.split('\\.');
        SObject parent = rec.getSObject(parts[0]);
        return parent == null ? null : parent.get(parts[1]);
    }

    private static ServiceRequestResponse fail(ServiceRequestResponse response, String message) {
        response.success = false;
        response.message = message;
        return response;
    }

    public class ServiceRequestResponse {
        public Boolean success;
        public String message;
        public String requestType;
        public List<RequestRecord> records;
    }

    public class RequestRecord {
        public Id id;
        public Map<String, Object> values;
        public Map<String, RelatedRecord> related;
        public List<DocumentInfo> documents;
    }

    public class DocumentInfo {
        public Id id;
        public String title;
        public String fileName;
        public String documentType;
        public String documentLink;
        public String uploadStatus;
        public String description;
    }

    public class RelatedRecord {
        public Id id;
        public Map<String, Object> values;
        public Id oldId;
        public Map<String, Object> oldValues;
    }
}