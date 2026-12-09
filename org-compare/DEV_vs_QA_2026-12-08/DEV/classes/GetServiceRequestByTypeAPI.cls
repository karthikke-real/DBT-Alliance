// Returns an applicant's Service Requests, each with only the fields its own Request Type's form uses (the sections of
// the Service Request page layout). GET /GetServiceRequestByType?contactId=...
// Optional: requestType (only that type), serviceRequestId (one request), proposalId (requests on one Proposal).
// Without requestType every type comes back in one list, and each record's `values` carries that record's own type's
// fields, keyed by apiName (lookups also get `<apiName>_Name`). For lookups to Equipment, Staff Budget, WOHI Visit,
// WOHI Collaboration and Project Milestone, the record's `related` holds that record's own fields (and, for
// Equipment / Staff Budget, the old record it replaces). For 'Sponsor / Supervisor Change', `participantChange` holds
// the old PPA and the new PPA, each with its Contact's data. For 'Extension Request', `extension` holds the aims (each with
// its monthly plan) and the financial support rows; the uploaded letters come back in `documents`. For 'Maternity',
// `maternityProposal` holds the Proposal's (Active_Grant__r) Proposed_Start_Date__c, Requested_Start_Date__c and
// Requested_Date_Approval_Status__c. For 'Submit WOHI completion', `wohiCompletion` holds the Proposal's WOHI
// collaborations (each with its visits) and WOHI visit service request collaborations, as GET /wohiCollaborationByProposal.
@RestResource(urlMapping='/GetServiceRequestByType/*')
global without sharing class GetServiceRequestByTypeAPI {

    // Fields every request type shows (Information section)
    private static final List<String> COMMON_FIELDS = new List<String>{
        'Name', 'Request_Type__c', 'Status__c', 'Rejection_Reason__c', 'Need_Clarification__c', 'Clarification_Provided__c', 'Applicant__c', 'Active_Grant__c', 'CreatedDate'
    };

    private static final List<String> LEAVE_FIELDS = new List<String>{
        'From__c', 'To__c', 'Leave_Duration_in_Days__c', 'Rejoin_Date__c', 'Justification_for_Extension__c', 'Justification_Reason__c', 'Rejoin_Date_Submitted__c'
    };

    private static final List<String> MATERNITY_FIELDS = new List<String>{
        'From__c', 'To__c', 'Leave_Duration_in_Days__c', 'Rejoin_Date__c', 'Justification_Reason__c','Rejoin_Date_Submitted__c'
    };

    private static final String MATERNITY_TYPE = 'Maternity';

    // Maternity: the Proposal (Active_Grant__r) fields shown with the leave details, returned in `maternityProposal`
    private static final List<String> MATERNITY_PROPOSAL_FIELDS = new List<String>{
        'Proposed_Start_Date__c', 'Requested_Start_Date__c', 'Requested_Date_Approval_Status__c'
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
        // The completion form's own fields; `wohiCompletion` carries the Proposal's WOHI collaborations and visits
        'Submit WOHI completion' => new List<String>{
            'Complete_Type__c', 'Completed_Visit_Host_Inst_On__c', 'Fund_Transfer_to_Ext_Sponsor_Inst__c',
            'Other_Host_Remuneration__c', 'Amount_Requested__c'
        },
        'Maternity' => MATERNITY_FIELDS,
        'Sickness' => LEAVE_FIELDS,
        'Host Institution Transfer (HIT)' => new List<String>{
            'Name_of_Proposed_New_Host_institution__c', 'Department__c', 'City_Town__c', 'State__c', 'Country__c',
            'Proposed_Start_Date_in_NHI__c', 'Considerations_led_for_this_institution__c', 'Existing_infrastructure_useful__c',
            'Transition_plan_of_research_activity__c', 'Name_of_Sponsor_at_NHI__c', 'lFellowship_Supervisor_Name_at_NHI__c', 'Justification_Reason__c'
        },
        'Extension Request' => new List<String>{
            'Project_Milestone__c', 'Proposal_Extended_Date__c', 'Extension_requested_From__c', 'Extension_requested_To__c', 'Work_plan_summary__c',
            'Justification_the_extension_request__c', 'Justification_for_Extension__c', 'Provide_an_explanation_for_delay__c',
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
        },
        // The request points at the NEW PPA; `participantChange` carries it and the old PPA (Old_PPA__c), each with its Contact
        'Sponsor / Supervisor Change' => new List<String>{
            'Proposal_Participant_Association__c'
        }
    };

    private static final String PARTICIPANT_CHANGE_TYPE = 'Sponsor / Supervisor Change';
    private static final String EXTENSION_TYPE = 'Extension Request';
    private static final String WOHI_COMPLETION_TYPE = 'Submit WOHI completion';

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
            addParticipantChange(requests, response);
            addExtensionDetails(requests, response);
            addMaternityProposalDetails(requests, response);
            addWohiCompletionDetails(requests, response);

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

    // Sponsor / Supervisor Change: fills `participantChange` with the new PPA (the one the request points at) and the old
    // PPA it replaces (new PPA's Old_PPA__c), each with its Contact's data
    private static void addParticipantChange(List<Service_Request__c> requests, ServiceRequestResponse response) {
        Set<Id> newPpaIds = new Set<Id>();
        for (Service_Request__c sr : requests) {
            if (sr.Request_Type__c == PARTICIPANT_CHANGE_TYPE && sr.Proposal_Participant_Association__c != null) {
                newPpaIds.add(sr.Proposal_Participant_Association__c);
            }
        }
        if (newPpaIds.isEmpty()) {
            return;
        }

        String ppaSelect = 'SELECT Id, Old_PPA__c, Roles__c, Stage__c, Status__c, Added_at_Service_Request__c, '
            + 'Relationship_of_current_app_to_Host__c, How_will_you_support_Applicant_s_career__c, Notify_through_Email__c, '
            + 'Added_for_Full__c, Re_Notify_Count__c, Number_of_postdocs_trained_in_your_lab__c, '
            + 'Share_your_plan_how_you_will_manage__c, Your_present_past_relevant_grants__c, how_application_align__c, '
            + 'Document_Status__c, Document_URL__c, Document_Uploaded__c, Document_Status_for_Full__c, '
            + 'Document_URL_for_Full__c, Document_Uploaded_for_Full__c, Participant__c, Participant__r.Name, Participant__r.Salutation, '
            + 'Participant__r.FirstName, Participant__r.MiddleName, Participant__r.LastName, Participant__r.Suffix, '
            + 'Participant__r.Email, Participant__r.Phone, Participant__r.Birthdate, Participant__r.Department, '
            + 'Participant__r.Gender__c, Participant__r.Nationality__c, Participant__r.Position__c, '
            + 'Participant__r.AccountId, Participant__r.Account.Name, Participant__r.MailingStreet, '
            + 'Participant__r.MailingCity, Participant__r.MailingState, Participant__r.MailingPostalCode, '
            + 'Participant__r.MailingCountry FROM Proposal_Participant_Association__c';
        Map<Id, Proposal_Participant_Association__c> newPpas = new Map<Id, Proposal_Participant_Association__c>(
            (List<Proposal_Participant_Association__c>) Database.query(ppaSelect + ' WHERE Id IN :newPpaIds')
        );

        Set<Id> oldPpaIds = new Set<Id>();
        for (Proposal_Participant_Association__c ppa : newPpas.values()) {
            if (ppa.Old_PPA__c != null) {
                oldPpaIds.add(ppa.Old_PPA__c);
            }
        }
        Map<Id, Proposal_Participant_Association__c> oldPpas = new Map<Id, Proposal_Participant_Association__c>();
        if (!oldPpaIds.isEmpty()) {
            oldPpas = new Map<Id, Proposal_Participant_Association__c>(
                (List<Proposal_Participant_Association__c>) Database.query(ppaSelect + ' WHERE Id IN :oldPpaIds')
            );
        }

        for (Integer i = 0; i < requests.size(); i++) {
            Service_Request__c sr = requests[i];
            if (sr.Request_Type__c != PARTICIPANT_CHANGE_TYPE || sr.Proposal_Participant_Association__c == null) {
                continue;
            }
            Proposal_Participant_Association__c newPpa = newPpas.get(sr.Proposal_Participant_Association__c);
            if (newPpa == null) {
                continue;
            }
            ParticipantChange change = new ParticipantChange();
            change.newPpa = toPpaDetail(newPpa);
            if (newPpa.Old_PPA__c != null && oldPpas.containsKey(newPpa.Old_PPA__c)) {
                change.oldPpa = toPpaDetail(oldPpas.get(newPpa.Old_PPA__c));
            }
            response.records[i].participantChange = change;
        }
    }

    // Extension Request: fills `extension` with the aims (each with its monthly plan) and the financial support rows
    private static void addExtensionDetails(List<Service_Request__c> requests, ServiceRequestResponse response) {
        Map<Id, ExtensionDetail> bySr = new Map<Id, ExtensionDetail>();
        for (Integer i = 0; i < requests.size(); i++) {
            if (requests[i].Request_Type__c == EXTENSION_TYPE) {
                ExtensionDetail ext = new ExtensionDetail();
                ext.aims = new List<AimDetail>();
                ext.financialSupport = new List<FinanceDetail>();
                bySr.put(requests[i].Id, ext);
                response.records[i].extension = ext;
            }
        }
        if (bySr.isEmpty()) {
            return;
        }
        Set<Id> srIds = bySr.keySet();

        Map<Id, AimDetail> aimById = new Map<Id, AimDetail>();
        for (Extended_Request__c er : [
            SELECT Id, Service_Request__c, Aim__c FROM Extended_Request__c WHERE Service_Request__c IN :srIds ORDER BY CreatedDate, Id
        ]) {
            AimDetail a = new AimDetail();
            a.id = er.Id;
            a.aim = er.Aim__c;
            a.months = new List<MonthDetail>();
            aimById.put(er.Id, a);
            bySr.get(er.Service_Request__c).aims.add(a);
        }
        if (!aimById.isEmpty()) {
            Set<Id> aimIds = aimById.keySet();
            for (Monthly_Wise_Plan__c m : [
                SELECT Id, Extended_Request__c, Month__c, Description__c
                FROM Monthly_Wise_Plan__c WHERE Extended_Request__c IN :aimIds ORDER BY Month__c, Id
            ]) {
                MonthDetail md = new MonthDetail();
                md.id = m.Id;
                md.month = m.Month__c;
                md.description = m.Description__c;
                aimById.get(m.Extended_Request__c).months.add(md);
            }
        }

        for (Financial_Support__c f : [
            SELECT Id, Service_Request__c, Finance_Head__c, Estimated_Exp_Till_Current_End_Date__c, Project_Exp_Extension_Period__c
            FROM Financial_Support__c WHERE Service_Request__c IN :srIds ORDER BY CreatedDate, Id
        ]) {
            FinanceDetail fd = new FinanceDetail();
            fd.id = f.Id;
            fd.financeHead = f.Finance_Head__c;
            fd.estimatedExpTillCurrentEndDate = f.Estimated_Exp_Till_Current_End_Date__c;
            fd.projectExpExtensionPeriod = f.Project_Exp_Extension_Period__c;
            bySr.get(f.Service_Request__c).financialSupport.add(fd);
        }
    }

    // Maternity: fills `maternityProposal` with the Proposal's (Active_Grant__r) Proposed_Start_Date__c,
    // Requested_Start_Date__c and Requested_Date_Approval_Status__c
    private static void addMaternityProposalDetails(List<Service_Request__c> requests, ServiceRequestResponse response) {
        Set<Id> proposalIds = new Set<Id>();
        for (Service_Request__c sr : requests) {
            if (sr.Request_Type__c == MATERNITY_TYPE && sr.Active_Grant__c != null) {
                proposalIds.add(sr.Active_Grant__c);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        String soql = 'SELECT Id, ' + String.join(MATERNITY_PROPOSAL_FIELDS, ', ') + ' FROM Proposal__c WHERE Id IN :proposalIds';
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>((List<Proposal__c>) Database.query(soql));

        for (Integer i = 0; i < requests.size(); i++) {
            Service_Request__c sr = requests[i];
            if (sr.Request_Type__c != MATERNITY_TYPE || sr.Active_Grant__c == null) {
                continue;
            }
            Proposal__c proposal = proposals.get(sr.Active_Grant__c);
            if (proposal == null) {
                continue;
            }
            RelatedRecord detail = new RelatedRecord();
            detail.id = proposal.Id;
            detail.values = valuesOf(proposal, MATERNITY_PROPOSAL_FIELDS);
            response.records[i].maternityProposal = detail;
        }
    }

    // Submit WOHI completion: fills `wohiCompletion` with the same data as GET /wohiCollaborationByProposal for the request's
    // Proposal (Active_Grant__c), every field of each record:
    //   wohiCollaborations      -> WOHI_Collaboration__c of the coordinator's APA, Roles__c = External Sponsor, WOHI_Status__c = Active,
    //                              each with its `visits` (WOHI_Collaborator_Visit__c, Service_Request_Status__c = Active)
    //   wohiVisitServiceRequest -> WOHI_Collaboration__c of the coordinator's APA, Roles__c = External Sponsor, Type__c = WOHI
    private static void addWohiCompletionDetails(List<Service_Request__c> requests, ServiceRequestResponse response) {
        Set<Id> proposalIds = new Set<Id>();
        for (Service_Request__c sr : requests) {
            if (sr.Request_Type__c == WOHI_COMPLETION_TYPE && sr.Active_Grant__c != null) {
                proposalIds.add(sr.Active_Grant__c);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        List<String> collabFields = allFieldNames(WOHI_Collaboration__c.SObjectType);
        List<String> visitFields = allFieldNames(WOHI_Collaborator_Visit__c.SObjectType);

        Map<Id, List<Map<String, Object>>> activeByProposal = new Map<Id, List<Map<String, Object>>>();
        Map<Id, List<Map<String, Object>>> sponsorByProposal = new Map<Id, List<Map<String, Object>>>();
        Map<Id, Map<String, Object>> activeRowById = new Map<Id, Map<String, Object>>();

        List<SObject> collabs = Database.query(
            'SELECT ' + String.join(collabFields, ', ') + ', Applicant_Proposal_Association__r.Proposal__c'
            + ' FROM WOHI_Collaboration__c'
            + ' WHERE Applicant_Proposal_Association__r.Proposal__c IN :proposalIds'
            + ' AND Applicant_Proposal_Association__r.Is_Coordinator__c = true'
            + ' AND Roles__c = \'External Sponsor\' AND (WOHI_Status__c = \'Active\' OR Type__c = \'WOHI\')'
            + ' ORDER BY CreatedDate ASC'
        );
        for (SObject collab : collabs) {
            Id proposalId = (Id) collab.getSObject('Applicant_Proposal_Association__r').get('Proposal__c');
            if (collab.get('WOHI_Status__c') == 'Active') {
                Map<String, Object> row = valuesOf(collab, collabFields);
                row.put('visits', new List<Map<String, Object>>());
                if (!activeByProposal.containsKey(proposalId)) {
                    activeByProposal.put(proposalId, new List<Map<String, Object>>());
                }
                activeByProposal.get(proposalId).add(row);
                activeRowById.put(collab.Id, row);
            }
            if (collab.get('Type__c') == 'WOHI') {
                if (!sponsorByProposal.containsKey(proposalId)) {
                    sponsorByProposal.put(proposalId, new List<Map<String, Object>>());
                }
                sponsorByProposal.get(proposalId).add(valuesOf(collab, collabFields));
            }
        }

        if (!activeRowById.isEmpty()) {
            Set<Id> collabIds = activeRowById.keySet();
            for (SObject visit : Database.query(
                'SELECT ' + String.join(visitFields, ', ') + ' FROM WOHI_Collaborator_Visit__c'
                + ' WHERE WOHI_Collaboration__c IN :collabIds AND Service_Request_Status__c = \'Active\' ORDER BY CreatedDate ASC'
            )) {
                ((List<Map<String, Object>>) activeRowById.get((Id) visit.get('WOHI_Collaboration__c')).get('visits'))
                    .add(valuesOf(visit, visitFields));
            }
        }

        // Sponsors: Active PPAs with Roles__c = Sponsor (as GET /GetProposalParticipantFull), each with its Contact's data
        Map<Id, List<SponsorDetail>> sponsorsByProposal = new Map<Id, List<SponsorDetail>>();
        for (Proposal_Participant_Association__c ppa : [
            SELECT Id, Proposal__c, Participant__c, Roles__c, Stage__c, Relationship_of_current_app_to_Host__c,
                   Added_for_Additional_Role__c, Notify_through_Email__c, Added_for_Full__c,
                   How_will_you_support_Applicant_s_career__c, Document_Uploaded__c, Document_Uploaded_for_Full__c,
                   Re_Notify_Count__c, First_Email_Sent_Date_and_Time__c,
                   Participant__r.Name, Participant__r.Salutation, Participant__r.FirstName, Participant__r.MiddleName,
                   Participant__r.LastName, Participant__r.Suffix, Participant__r.AccountId, Participant__r.Account.Name,
                   Participant__r.Email, Participant__r.Birthdate, Participant__r.Department, Participant__r.Gender__c,
                   Participant__r.Nationality__c, Participant__r.Position__c, Participant__r.Phone,
                   Participant__r.MailingStreet, Participant__r.MailingCity, Participant__r.MailingState,
                   Participant__r.MailingPostalCode, Participant__r.MailingCountry,
                   Participant__r.Research_Experience_After_Viva_Date_Yrs__c, Participant__r.Research_Experience_After_Viva_Date_Mont__c
            FROM Proposal_Participant_Association__c
            WHERE Proposal__c IN :proposalIds AND Participant__c != null AND Status__c = 'Active' AND Roles__c = 'Sponsor'
            ORDER BY CreatedDate ASC
        ]) {
            Contact con = ppa.Participant__r;
            SponsorDetail s = new SponsorDetail();
            s.ppaId = ppa.Id;
            s.contactId = ppa.Participant__c;
            s.name = con.Name;
            s.salutation = con.Salutation;
            s.firstName = con.FirstName;
            s.middleName = con.MiddleName;
            s.lastName = con.LastName;
            s.suffix = con.Suffix;
            s.accountId = con.AccountId;
            s.organisation = con.Account == null ? null : con.Account.Name;
            s.email = con.Email;
            s.birthdate = con.Birthdate;
            s.department = con.Department;
            s.gender = con.Gender__c;
            s.nationality = con.Nationality__c;
            s.currentPosition = con.Position__c;
            s.telePhone = con.Phone;
            s.mailingStreet = con.MailingStreet;
            s.mailingCity = con.MailingCity;
            s.mailingState = con.MailingState;
            s.mailingPostalCode = con.MailingPostalCode;
            s.mailingCountry = con.MailingCountry;
            s.experienceinMonths = con.Research_Experience_After_Viva_Date_Mont__c;
            s.experienceinYears = con.Research_Experience_After_Viva_Date_Yrs__c;
            s.role = ppa.Roles__c;
            s.stage = ppa.Stage__c;
            s.relationshipOfCurrentApplicant = ppa.Relationship_of_current_app_to_Host__c;
            s.howWillYouSupportApplicantsCareer = ppa.How_will_you_support_Applicant_s_career__c;
            s.partcipantAddedForFull = ppa.Added_for_Full__c;
            s.addedForAdditionalRoleInPPA = ppa.Added_for_Additional_Role__c;
            s.notifyThroughEmailForPPA = ppa.Notify_through_Email__c;
            s.documentUploadStatus = ppa.Document_Uploaded__c;
            s.documentUploadStatusForFull = ppa.Document_Uploaded_for_Full__c;
            s.reNotifyCountForPPA = ppa.Re_Notify_Count__c;
            s.firstEmailSentDateTimeForPPA = ppa.First_Email_Sent_Date_and_Time__c != null
                ? ppa.First_Email_Sent_Date_and_Time__c.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'') : null;
            if (!sponsorsByProposal.containsKey(ppa.Proposal__c)) {
                sponsorsByProposal.put(ppa.Proposal__c, new List<SponsorDetail>());
            }
            sponsorsByProposal.get(ppa.Proposal__c).add(s);
        }

        for (Integer i = 0; i < requests.size(); i++) {
            Service_Request__c sr = requests[i];
            if (sr.Request_Type__c != WOHI_COMPLETION_TYPE || sr.Active_Grant__c == null) {
                continue;
            }
            WohiCompletionDetail detail = new WohiCompletionDetail();
            detail.sponsors = sponsorsByProposal.containsKey(sr.Active_Grant__c)
                ? sponsorsByProposal.get(sr.Active_Grant__c) : new List<SponsorDetail>();
            detail.wohiCollaborations = activeByProposal.containsKey(sr.Active_Grant__c)
                ? activeByProposal.get(sr.Active_Grant__c) : new List<Map<String, Object>>();
            detail.wohiVisitServiceRequest = sponsorByProposal.containsKey(sr.Active_Grant__c)
                ? sponsorByProposal.get(sr.Active_Grant__c) : new List<Map<String, Object>>();
            response.records[i].wohiCompletion = detail;
        }
    }

    private static List<String> allFieldNames(Schema.SObjectType objectType) {
        List<String> names = new List<String>();
        for (Schema.SObjectField f : objectType.getDescribe().fields.getMap().values()) {
            if (f.getDescribe().isAccessible()) {
                names.add(f.getDescribe().getName());
            }
        }
        names.sort();
        return names;
    }

    private static PpaDetail toPpaDetail(Proposal_Participant_Association__c ppa) {
        PpaDetail d = new PpaDetail();
        d.id = ppa.Id;
        d.role = ppa.Roles__c;
        d.stage = ppa.Stage__c;
        d.status = ppa.Status__c;
        d.addedAtServiceRequest = ppa.Added_at_Service_Request__c;
        d.relationshipOfCurrentApplicant = ppa.Relationship_of_current_app_to_Host__c;
        d.howWillYouSupportApplicantsCareer = ppa.How_will_you_support_Applicant_s_career__c;
        d.notifyThroughEmail = ppa.Notify_through_Email__c;
        d.addedForFull = ppa.Added_for_Full__c;
        d.reNotifyCount = ppa.Re_Notify_Count__c;
        d.numberOfPostdocsTrained = ppa.Number_of_postdocs_trained_in_your_lab__c;
        d.shareYourPlanHowYouWillManage = ppa.Share_your_plan_how_you_will_manage__c;
        d.yourPresentPastRelevantGrants = ppa.Your_present_past_relevant_grants__c;
        d.howApplicationAlign = ppa.how_application_align__c;
        d.documentStatus = ppa.Document_Status__c;
        d.documentUrl = ppa.Document_URL__c;
        d.documentUploaded = ppa.Document_Uploaded__c;
        d.documentStatusForFull = ppa.Document_Status_for_Full__c;
        d.documentUrlForFull = ppa.Document_URL_for_Full__c;
        d.documentUploadedForFull = ppa.Document_Uploaded_for_Full__c;
        Contact c = ppa.Participant__r;
        if (c != null) {
            ContactDetail cd = new ContactDetail();
            cd.id = c.Id;
            cd.name = c.Name;
            cd.salutation = c.Salutation;
            cd.firstName = c.FirstName;
            cd.middleName = c.MiddleName;
            cd.lastName = c.LastName;
            cd.suffix = c.Suffix;
            cd.email = c.Email;
            cd.phone = c.Phone;
            cd.birthdate = c.Birthdate;
            cd.department = c.Department;
            cd.gender = c.Gender__c;
            cd.nationality = c.Nationality__c;
            cd.currentPosition = c.Position__c;
            cd.accountId = c.AccountId;
            cd.accountName = c.Account == null ? null : c.Account.Name;
            cd.mailingStreet = c.MailingStreet;
            cd.mailingCity = c.MailingCity;
            cd.mailingState = c.MailingState;
            cd.mailingPostalCode = c.MailingPostalCode;
            cd.mailingCountry = c.MailingCountry;
            d.contact = cd;
        }
        return d;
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
        public ParticipantChange participantChange;   // Sponsor / Supervisor Change only
        public ExtensionDetail extension;             // Extension Request only: aims (with monthly plan) and financial support
        public RelatedRecord maternityProposal;       // Maternity only: Active_Grant__r's Proposed/Requested start date + approval status
        public WohiCompletionDetail wohiCompletion;   // Submit WOHI completion only: the Proposal's WOHI collaborations and visits
    }

    public class WohiCompletionDetail {
        public List<Map<String, Object>> wohiCollaborations;        // each has a `visits` list
        public List<Map<String, Object>> wohiVisitServiceRequest;
        public List<SponsorDetail> sponsors;                        // Active Sponsor PPAs of the Proposal, with Contact data
    }

    // Same fields as GetProposalParticipantFullAPI's participants
    public class SponsorDetail {
        public Id ppaId;
        public Id contactId;
        public String name;
        public String salutation;
        public String firstName;
        public String middleName;
        public String lastName;
        public String suffix;
        public Id accountId;
        public String organisation;
        public String email;
        public Date birthdate;
        public String department;
        public String gender;
        public String nationality;
        public String currentPosition;
        public String telePhone;
        public String mailingStreet;
        public String mailingCity;
        public String mailingState;
        public String mailingPostalCode;
        public String mailingCountry;
        public Decimal experienceinMonths;
        public Decimal experienceinYears;
        public String role;
        public String stage;
        public String relationshipOfCurrentApplicant;
        public String howWillYouSupportApplicantsCareer;
        public Boolean partcipantAddedForFull;
        public Boolean addedForAdditionalRoleInPPA;
        public Boolean notifyThroughEmailForPPA;
        public Boolean documentUploadStatus;
        public Boolean documentUploadStatusForFull;
        public Decimal reNotifyCountForPPA;
        public String firstEmailSentDateTimeForPPA;
    }

    public class ExtensionDetail {
        public List<AimDetail> aims;
        public List<FinanceDetail> financialSupport;
    }

    public class AimDetail {
        public Id id;
        public String aim;
        public List<MonthDetail> months;
    }

    public class MonthDetail {
        public Id id;
        public Decimal month;
        public String description;
    }

    public class FinanceDetail {
        public Id id;
        public String financeHead;
        public Decimal estimatedExpTillCurrentEndDate;
        public Decimal projectExpExtensionPeriod;
    }

    public class ParticipantChange {
        public PpaDetail oldPpa;
        public PpaDetail newPpa;
    }

    public class PpaDetail {
        public Id id;
        public String role;
        public String stage;
        public String status;
        public Boolean addedAtServiceRequest;
        public String relationshipOfCurrentApplicant;
        public String howWillYouSupportApplicantsCareer;
        public Boolean notifyThroughEmail;
        public Boolean addedForFull;
        public Decimal reNotifyCount;
        public Decimal numberOfPostdocsTrained;
        public String shareYourPlanHowYouWillManage;
        public String yourPresentPastRelevantGrants;
        public String howApplicationAlign;
        public String documentStatus;
        public String documentUrl;
        public Boolean documentUploaded;
        public String documentStatusForFull;
        public String documentUrlForFull;
        public Boolean documentUploadedForFull;
        public ContactDetail contact;
    }

    public class ContactDetail {
        public Id id;
        public String name;
        public String salutation;
        public String firstName;
        public String middleName;
        public String lastName;
        public String suffix;
        public String email;
        public String phone;
        public Date birthdate;
        public String department;
        public String gender;
        public String nationality;
        public String currentPosition;
        public Id accountId;
        public String accountName;
        public String mailingStreet;
        public String mailingCity;
        public String mailingState;
        public String mailingPostalCode;
        public String mailingCountry;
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