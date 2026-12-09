public with sharing class ServiceRequestApprovalController {

    private static final String PENDING = 'Pending';
    private static final String UNDER_APPROVAL = 'Under Approval';
    private static final String ACCEPT = 'Accept';
    private static final String REJECT = 'Reject';
    private static final String RETURN_STATUS = 'Return';
    private static final String RESUBMITTED = 'Resubmitted';
    private static final String DATE_CHANGE_TYPE = 'Work Outside Host Institution (WOHI) - Date Change';
    private static final String VISIT_MODIFICATION_TYPE = 'WOHI Visit Modification';
    private static final String VISIT_ACCEPTED = 'Accepted';
    private static final String MATERNITY_TYPE = 'Maternity';
    private static final String EQUIPMENT_TYPE = 'Equipment Modification';
    private static final String EQUIPMENT_DROPPED = 'Dropped';
    private static final String EXTENSION_TYPE = 'Extension Request';
    private static final String STAFF_TYPE = 'Staff Modification';
    private static final String STAFF_REMOVE = 'Remove Staff';
    private static final String VISIT_ACTIVE = 'Active';
    private static final String VISIT_INACTIVE = 'Inactive';
    private static final String SPONSOR_TYPE = 'External Sponsor Modification (WOHI)';
    private static final String SPONSOR_REPLACE_OPTION = 'Replace Existing Sponsor';
    private static final String WOHI_DOCUMENT_MISSING = 'The WOHI has not submitted the required document.';
    private static final String SPONSOR_REPLACED = 'Replaced';
    private static final String HOST_TRANSFER_TYPE = 'Host Institution Transfer (HIT)';
    private static final String PARTICIPANT_CHANGE_TYPE = 'Sponsor / Supervisor Change';
    private static final String ASSIGNED_GRANT_TEAM = 'Grant Team';
    private static final String ASSIGNED_FINANCE_OFFICER = 'Finance Officer';
    private static final String ASSIGNED_FINANCE_MANAGER = 'Finance Manager';
    private static final Set<String> ASSIGNEES = new Set<String>{
        ASSIGNED_GRANT_TEAM, ASSIGNED_FINANCE_OFFICER, ASSIGNED_FINANCE_MANAGER
    };

    // Host Institution Transfer: records a team's decision (Approve / Reject / Return) on its own approval status field.
    // approver is the team making the decision: Grant Team (GM status), Finance Officer or Finance Manager. Blank = no change.
    private static void setApprovalStatus(Service_Request__c sr, String approver, String value) {
        if (approver == ASSIGNED_GRANT_TEAM) {
            sr.GM_Approval_Status__c = value;
        } else if (approver == ASSIGNED_FINANCE_OFFICER) {
            sr.FO_Approval_Status__c = value;
        } else if (approver == ASSIGNED_FINANCE_MANAGER) {
            sr.FM_Approval_Status__c = value;
        }
    }

    public class RequestRow {
        @AuraEnabled public Id id;
        @AuraEnabled public Id proposalRecordId;
        @AuraEnabled public String proposalId;
        @AuraEnabled public String applicantName;
        @AuraEnabled public String status;
        @AuraEnabled public String requestType;
        @AuraEnabled public String name;
        @AuraEnabled public Date createdDate;
        @AuraEnabled public String rejectionReason;
        // Host Institution Transfer: the team the request is with (Grant Team / Finance Officer / Finance Manager; blank = Grant Team)
        @AuraEnabled public String assignedTo;
        // Host Institution Transfer: each team's decision (Pending / Approve / Reject / Return)
        @AuraEnabled public String gmApprovalStatus;
        @AuraEnabled public String foApprovalStatus;
        @AuraEnabled public String fmApprovalStatus;
        // Return: what the reviewer needs clarified, and the applicant's reply once resubmitted
        @AuraEnabled public String needClarification;
        @AuraEnabled public String clarificationProvided;
        // WOHI - Date Change: the Collaborator Visit with its current and requested dates
        @AuraEnabled public Id visitId;
        @AuraEnabled public String visitName;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Date newStartDate;
        @AuraEnabled public Date newEndDate;
        @AuraEnabled public String visitStatus;
        // true when the pre-change dates came from the Service Request's Wohi Old Start / End date (stored on Accept)
        public Boolean hasStoredOldDates = false;
        // Maternity: leave period (From/To), rejoin date and justification
        @AuraEnabled public Date fromDate;
        @AuraEnabled public Date toDate;
        @AuraEnabled public Date rejoinDate;
        @AuraEnabled public String justification;
        // Closure of Grant: the Fellowship Closure date entered on the form
        @AuraEnabled public Date closureDate;
        // Extension Request: the proposal's current end date and the date the extension is requested to
        @AuraEnabled public Date proposalEndDate;
        @AuraEnabled public Date extensionRequestedTo;
        // Joining Report
        @AuraEnabled public String supportJoiningAt;
        @AuraEnabled public Date joinedDate;
        @AuraEnabled public String organizationName;
        @AuraEnabled public String designation;
        @AuraEnabled public Decimal grossMonthlySalary;
        // General Request: the short request type text and the details
        @AuraEnabled public String generalRequestType;
        @AuraEnabled public String details;
        // Ethics Approval Management (the validity period is From/To)
        @AuraEnabled public Boolean acknowledgementDeclaration;
        @AuraEnabled public String iecReferenceNumber;
        @AuraEnabled public String institutionName;
        @AuraEnabled public String natureOfWork;
        // Transfer Funds
        @AuraEnabled public String fromBudgetHead;
        @AuraEnabled public String toBudgetHead;
        @AuraEnabled public Decimal amountInr;
        @AuraEnabled public String justificationReason;
        // Host Institution Transfer (HIT)
        @AuraEnabled public String newHostInstitution;
        @AuraEnabled public String department;
        @AuraEnabled public String city;
        @AuraEnabled public String state;
        @AuraEnabled public String country;
        @AuraEnabled public Date proposedStartDate;
        @AuraEnabled public String considerations;
        @AuraEnabled public String infrastructure;
        @AuraEnabled public String transitionPlan;
        @AuraEnabled public String sponsorName;
        @AuraEnabled public String supervisorName;
        // Sponsor / Supervisor Change: the role, the participant being replaced and the new one (the request's PPA and its Old PPA)
        @AuraEnabled public String participantRole;
        @AuraEnabled public String replacedParticipant;
        @AuraEnabled public String newParticipant;
        // External Sponsor Modification (WOHI)
        @AuraEnabled public String dropReplaceSponsor;
        @AuraEnabled public String dropReplaceVisit;
        // Staff Modification
        @AuraEnabled public String changeProposedForStaff;
        @AuraEnabled public String targetBudgetHead;
        @AuraEnabled public Decimal amountRequired;
        @AuraEnabled public String reallocationPlan;
        @AuraEnabled public String specificChange;
        @AuraEnabled public String changeDetails;
        // Equipment Modification
        @AuraEnabled public String changeProposed;
        @AuraEnabled public String additionalFunds;
    }

    public class EquipmentRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Decimal quantity;
        @AuraEnabled public Decimal costPerItem;
        @AuraEnabled public Decimal totalCharges;
        @AuraEnabled public String status;
    }

    // Equipment Modification: the new Equipment on the request and the old one it replaces
    public class EquipmentComparison {
        @AuraEnabled public List<EquipmentRow> oldEquipment = new List<EquipmentRow>();
        @AuraEnabled public List<EquipmentRow> newEquipment = new List<EquipmentRow>();
    }

    public class StaffRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String role;
        @AuraEnabled public Decimal salary;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String status;
    }

    // Staff Modification: the new Staff Budget on the request and the old one it replaces
    public class StaffComparison {
        @AuraEnabled public List<StaffRow> oldStaff = new List<StaffRow>();
        @AuraEnabled public List<StaffRow> newStaff = new List<StaffRow>();
    }

    public class DocumentRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String documentType;
        @AuraEnabled public String uploadStatus;
        @AuraEnabled public String url;
        @AuraEnabled public String documentLink;
        // Title__c of the User Document: the question of the form it was uploaded against (Host Institution Transfer popup)
        @AuraEnabled public String title;
    }

    public class VisitModVisit {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String position;
        @AuraEnabled public String organisation;
        @AuraEnabled public String aim;
        @AuraEnabled public Decimal duration;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String changeRequest;
        @AuraEnabled public String serviceRequestStatus;
        @AuraEnabled public String changeDecision;   // Service_Request_Status2__c: Change Request / Accepted / Rejected
        @AuraEnabled public String roleLabel;
    }

    public class VisitModificationDetails {
        @AuraEnabled public String proposalId;
        @AuraEnabled public String requestName;
        @AuraEnabled public String requestType;
        @AuraEnabled public String dropReplace;
        @AuraEnabled public String justification;
        @AuraEnabled public String collaborationName;
        @AuraEnabled public List<VisitModVisit> visits = new List<VisitModVisit>();
    }

    // Host Institution Transfer View popup: the proposed new host (the Host Account of the Applicant Host Association added at
    // the Service Request), the participants added at the Service Request and the documents uploaded against it
    public class HostTransferDetails {
        @AuraEnabled public HostInfo host;
        @AuraEnabled public List<ParticipantInfo> participants = new List<ParticipantInfo>();
        @AuraEnabled public List<DocumentRow> documents = new List<DocumentRow>();
    }

    public class HostInfo {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String city;
        @AuraEnabled public String district;
        @AuraEnabled public String state;
        @AuraEnabled public String country;
        @AuraEnabled public String pincode;
        @AuraEnabled public String phone;
        @AuraEnabled public String email;
        @AuraEnabled public String isNonProfit;
    }

    public class ParticipantInfo {
        @AuraEnabled public Id id;
        @AuraEnabled public String role;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
    }

    // Sponsor / Supervisor Change View popup: the request's new Participant (PPA) and the old one it replaces (Old_PPA__c),
    // each with its Contact's data
    public class ParticipantChangeDetails {
        @AuraEnabled public String role;
        @AuraEnabled public ParticipantCard oldParticipant;
        @AuraEnabled public ParticipantCard newParticipant;
    }

    public class ParticipantCard {
        @AuraEnabled public Id ppaId;
        @AuraEnabled public Id contactId;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public String phone;
        @AuraEnabled public String institution;
        @AuraEnabled public String department;
        @AuraEnabled public String currentPosition;
        @AuraEnabled public String nationality;
        @AuraEnabled public String gender;
        @AuraEnabled public String ppaStatus;
    }

    // Copies of the old Collaboration's Visits, pointed at the new Collaboration (one query for both). EVERY writable field of
    // the Visit is copied (found by describe, so a field added later is copied too); the copy is made Active and each old
    // Visit is added to oldVisitsToInactivate. Nothing is copied when the new Collaboration already has Visits, so a repeat
    // can't duplicate them.
    private static List<WOHI_Collaborator_Visit__c> buildVisitCopies(
        Id oldCollaborationId, Id newCollaborationId, List<WOHI_Collaborator_Visit__c> oldVisitsToInactivate
    ) {
        // Old: copied only Name__c, Position__c, Organisation__c, Year__c, Duration_of_visit_in_months__c, Start_Date__c,
        // End_Date__c, Visit_is_related_to_Aim_Objective_No__c, Travel_type__c and Fellow_Grantee_Joining_Back_Date__c
        List<String> copyFields = new List<String>();
        for (Schema.SObjectField f : Schema.SObjectType.WOHI_Collaborator_Visit__c.fields.getMap().values()) {
            Schema.DescribeFieldResult d = f.getDescribe();
            if (d.isCreateable() && d.isAccessible()) {
                copyFields.add(d.getName());
            }
        }
        Set<Id> collaborationIds = new Set<Id>{ oldCollaborationId, newCollaborationId };
        String soql = 'SELECT Id, ' + String.join(copyFields, ', ') + ' FROM WOHI_Collaborator_Visit__c WHERE WOHI_Collaboration__c IN :collaborationIds';

        List<WOHI_Collaborator_Visit__c> copies = new List<WOHI_Collaborator_Visit__c>();
        List<WOHI_Collaborator_Visit__c> oldVisits = new List<WOHI_Collaborator_Visit__c>();
        Boolean newHasVisits = false;
        for (WOHI_Collaborator_Visit__c v : Database.query(soql)) {
            if (v.WOHI_Collaboration__c == newCollaborationId) {
                newHasVisits = true;
                continue;
            }
            WOHI_Collaborator_Visit__c copy = v.clone(false, true, false, false); // new record, every field value kept
            copy.WOHI_Collaboration__c = newCollaborationId;
            copy.Service_Request_Status__c = VISIT_ACTIVE;
            copies.add(copy);
            oldVisits.add(new WOHI_Collaborator_Visit__c(Id = v.Id, Service_Request_Status__c = VISIT_INACTIVE));
        }
        if (newHasVisits) {
            return new List<WOHI_Collaborator_Visit__c>();
        }
        oldVisitsToInactivate.addAll(oldVisits);
        return copies;
    }

    // The active values of the Request Type picklist, in picklist order. The component builds its Request Type
    // dropdown from this, so a value added to the picklist shows up without any code change.
    @AuraEnabled(cacheable=true)
    public static List<String> getRequestTypeValues() {
        List<String> values = new List<String>();
        for (Schema.PicklistEntry entry : Service_Request__c.Request_Type__c.getDescribe().getPicklistValues()) {
            if (entry.isActive()) {
                values.add(entry.getValue());
            }
        }
        return values;
    }

    // All Service Requests with the Proposal Id (via Active_Grant__c) and Applicant (Contact) name.
    // Search, sort and paging are done client-side, so the list is capped.
    @AuraEnabled
    public static List<RequestRow> getServiceRequests() {
        return loadRequests(null);
    }

    // Finance views: only Host Institution Transfer requests currently Assigned To the given team
    // (Finance Officer / Finance Manager, or Grant Team - a blank Assigned To counts as Grant Team).
    @AuraEnabled
    public static List<RequestRow> getServiceRequestsAssignedTo(String assignedTo) {
        if (!ASSIGNEES.contains(assignedTo)) {
            throw new AuraHandledException('Assigned To must be Grant Team, Finance Officer or Finance Manager.');
        }
        return loadRequests(assignedTo);
    }

    private static List<RequestRow> loadRequests(String assignedTo) {
        List<RequestRow> rows = new List<RequestRow>();
        Boolean filtered = assignedTo != null;
        String hostTransfer = HOST_TRANSFER_TYPE;
        Boolean grantTeam = assignedTo == ASSIGNED_GRANT_TEAM;
        // The Finance Officer also sees the requests already moved on to the Finance Manager (shown without actions)
        List<String> assignees = new List<String>{ assignedTo };
        if (assignedTo == ASSIGNED_FINANCE_OFFICER) {
            assignees.add(ASSIGNED_FINANCE_MANAGER);
        }
        try {
            String whereClause = filtered
                ? ' WHERE Request_Type__c = :hostTransfer AND (Assigned_To__c IN :assignees' + (grantTeam ? ' OR Assigned_To__c = null' : '') + ')'
                : '';
            String soql = 'SELECT ' +
                'Id, Name, CreatedDate, Status__c, Request_Type__c, Rejection_Reason__c, Assigned_To__c, ' +
                'GM_Approval_Status__c, FO_Approval_Status__c, FM_Approval_Status__c, ' +
                'Need_Clarification__c, Clarification_Provided__c, ' +
                'From__c, To__c, Rejoin_Date__c, Justification_for_Extension__c, Fellowship_Closure_date__c, ' +
                'Support_Joining_at__c, Joined_Date__c, Name_of_organization__c, Designation__c, ' +
                'Gross_monthly_salary__c, General_Request_Type__c, Details__c, ' +
                'Acknowledgement_Declaration__c, Ref_No_Communication_no_of_Final_IEC__c, ' +
                'Name_of_the_Institution_where_the_work__c, Nature_of_Work_Type_of_Study__c, ' +
                'FromBudgetHead__c, To_Budget_Head__c, Amount_INR__c, Justification_Reason__c, ' +
                'Name_of_Proposed_New_Host_institution__c, Department__c, City_Town__c, State__c, Country__c, ' +
                'Proposed_Start_Date_in_NHI__c, Considerations_led_for_this_institution__c, ' +
                'Existing_infrastructure_useful__c, Transition_plan_of_research_activity__c, ' +
                'Name_of_Sponsor_at_NHI__c, lFellowship_Supervisor_Name_at_NHI__c, ' +
                'Drop_replace_external_sponsor__c, Drop_Replace_Visit__c, ' +
                'Change_proposed_for_staff__c, Target_Budget_Head_for_Reallocation__c, ' +
                'Enter_the_amount_required__c, Reallocation_Plan_Impact__c, ' +
                'What_specific_change_is_being_proposed__c, Details_of_change_requested__c, ' +
                'What_is_the_change_proposed__c, additional_funds_required_for_change__c, ' +
                'Active_Grant__c, Active_Grant__r.Proposal_Id__c, Active_Grant__r.Proposed_End_Date__c, Proposal_Extended_Date__c, Applicant__r.Name, ' +
                'WOHI_Collaborator_Visit__c, WOHI_Collaborator_Visit__r.Name, ' +
                'WOHI_Collaborator_Visit__r.Start_Date__c, WOHI_Collaborator_Visit__r.End_Date__c, ' +
                'WOHI_Collaborator_Visit__r.New_Start_Date__c, WOHI_Collaborator_Visit__r.New_End_Date__c, ' +
                'WOHI_Collaborator_Visit__r.Service_Request_Status2__c, ' +
                'Wohi_Old_Start_date__c, Wohi_Old_End_date__c, ' +
                'Proposal_Participant_Association__r.Roles__c, Proposal_Participant_Association__r.Participant__r.Name, ' +
                'Proposal_Participant_Association__r.Old_PPA__r.Participant__r.Name ' +
                'FROM Service_Request__c' + whereClause + ' ORDER BY CreatedDate DESC LIMIT 2000';
            for (Service_Request__c sr : Database.query(soql)) {
                RequestRow row = new RequestRow();
                row.id = sr.Id;
                row.assignedTo = sr.Assigned_To__c;
                row.gmApprovalStatus = sr.GM_Approval_Status__c;
                row.foApprovalStatus = sr.FO_Approval_Status__c;
                row.fmApprovalStatus = sr.FM_Approval_Status__c;
                row.proposalRecordId = sr.Active_Grant__c;
                row.proposalId = sr.Active_Grant__r.Proposal_Id__c;
                row.applicantName = sr.Applicant__r.Name;
                row.status = sr.Status__c;
                row.requestType = sr.Request_Type__c;
                row.name = sr.Name;
                row.createdDate = sr.CreatedDate.date();
                row.rejectionReason = sr.Rejection_Reason__c;
                row.needClarification = sr.Need_Clarification__c;
                row.clarificationProvided = sr.Clarification_Provided__c;
                row.fromDate = sr.From__c;
                row.toDate = sr.To__c;
                row.rejoinDate = sr.Rejoin_Date__c;
                row.justification = sr.Justification_for_Extension__c;
                row.closureDate = sr.Fellowship_Closure_date__c;
                row.proposalEndDate = sr.Active_Grant__r?.Proposed_End_Date__c;
                row.extensionRequestedTo = sr.Proposal_Extended_Date__c;
                row.supportJoiningAt = sr.Support_Joining_at__c;
                row.joinedDate = sr.Joined_Date__c;
                row.organizationName = sr.Name_of_organization__c;
                row.designation = sr.Designation__c;
                row.grossMonthlySalary = sr.Gross_monthly_salary__c;
                row.generalRequestType = sr.General_Request_Type__c;
                row.details = sr.Details__c;
                row.acknowledgementDeclaration = sr.Acknowledgement_Declaration__c;
                row.iecReferenceNumber = sr.Ref_No_Communication_no_of_Final_IEC__c;
                row.institutionName = sr.Name_of_the_Institution_where_the_work__c;
                row.natureOfWork = sr.Nature_of_Work_Type_of_Study__c;
                row.fromBudgetHead = sr.FromBudgetHead__c;
                row.toBudgetHead = sr.To_Budget_Head__c;
                row.amountInr = sr.Amount_INR__c;
                row.justificationReason = sr.Justification_Reason__c;
                row.newHostInstitution = sr.Name_of_Proposed_New_Host_institution__c;
                row.department = sr.Department__c;
                row.city = sr.City_Town__c;
                row.state = sr.State__c;
                row.country = sr.Country__c;
                row.proposedStartDate = sr.Proposed_Start_Date_in_NHI__c;
                row.considerations = sr.Considerations_led_for_this_institution__c;
                row.infrastructure = sr.Existing_infrastructure_useful__c;
                row.transitionPlan = sr.Transition_plan_of_research_activity__c;
                row.sponsorName = sr.Name_of_Sponsor_at_NHI__c;
                row.supervisorName = sr.lFellowship_Supervisor_Name_at_NHI__c;
                row.dropReplaceSponsor = sr.Drop_replace_external_sponsor__c;
                row.dropReplaceVisit = sr.Drop_Replace_Visit__c;
                row.changeProposedForStaff = sr.Change_proposed_for_staff__c;
                row.targetBudgetHead = sr.Target_Budget_Head_for_Reallocation__c;
                row.amountRequired = sr.Enter_the_amount_required__c;
                row.reallocationPlan = stripHtml(sr.Reallocation_Plan_Impact__c);
                row.specificChange = stripHtml(sr.What_specific_change_is_being_proposed__c);
                row.changeDetails = stripHtml(sr.Details_of_change_requested__c);
                row.changeProposed = sr.What_is_the_change_proposed__c;
                row.additionalFunds = stripHtml(sr.additional_funds_required_for_change__c);
                row.visitId = sr.WOHI_Collaborator_Visit__c;
                row.visitName = sr.WOHI_Collaborator_Visit__r.Name;
                row.startDate = sr.WOHI_Collaborator_Visit__r.Start_Date__c;
                row.endDate = sr.WOHI_Collaborator_Visit__r.End_Date__c;
                // WOHI - Date Change: Wohi Old Start / End date (stored on the Service Request when it was accepted)
                // win over the Visit's Start / End Date, which are overwritten on Accept
                if (sr.Wohi_Old_Start_date__c != null || sr.Wohi_Old_End_date__c != null) {
                    row.hasStoredOldDates = true;
                    row.startDate = sr.Wohi_Old_Start_date__c != null ? sr.Wohi_Old_Start_date__c : row.startDate;
                    row.endDate = sr.Wohi_Old_End_date__c != null ? sr.Wohi_Old_End_date__c : row.endDate;
                }
                row.newStartDate = sr.WOHI_Collaborator_Visit__r.New_Start_Date__c;
                row.newEndDate = sr.WOHI_Collaborator_Visit__r.New_End_Date__c;
                row.visitStatus = sr.WOHI_Collaborator_Visit__r.Service_Request_Status2__c;
                row.participantRole = sr.Proposal_Participant_Association__r?.Roles__c;
                row.newParticipant = sr.Proposal_Participant_Association__r?.Participant__r?.Name;
                row.replacedParticipant = sr.Proposal_Participant_Association__r?.Old_PPA__r?.Participant__r?.Name;
                rows.add(row);
            }
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        applyAcceptedDateChangeHistory(rows);
        return rows;
    }

    // WOHI - Date Change: once accepted, the Visit's Start_Date__c/End_Date__c are overwritten with the
    // requested New_Start_Date__c/New_End_Date__c (see decision logic below), so the live fields no longer
    // hold the pre-change dates. For accepted rows, replace startDate/endDate with the pre-change values
    // captured in WOHI_Collaborator_Visit_History__c by FieldHistoryTrackerUtil when those fields changed.
    private static void applyAcceptedDateChangeHistory(List<RequestRow> rows) {
        Set<Id> visitIds = new Set<Id>();
        for (RequestRow row : rows) {
            if (row.requestType == DATE_CHANGE_TYPE && row.status == ACCEPT && row.visitId != null && !row.hasStoredOldDates) {
                visitIds.add(row.visitId);
            }
        }
        if (visitIds.isEmpty()) {
            return;
        }

        // Keyed by visitId + '|' + Field_Name__c label; first row per key is the latest (query is ordered DESC).
        Map<String, String> latestOldValueByVisitAndField = new Map<String, String>();
        for (WOHI_Collaborator_Visit_History__c h : [
            SELECT WOHI_Collaborator_Visit__c, Field_Name__c, Old_Value__c
            FROM WOHI_Collaborator_Visit_History__c
            WHERE WOHI_Collaborator_Visit__c IN :visitIds
              AND Field_Name__c IN ('Start Date', 'End Date')
            ORDER BY Changed_On__c DESC
        ]) {
            String key = h.WOHI_Collaborator_Visit__c + '|' + h.Field_Name__c;
            if (!latestOldValueByVisitAndField.containsKey(key)) {
                latestOldValueByVisitAndField.put(key, h.Old_Value__c);
            }
        }
        if (latestOldValueByVisitAndField.isEmpty()) {
            return;
        }

        for (RequestRow row : rows) {
            if (row.requestType != DATE_CHANGE_TYPE || row.status != ACCEPT || row.visitId == null || row.hasStoredOldDates) {
                continue;
            }
            String oldStartText = latestOldValueByVisitAndField.get(row.visitId + '|Start Date');
            String oldEndText = latestOldValueByVisitAndField.get(row.visitId + '|End Date');
            if (String.isNotBlank(oldStartText)) {
                try {
                    row.startDate = Date.parse(oldStartText);
                } catch (Exception e) {
                    System.debug('Could not parse history Start Date "' + oldStartText + '" for visit ' + row.visitId);
                }
            }
            if (String.isNotBlank(oldEndText)) {
                try {
                    row.endDate = Date.parse(oldEndText);
                } catch (Exception e) {
                    System.debug('Could not parse history End Date "' + oldEndText + '" for visit ' + row.visitId);
                }
            }
        }
    }

    // Rich text -> plain text for the list ('<p>a</p><p><br></p>' -> 'a')
    @TestVisible
    private static String stripHtml(String html) {
        if (String.isBlank(html)) {
            return html;
        }
        String text = html.replaceAll('(?i)<br\\s*/?>|</p>|</li>', ' ').replaceAll('<[^>]+>', '');
        text = text.replace('&nbsp;', ' ').replace('&amp;', '&').replace('&lt;', '<').replace('&gt;', '>')
            .replace('&quot;', '"').replace('&#39;', '\'');
        return text.normalizeSpace();
    }

    // Staff Modification: the new Staff Budget on the request and the old Staff Budget it replaces
    // (the new record's Staff_Budget_replaced_with__c points at the old one). One of each for now.
    @AuraEnabled
    public static StaffComparison getStaffBudgets(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        StaffComparison result = new StaffComparison();
        try {
            List<Service_Request__c> srs = [
                SELECT Staff_Budget__c FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
            ];
            if (srs.isEmpty() || srs[0].Staff_Budget__c == null) {
                return result;
            }
            Staff_Budget__c newBudget = [
                SELECT Id, Name, Job_Title__c, Other_Job_title__c, Total__c, Start_Date__c, End_Date__c, Status__c,
                       Staff_Budget_replaced_with__c
                FROM Staff_Budget__c WHERE Id = :srs[0].Staff_Budget__c LIMIT 1
            ];
            result.newStaff.add(toStaffRow(newBudget));
            if (newBudget.Staff_Budget_replaced_with__c != null) {
                for (Staff_Budget__c oldBudget : [
                    SELECT Id, Name, Job_Title__c, Other_Job_title__c, Total__c, Start_Date__c, End_Date__c, Status__c
                    FROM Staff_Budget__c WHERE Id = :newBudget.Staff_Budget_replaced_with__c
                ]) {
                    result.oldStaff.add(toStaffRow(oldBudget));
                }
            }
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return result;
    }

    // Equipment Modification: the new Equipment on the request and the old Equipment it replaces
    // (the new record's Old_Equipment_Id__c points at the old one). Adding gives no old row.
    @AuraEnabled
    public static EquipmentComparison getEquipmentBudgets(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        EquipmentComparison result = new EquipmentComparison();
        try {
            List<Service_Request__c> srs = [
                SELECT Equipment__c FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
            ];
            if (srs.isEmpty() || srs[0].Equipment__c == null) {
                return result;
            }
            Equipment__c newItem = [
                SELECT Id, Name, Equipment_Name__c, Quantity__c, Cost_per_Item__c, Total_Charges__c, Equipment_Status__c,
                       Old_Equipment_Id__c
                FROM Equipment__c WHERE Id = :srs[0].Equipment__c LIMIT 1
            ];
            result.newEquipment.add(toEquipmentRow(newItem));
            if (newItem.Old_Equipment_Id__c != null) {
                for (Equipment__c oldItem : [
                    SELECT Id, Name, Equipment_Name__c, Quantity__c, Cost_per_Item__c, Total_Charges__c, Equipment_Status__c
                    FROM Equipment__c WHERE Id = :newItem.Old_Equipment_Id__c
                ]) {
                    result.oldEquipment.add(toEquipmentRow(oldItem));
                }
            }
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return result;
    }

    private static EquipmentRow toEquipmentRow(Equipment__c e) {
        EquipmentRow row = new EquipmentRow();
        row.id = e.Id;
        row.name = String.isNotBlank(e.Equipment_Name__c) ? e.Equipment_Name__c : e.Name;
        row.quantity = e.Quantity__c;
        row.costPerItem = e.Cost_per_Item__c;
        row.totalCharges = e.Total_Charges__c;
        row.status = e.Equipment_Status__c;
        return row;
    }

    private static StaffRow toStaffRow(Staff_Budget__c b) {
        StaffRow row = new StaffRow();
        row.id = b.Id;
        row.name = b.Name;
        row.role = (b.Job_Title__c == 'Other' && String.isNotBlank(b.Other_Job_title__c)) ? b.Other_Job_title__c : b.Job_Title__c;
        row.salary = b.Total__c;
        row.startDate = b.Start_Date__c;
        row.endDate = b.End_Date__c;
        row.status = b.Status__c;
        return row;
    }

    // The User Documents uploaded against one Service Request. The link is URL__c, falling back to
    // Document_Link__c (same convention as the interview documents viewer).
    @AuraEnabled
    public static List<DocumentRow> getDocuments(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        List<DocumentRow> docs = new List<DocumentRow>();
        try {
            for (User_Documents__c d : [
                SELECT Id, Name, User_Document_Name__c, Title__c, Documen_type__c, Upload_Status__c,
                       URL__c, Document_Link__c
                FROM User_Documents__c
                WHERE Service_Request__c = :serviceRequestId
                ORDER BY CreatedDate
            ]) {
                DocumentRow row = new DocumentRow();
                row.id = d.Id;
                row.documentLink = d.Document_Link__c;
                row.url = String.isNotBlank(d.URL__c) ? d.URL__c : d.Document_Link__c;
                row.documentType = d.Documen_type__c;
                row.uploadStatus = d.Upload_Status__c;
                row.title = d.Title__c;
                row.name = String.isNotBlank(d.User_Document_Name__c) ? d.User_Document_Name__c
                    : (String.isNotBlank(d.Title__c) ? d.Title__c : fileNameFromUrl(row.url, d.Name));
                docs.add(row);
            }
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return docs;
    }

    @AuraEnabled
    public static VisitModificationDetails getVisitModificationDetails(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        VisitModificationDetails result = new VisitModificationDetails();
        try {
            List<Service_Request__c> srs = [
                SELECT Id, Name, Request_Type__c, Drop_Replace_Visit__c, Justification_Reason__c,
                       Active_Grant__r.Proposal_Id__c, WOHI_Collaborator_Visit__c
                FROM Service_Request__c
                WHERE Id = :serviceRequestId
                LIMIT 1
            ];
            if (srs.isEmpty()) {
                return result;
            }
            Service_Request__c sr = srs[0];
            result.requestName = sr.Name;
            result.requestType = sr.Request_Type__c;
            result.dropReplace = sr.Drop_Replace_Visit__c;
            result.justification = sr.Justification_Reason__c;
            result.proposalId = sr.Active_Grant__r.Proposal_Id__c;
            if (sr.WOHI_Collaborator_Visit__c == null) {
                return result;
            }
            WOHI_Collaborator_Visit__c visit = [
                SELECT Id, Name, Name__c, Position__c, Organisation__c,
                       Visit_is_related_to_Aim_Objective_No__c, Duration_of_visit_in_months__c,
                       Start_Date__c, End_Date__c, Change_Request__c, Service_Request_Status__c, Service_Request_Status2__c,
                       WOHI_Collaboration__r.Full_Name__c, WOHI_Collaboration__r.Name,
                       WOHI_Collaborator_Visit_Replaced_With__c
                FROM WOHI_Collaborator_Visit__c
                WHERE Id = :sr.WOHI_Collaborator_Visit__c
                LIMIT 1
            ];
            result.collaborationName = String.isNotBlank(visit.WOHI_Collaboration__r.Full_Name__c)
                ? visit.WOHI_Collaboration__r.Full_Name__c
                : visit.WOHI_Collaboration__r.Name;
            Boolean isReplace = sr.Drop_Replace_Visit__c == 'Replace';
            result.visits.add(toVisitModVisit(visit, isReplace ? 'New visit' : 'Visit'));
            if (isReplace && visit.WOHI_Collaborator_Visit_Replaced_With__c != null) {
                for (WOHI_Collaborator_Visit__c oldVisit : [
                    SELECT Id, Name, Name__c, Position__c, Organisation__c,
                           Visit_is_related_to_Aim_Objective_No__c, Duration_of_visit_in_months__c,
                           Start_Date__c, End_Date__c, Change_Request__c, Service_Request_Status__c, Service_Request_Status2__c
                    FROM WOHI_Collaborator_Visit__c
                    WHERE Id = :visit.WOHI_Collaborator_Visit_Replaced_With__c
                ]) {
                    result.visits.add(toVisitModVisit(oldVisit, 'Visit being replaced'));
                }
            }
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return result;
    }

    private static VisitModVisit toVisitModVisit(WOHI_Collaborator_Visit__c v, String roleLabel) {
        VisitModVisit row = new VisitModVisit();
        row.id = v.Id;
        row.name = String.isNotBlank(v.Name__c) ? v.Name__c : v.Name;
        row.position = v.Position__c;
        row.organisation = v.Organisation__c;
        row.aim = v.Visit_is_related_to_Aim_Objective_No__c;
        row.duration = v.Duration_of_visit_in_months__c;
        row.startDate = v.Start_Date__c;
        row.endDate = v.End_Date__c;
        row.changeRequest = v.Change_Request__c;
        row.serviceRequestStatus = v.Service_Request_Status__c;
        row.changeDecision = v.Service_Request_Status2__c;
        row.roleLabel = roleLabel;
        return row;
    }

    // External Sponsor Modification (WOHI) View popup: the sponsor being dropped / replaced with its Visits, and for a Replace
    // the new WOHI Collaboration (the one on the request) with the fields the applicant entered.
    public class SponsorVisit {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String position;
        @AuraEnabled public String organisation;
        @AuraEnabled public String aim;
        @AuraEnabled public String travelType;
        @AuraEnabled public Decimal duration;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
    }

    public class SponsorModificationDetails {
        @AuraEnabled public String dropReplace;
        @AuraEnabled public String justification;
        @AuraEnabled public String existingSponsorName;
        @AuraEnabled public List<SponsorVisit> visits = new List<SponsorVisit>();
        @AuraEnabled public String title;
        @AuraEnabled public String firstName;
        @AuraEnabled public String lastName;
        @AuraEnabled public String email;
        @AuraEnabled public String department;
        @AuraEnabled public String currentPosition;
    }

    @AuraEnabled
    public static SponsorModificationDetails getSponsorModificationDetails(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        SponsorModificationDetails result = new SponsorModificationDetails();
        try {
            List<Service_Request__c> srs = [
                SELECT Id, Drop_replace_external_sponsor__c, Justification_Reason__c, WOHI_Collaboration__c,
                       WOHI_Collaboration__r.Title__c, WOHI_Collaboration__r.FirstName__c, WOHI_Collaboration__r.Last_Name__c,
                       WOHI_Collaboration__r.Email__c, WOHI_Collaboration__r.Department__c, WOHI_Collaboration__r.Current_Position__c,
                       WOHI_Collaboration__r.WOHI_Collaboration_Replace_With__c
                FROM Service_Request__c
                WHERE Id = :serviceRequestId
                LIMIT 1
            ];
            if (srs.isEmpty()) {
                return result;
            }
            Service_Request__c sr = srs[0];
            result.dropReplace = sr.Drop_replace_external_sponsor__c;
            result.justification = sr.Justification_Reason__c;
            WOHI_Collaboration__c newCollab = sr.WOHI_Collaboration__r;
            if (newCollab != null) {
                result.title = newCollab.Title__c;
                result.firstName = newCollab.FirstName__c;
                result.lastName = newCollab.Last_Name__c;
                result.email = newCollab.Email__c;
                result.department = newCollab.Department__c;
                result.currentPosition = newCollab.Current_Position__c;
            }
            // Replace: the request's Collaboration is the NEW sponsor and points at the old one (Replace With).
            // Drop: the request's Collaboration is the one being dropped.
            Id existingId = sr.Drop_replace_external_sponsor__c == SPONSOR_REPLACE_OPTION
                && newCollab != null && newCollab.WOHI_Collaboration_Replace_With__c != null
                ? newCollab.WOHI_Collaboration_Replace_With__c
                : sr.WOHI_Collaboration__c;
            if (existingId == null) {
                return result;
            }
            for (WOHI_Collaboration__c c : [
                SELECT Full_Name__c, Name FROM WOHI_Collaboration__c WHERE Id = :existingId LIMIT 1
            ]) {
                result.existingSponsorName = String.isNotBlank(c.Full_Name__c) ? c.Full_Name__c : c.Name;
            }
            for (WOHI_Collaborator_Visit__c v : [
                SELECT Id, Name, Name__c, Position__c, Organisation__c, Visit_is_related_to_Aim_Objective_No__c,
                       Travel_type__c, Duration_of_visit_in_months__c, Start_Date__c, End_Date__c
                FROM WOHI_Collaborator_Visit__c
                WHERE WOHI_Collaboration__c = :existingId
                ORDER BY Start_Date__c NULLS LAST, CreatedDate
            ]) {
                SponsorVisit sv = new SponsorVisit();
                sv.id = v.Id;
                sv.name = String.isNotBlank(v.Name__c) ? v.Name__c : v.Name;
                sv.position = v.Position__c;
                sv.organisation = v.Organisation__c;
                sv.aim = v.Visit_is_related_to_Aim_Objective_No__c;
                sv.travelType = v.Travel_type__c;
                sv.duration = v.Duration_of_visit_in_months__c;
                sv.startDate = v.Start_Date__c;
                sv.endDate = v.End_Date__c;
                result.visits.add(sv);
            }
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return result;
    }

    // Extension Request View popup: the request's own fields, the proposal's end date, milestones and the coordinator's
    // patents / publications (read live from the Proposal), the aims with their monthly plan and the financial support rows.
    public class ExtensionMonth {
        @AuraEnabled public Decimal month;
        @AuraEnabled public String description;
    }

    public class ExtensionAim {
        @AuraEnabled public Id id;
        @AuraEnabled public String aim;
        @AuraEnabled public List<ExtensionMonth> months = new List<ExtensionMonth>();
    }

    public class ExtensionFinance {
        @AuraEnabled public String financeHead;
        @AuraEnabled public Decimal estimatedExpTillCurrentEndDate;
        @AuraEnabled public Decimal projectExpExtensionPeriod;
    }

    public class ExtensionMilestone {
        @AuraEnabled public Id id;
        @AuraEnabled public String milestone;
        @AuraEnabled public String deliverables;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String location;
    }

    public class ExtensionPatent {
        @AuraEnabled public Id id;
        @AuraEnabled public String title;
        @AuraEnabled public String inventors;
        @AuraEnabled public String grantingAgency;
        @AuraEnabled public String patentNumber;
        @AuraEnabled public Date filingDate;
        @AuraEnabled public Date grantedDate;
        @AuraEnabled public String status;
    }

    public class ExtensionPublication {
        @AuraEnabled public Id id;
        @AuraEnabled public String title;
        @AuraEnabled public String applicantRole;
        @AuraEnabled public Decimal citations;
        @AuraEnabled public String authorNames;
        @AuraEnabled public String journalName;
        @AuraEnabled public String pmid;
    }

    public class ExtensionDetails {
        @AuraEnabled public String proposalId;
        @AuraEnabled public Date proposalEndDate;
        @AuraEnabled public Date extensionRequestedTo;
        @AuraEnabled public String justificationOfExtension;
        @AuraEnabled public String explanationForDelay;
        @AuraEnabled public String transitionPlan;
        @AuraEnabled public String fundReallocation;
        @AuraEnabled public String justification;
        @AuraEnabled public List<ExtensionAim> aims = new List<ExtensionAim>();
        @AuraEnabled public List<ExtensionFinance> financialSupport = new List<ExtensionFinance>();
        @AuraEnabled public List<ExtensionMilestone> milestones = new List<ExtensionMilestone>();
        @AuraEnabled public List<ExtensionPatent> patents = new List<ExtensionPatent>();
        @AuraEnabled public List<ExtensionPublication> publications = new List<ExtensionPublication>();
    }

    @AuraEnabled
    public static ExtensionDetails getExtensionDetails(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        ExtensionDetails result = new ExtensionDetails();
        try {
            List<Service_Request__c> requests = [
                SELECT Id, Active_Grant__c, Active_Grant__r.Proposal_Id__c, Active_Grant__r.Proposed_End_Date__c,
                       Proposal_Extended_Date__c, Justification_the_extension_request__c, Provide_an_explanation_for_delay__c,
                       Transition_plan_of_research_activity__c, Any_fund_re_allocation__c, Justification_for_Extension__c
                FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
            ];
            if (requests.isEmpty()) {
                throw new AuraHandledException('Service Request not found.');
            }
            Service_Request__c sr = requests[0];
            result.proposalId = sr.Active_Grant__r?.Proposal_Id__c;
            result.proposalEndDate = sr.Active_Grant__r?.Proposed_End_Date__c;
            result.extensionRequestedTo = sr.Proposal_Extended_Date__c;
            result.justificationOfExtension = sr.Justification_the_extension_request__c;
            result.explanationForDelay = sr.Provide_an_explanation_for_delay__c;
            result.transitionPlan = sr.Transition_plan_of_research_activity__c;
            result.fundReallocation = sr.Any_fund_re_allocation__c;
            result.justification = sr.Justification_for_Extension__c;

            Map<Id, ExtensionAim> aimById = new Map<Id, ExtensionAim>();
            for (Extended_Request__c er : [
                SELECT Id, Aim__c FROM Extended_Request__c WHERE Service_Request__c = :serviceRequestId ORDER BY CreatedDate, Id
            ]) {
                ExtensionAim a = new ExtensionAim();
                a.id = er.Id;
                a.aim = er.Aim__c;
                aimById.put(er.Id, a);
                result.aims.add(a);
            }
            if (!aimById.isEmpty()) {
                Set<Id> aimIds = aimById.keySet();
                for (Monthly_Wise_Plan__c m : [
                    SELECT Extended_Request__c, Month__c, Description__c FROM Monthly_Wise_Plan__c
                    WHERE Extended_Request__c IN :aimIds ORDER BY Month__c, Id
                ]) {
                    ExtensionMonth em = new ExtensionMonth();
                    em.month = m.Month__c;
                    em.description = m.Description__c;
                    aimById.get(m.Extended_Request__c).months.add(em);
                }
            }
            for (Financial_Support__c f : [
                SELECT Finance_Head__c, Estimated_Exp_Till_Current_End_Date__c, Project_Exp_Extension_Period__c
                FROM Financial_Support__c WHERE Service_Request__c = :serviceRequestId ORDER BY CreatedDate, Id
            ]) {
                ExtensionFinance ef = new ExtensionFinance();
                ef.financeHead = f.Finance_Head__c;
                ef.estimatedExpTillCurrentEndDate = f.Estimated_Exp_Till_Current_End_Date__c;
                ef.projectExpExtensionPeriod = f.Project_Exp_Extension_Period__c;
                result.financialSupport.add(ef);
            }

            Id proposalId = sr.Active_Grant__c;
            if (proposalId != null) {
                for (Project_Milestone__c pm : [
                    SELECT Id, Milestone__c, Deliverables_mapped_to_the_objective__c, Start_Date__c, End_Date__c,
                           Location_Expected_to_Deliver_Milestone__c
                    FROM Project_Milestone__c WHERE Proposal__c = :proposalId
                    ORDER BY Start_Date__c ASC NULLS LAST, CreatedDate ASC
                ]) {
                    ExtensionMilestone m = new ExtensionMilestone();
                    m.id = pm.Id;
                    m.milestone = pm.Milestone__c;
                    m.deliverables = pm.Deliverables_mapped_to_the_objective__c;
                    m.startDate = pm.Start_Date__c;
                    m.endDate = pm.End_Date__c;
                    m.location = pm.Location_Expected_to_Deliver_Milestone__c;
                    result.milestones.add(m);
                }
                Set<Id> apaIds = new Set<Id>();
                for (Applicant_Proposal_Association__c apa : [
                    SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c = :proposalId AND Is_Coordinator__c = TRUE
                ]) {
                    apaIds.add(apa.Id);
                }
                if (!apaIds.isEmpty()) {
                    for (Patents__c p : [
                        SELECT Id, Title__c, Inventors__c, Granting_Agency_Country__c, Patent_Number__c, Filing_Granted_Date__c,
                               Granted_Date__c, Status__c
                        FROM Patents__c WHERE Applicant_Proposal_Association__c IN :apaIds ORDER BY CreatedDate ASC
                    ]) {
                        ExtensionPatent ep = new ExtensionPatent();
                        ep.id = p.Id;
                        ep.title = p.Title__c;
                        ep.inventors = p.Inventors__c;
                        ep.grantingAgency = p.Granting_Agency_Country__c;
                        ep.patentNumber = p.Patent_Number__c;
                        ep.filingDate = p.Filing_Granted_Date__c;
                        ep.grantedDate = p.Granted_Date__c;
                        ep.status = p.Status__c;
                        result.patents.add(ep);
                    }
                    for (Publications__c p : [
                        SELECT Id, Title__c, Applicant_Role__c, Number_of_citations_at_present__c, Author_Names__c, Journal_Name__c,
                               PMID_DOI_URL__c
                        FROM Publications__c WHERE Applicant_Proposal_Association__c IN :apaIds
                        ORDER BY Date_of_Publication__c DESC NULLS LAST, CreatedDate ASC
                    ]) {
                        ExtensionPublication ep = new ExtensionPublication();
                        ep.id = p.Id;
                        ep.title = p.Title__c;
                        ep.applicantRole = p.Applicant_Role__c;
                        ep.citations = p.Number_of_citations_at_present__c;
                        ep.authorNames = p.Author_Names__c;
                        ep.journalName = p.Journal_Name__c;
                        ep.pmid = p.PMID_DOI_URL__c;
                        result.publications.add(ep);
                    }
                }
            }
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return result;
    }

    // Sponsor / Supervisor Change View popup. The request points at the NEW Participant (Proposal_Participant_Association__c);
    // its Old_PPA__c is the one it replaces. Each card carries the Contact's data. Either card is null when it is not there.
    @AuraEnabled
    public static ParticipantChangeDetails getParticipantChangeDetails(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        ParticipantChangeDetails result = new ParticipantChangeDetails();
        try {
            List<Service_Request__c> requests = [
                SELECT Id, Proposal_Participant_Association__c FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
            ];
            if (requests.isEmpty()) {
                throw new AuraHandledException('Service Request not found.');
            }
            Id newPpaId = requests[0].Proposal_Participant_Association__c;
            if (newPpaId == null) {
                return result;
            }
            Map<Id, Proposal_Participant_Association__c> ppas = new Map<Id, Proposal_Participant_Association__c>([
                SELECT Id, Roles__c, Status__c, Old_PPA__c, Participant__c, Participant__r.Name, Participant__r.Salutation,
                       Participant__r.Email, Participant__r.Phone, Participant__r.Department, Participant__r.Position__c,
                       Participant__r.Nationality__c, Participant__r.Gender__c, Participant__r.Account.Name
                FROM Proposal_Participant_Association__c WHERE Id = :newPpaId
            ]);
            Proposal_Participant_Association__c newPpa = ppas.get(newPpaId);
            if (newPpa == null) {
                return result;
            }
            result.role = newPpa.Roles__c;
            result.newParticipant = toParticipantCard(newPpa);
            if (newPpa.Old_PPA__c != null) {
                Id oldPpaId = newPpa.Old_PPA__c;
                for (Proposal_Participant_Association__c oldPpa : [
                    SELECT Id, Roles__c, Status__c, Old_PPA__c, Participant__c, Participant__r.Name, Participant__r.Salutation,
                           Participant__r.Email, Participant__r.Phone, Participant__r.Department, Participant__r.Position__c,
                           Participant__r.Nationality__c, Participant__r.Gender__c, Participant__r.Account.Name
                    FROM Proposal_Participant_Association__c WHERE Id = :oldPpaId
                ]) {
                    result.oldParticipant = toParticipantCard(oldPpa);
                    if (String.isBlank(result.role)) {
                        result.role = oldPpa.Roles__c;
                    }
                }
            }
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return result;
    }

    private static ParticipantCard toParticipantCard(Proposal_Participant_Association__c ppa) {
        ParticipantCard card = new ParticipantCard();
        card.ppaId = ppa.Id;
        card.ppaStatus = ppa.Status__c;
        Contact c = ppa.Participant__r;
        if (c != null) {
            card.contactId = c.Id;
            // Contact.Name has no salutation, so it goes in front when there is one
            card.name = String.isBlank(c.Salutation) ? c.Name : c.Salutation + ' ' + c.Name;
            card.email = c.Email;
            card.phone = c.Phone;
            card.institution = c.Account?.Name;
            card.department = c.Department;
            card.currentPosition = c.Position__c;
            card.nationality = c.Nationality__c;
            card.gender = c.Gender__c;
        }
        return card;
    }

    // Host Institution Transfer View popup. The proposed new host is the Host Account of the Applicant Host Association
    // added at the Service Request (Added_at_Service_Request__c) on the request's proposal: the one whose Account name is the
    // request's Name of Proposed New Host Institution, else the latest. Participants are the PPAs added at the Service Request.
    @AuraEnabled
    public static HostTransferDetails getHostTransferDetails(Id serviceRequestId) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        HostTransferDetails result = new HostTransferDetails();
        try {
            List<Service_Request__c> requests = [
                SELECT Id, Active_Grant__c, Name_of_Proposed_New_Host_institution__c
                FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
            ];
            if (requests.isEmpty()) {
                throw new AuraHandledException('Service Request not found.');
            }
            Id proposalId = requests[0].Active_Grant__c;
            String newHostName = requests[0].Name_of_Proposed_New_Host_institution__c;

            if (proposalId != null) {
                Applicant_Host_Association__c chosen;
                for (Applicant_Host_Association__c aha : [
                    SELECT Id, Is_the_Host_Instituition_not_for_profit__c, Host__c, Host__r.Name, Host__r.Phone,
                           Host__r.Email__c, Host__r.District__c, Host__r.BillingCity, Host__r.BillingState,
                           Host__r.BillingPostalCode, Host__r.BillingCountry
                    FROM Applicant_Host_Association__c
                    WHERE Proposal__c = :proposalId AND Added_at_Service_Request__c = true AND Host__c != null
                    ORDER BY CreatedDate DESC
                ]) {
                    if (chosen == null) {
                        chosen = aha;   // latest, used when no name matches
                    }
                    if (String.isNotBlank(newHostName) && aha.Host__r.Name != null
                        && aha.Host__r.Name.equalsIgnoreCase(newHostName.trim())) {
                        chosen = aha;
                        break;
                    }
                }
                if (chosen != null) {
                    HostInfo h = new HostInfo();
                    h.id = chosen.Host__c;
                    h.name = chosen.Host__r.Name;
                    h.city = chosen.Host__r.BillingCity;
                    h.district = chosen.Host__r.District__c;
                    h.state = chosen.Host__r.BillingState;
                    h.country = chosen.Host__r.BillingCountry;
                    h.pincode = chosen.Host__r.BillingPostalCode;
                    h.phone = chosen.Host__r.Phone;
                    h.email = chosen.Host__r.Email__c;
                    h.isNonProfit = chosen.Is_the_Host_Instituition_not_for_profit__c;
                    result.host = h;
                }

                for (Proposal_Participant_Association__c ppa : [
                    SELECT Id, Roles__c, Participant__r.Name, Participant__r.Email
                    FROM Proposal_Participant_Association__c
                    WHERE Proposal__c = :proposalId AND Added_at_Service_Request__c = true AND Participant__c != null
                    ORDER BY CreatedDate ASC
                ]) {
                    ParticipantInfo p = new ParticipantInfo();
                    p.id = ppa.Id;
                    p.role = ppa.Roles__c;
                    p.name = ppa.Participant__r.Name;
                    p.email = ppa.Participant__r.Email;
                    result.participants.add(p);
                }
            }
            result.documents = getDocuments(serviceRequestId);
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
        return result;
    }

    // 'https://bucket.s3.../documents/<uuid>_Salary-Statement.pdf?x=1' -> 'Salary-Statement.pdf'; the fallback when
    // the link has no usable file name.
    @TestVisible
    private static String fileNameFromUrl(String url, String fallback) {
        if (String.isBlank(url)) {
            return fallback;
        }
        String path = url.substringBefore('?').substringBefore('#');
        String file = path.substringAfterLast('/');
        if (String.isBlank(file)) {
            return fallback;
        }
        try {
            file = EncodingUtil.urlDecode(file, 'UTF-8');
        } catch (Exception e) {
            // keep the raw segment
        }
        file = file.replaceFirst('^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}_', '');
        return String.isBlank(file) ? fallback : file;
    }

    // Host Institution Transfer: moves the request between Grant Team, Finance Officer and Finance Manager by setting
    // Assigned_To__c. currentAssignee is the team the caller's view belongs to; if the request has already moved on
    // (someone else acted, or the list is stale) nothing changes and the caller is told to refresh.
    // Only Pending, Under Approval or Resubmitted requests can be moved; nothing else on the request changes.
    @AuraEnabled
    public static void assignRequest(Id serviceRequestId, String currentAssignee, String newAssignee) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        if (!ASSIGNEES.contains(currentAssignee) || !ASSIGNEES.contains(newAssignee)) {
            throw new AuraHandledException('Assigned To must be Grant Team, Finance Officer or Finance Manager.');
        }
        if (currentAssignee == newAssignee) {
            throw new AuraHandledException('The request is already assigned to ' + newAssignee + '.');
        }
        List<Service_Request__c> current = [
            SELECT Id, Status__c, Request_Type__c, Assigned_To__c FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
        ];
        if (current.isEmpty()) {
            throw new AuraHandledException('Service Request not found.');
        }
        Service_Request__c sr = current[0];
        if (sr.Request_Type__c != HOST_TRANSFER_TYPE) {
            throw new AuraHandledException('Only Host Institution Transfer requests can be assigned.');
        }
        if (sr.Status__c != PENDING && sr.Status__c != UNDER_APPROVAL && sr.Status__c != RESUBMITTED) {
            throw new AuraHandledException('Only Pending, Under Approval or Resubmitted requests can be assigned.');
        }
        String actual = String.isBlank(sr.Assigned_To__c) ? ASSIGNED_GRANT_TEAM : sr.Assigned_To__c;
        if (actual != currentAssignee) {
            throw new AuraHandledException('This request is now assigned to ' + actual + '. Please refresh.');
        }
        try {
            Service_Request__c moved = new Service_Request__c(Id = serviceRequestId, Assigned_To__c = newAssignee);
            // moving the request on is the current team's approval
            setApprovalStatus(moved, currentAssignee, 'Approve');
            update moved;
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        }
    }

    // Sends a request back to the applicant: Status__c = Return, with what needs clarifying stored on Need_Clarification__c.
    // Only Pending, Under Approval or Resubmitted requests can be returned; nothing else on the request or its related records changes.
    @AuraEnabled
    public static void returnRequest(Id serviceRequestId, String needClarification, String approver) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        if (String.isBlank(needClarification)) {
            throw new AuraHandledException('Need Clarification is required.');
        }
        List<Service_Request__c> current = [SELECT Id, Status__c, Request_Type__c FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1];
        if (current.isEmpty()) {
            throw new AuraHandledException('Service Request not found.');
        }
        String status = current[0].Status__c;
        if (status != PENDING && status != UNDER_APPROVAL && status != RESUBMITTED) {
            throw new AuraHandledException('Only Pending, Under Approval or Resubmitted requests can be returned.');
        }
        try {
            Service_Request__c returned = new Service_Request__c(Id = serviceRequestId, Status__c = RETURN_STATUS, Need_Clarification__c = needClarification.trim());
            if (current[0].Request_Type__c == HOST_TRANSFER_TYPE) {
                setApprovalStatus(returned, approver, 'Return');
            }
            update returned;
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        }
    }

    // decision: 'Accept' or 'Reject' (the Status__c picklist values). Reject needs a reason, stored on
    // Rejection_Reason__c. Only Pending, Under Approval or Resubmitted requests can be actioned. Accepting a WOHI - Date Change request also
    // copies the Visit's New Start/End Date onto its Start/End Date and sets the Visit's Service Request Status
    // to Accepted. Accept or Reject of a WOHI - Date Change request stamps the Visit's Service Request Status Updated Date
    // with today. Accepting a Maternity request copies its Leave Duration in Days to the Proposal. Any failure rolls back
    // the Service Request update too.
    @AuraEnabled
    public static void decide(Id serviceRequestId, String decision, String rejectionReason, String approver) {
        decideRequest(serviceRequestId, decision, rejectionReason, approver);
    }

    // Checked when Accept is clicked (not cacheable, so a document submitted after the list loaded counts):
    // true when this is an External Sponsor Modification whose WOHI Collaboration has not submitted the document
    @AuraEnabled
    public static Boolean isWohiDocumentPending(Id serviceRequestId) {
        List<Service_Request__c> requests = [
            SELECT Id, Request_Type__c, Drop_replace_external_sponsor__c, WOHI_Collaboration__c,
                   WOHI_Collaboration__r.Change_Request__c, WOHI_Collaboration__r.Wohi_User_Document_Status__c
            FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
        ];
        return !requests.isEmpty() && isWohiDocumentMissing(requests[0]);
    }

    // Replace only: the Collaboration on the request is then the NEW sponsor, who must have submitted the document.
    // A Drop (the sponsor being removed) does not need it.
    private static Boolean isWohiDocumentMissing(Service_Request__c sr) {
        if (sr.Request_Type__c != SPONSOR_TYPE || sr.WOHI_Collaboration__c == null) {
            return false;
        }
        Boolean isReplace = sr.WOHI_Collaboration__r.Change_Request__c == SPONSOR_REPLACED
            || sr.Drop_replace_external_sponsor__c == SPONSOR_REPLACE_OPTION;
        return isReplace && sr.WOHI_Collaboration__r.Wohi_User_Document_Status__c != true;
    }

    // Host Institution Transfer: the new AHA of the request's proposal = Inactive and added at a Service Request. With
    // several, the one whose Host Account is the request's Proposed New Host Institution; if that does not settle it,
    // the Accept is refused rather than guessing.
    private static Applicant_Host_Association__c findNewHostForTransfer(Service_Request__c sr) {
        List<Applicant_Host_Association__c> candidates = [
            SELECT Id, Host__c, Host__r.Name, Old_AhaId__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :sr.Active_Grant__c AND Status__c = :VISIT_INACTIVE AND Added_at_Service_Request__c = true
            ORDER BY CreatedDate DESC
        ];
        if (candidates.isEmpty()) {
            throw new AuraHandledException(
                'Cannot accept the Host Institution Transfer - the proposal has no Inactive Host (AHA) added at the Service Request.'
            );
        }
        if (candidates.size() == 1) {
            return candidates[0];
        }
        String wanted = String.isBlank(sr.Name_of_Proposed_New_Host_institution__c) ? null : sr.Name_of_Proposed_New_Host_institution__c.trim();
        List<Applicant_Host_Association__c> matches = new List<Applicant_Host_Association__c>();
        for (Applicant_Host_Association__c candidate : candidates) {
            if (wanted != null && candidate.Host__r.Name != null && candidate.Host__r.Name.equalsIgnoreCase(wanted)) {
                matches.add(candidate);
            }
        }
        if (matches.size() == 1) {
            return matches[0];
        }
        throw new AuraHandledException(
            'Cannot accept the Host Institution Transfer - the proposal has more than one Inactive Host (AHA) added at a Service Request and the new Host could not be told apart.'
        );
    }

    private static void decideRequest(Id serviceRequestId, String decision, String rejectionReason, String approver) {
        if (serviceRequestId == null) {
            throw new AuraHandledException('Service Request Id is required.');
        }
        if (decision != ACCEPT && decision != REJECT) {
            throw new AuraHandledException('Decision must be Accept or Reject.');
        }
        if (decision == REJECT && String.isBlank(rejectionReason)) {
            throw new AuraHandledException('Rejection Reason is required.');
        }

        List<Service_Request__c> current = [
            SELECT Id, Status__c, Request_Type__c, Name_of_Proposed_New_Host_institution__c, Proposal_Participant_Association__c, Proposal_Extended_Date__c, Drop_replace_external_sponsor__c, WOHI_Collaborator_Visit__c, WOHI_Collaboration__c, WOHI_Collaboration__r.Change_Request__c,
                   WOHI_Collaboration__r.WOHI_Collaboration_Replace_With__c, WOHI_Collaboration__r.Wohi_User_Document_Status__c,
                   WOHI_Collaboration__r.Notify_through_Email__c,WOHI_Collaboration__r.Re_Notify_Count__c, Active_Grant__c, Leave_Duration_in_Days__c, Equipment__c,
                   Staff_Budget__c, Change_Proposed_for_Staff__c, Project_Milestone__c,
                   Project_Milestone__r.New_Start_Date__c, Project_Milestone__r.New_End_Date__c,
                   WOHI_Collaborator_Visit__r.New_Start_Date__c, WOHI_Collaborator_Visit__r.New_End_Date__c,
                   WOHI_Collaborator_Visit__r.Start_Date__c, WOHI_Collaborator_Visit__r.End_Date__c,
                   WOHI_Collaborator_Visit__r.Change_Request__c,
                   WOHI_Collaborator_Visit__r.WOHI_Collaborator_Visit_Replaced_With__c
            FROM Service_Request__c WHERE Id = :serviceRequestId LIMIT 1
        ];
        if (current.isEmpty()) {
            throw new AuraHandledException('Service Request not found.');
        }
        if (current[0].Status__c != PENDING && current[0].Status__c != UNDER_APPROVAL && current[0].Status__c != RESUBMITTED) {
            throw new AuraHandledException('Only Pending, Under Approval or Resubmitted requests can be accepted or rejected.');
        }

        // External Sponsor Modification cannot be accepted until the WOHI has submitted the required document
        if (decision == ACCEPT && isWohiDocumentMissing(current[0])) {
            throw new AuraHandledException(WOHI_DOCUMENT_MISSING);
        }

        Service_Request__c toUpdate = new Service_Request__c(Id = serviceRequestId, Status__c = decision);
        if (current[0].Request_Type__c == HOST_TRANSFER_TYPE) {
            setApprovalStatus(toUpdate, approver, decision == ACCEPT ? 'Approve' : 'Reject');
        }
        if (decision == REJECT) {
            toUpdate.Rejection_Reason__c = rejectionReason.trim();
        }

        Service_Request__c sr = current[0];
        Boolean isDateChange = sr.Request_Type__c == DATE_CHANGE_TYPE && sr.WOHI_Collaborator_Visit__c != null;
        WOHI_Collaborator_Visit__c visit;
        if (isDateChange) {
            // Accept or Reject: stamp the day the decision was taken on the Visit
            visit = new WOHI_Collaborator_Visit__c(
                Id = sr.WOHI_Collaborator_Visit__c,
                Service_Request_Status_Updated_Date__c = Date.today()
            );
            if (decision == ACCEPT) {
                Date newStart = sr.WOHI_Collaborator_Visit__r.New_Start_Date__c;
                Date newEnd = sr.WOHI_Collaborator_Visit__r.New_End_Date__c;
                if (newStart == null || newEnd == null) {
                    throw new AuraHandledException('The Visit has no New Start Date / New End Date to apply.');
                }
                // before the Visit is overwritten, keep its current dates on the Service Request
                toUpdate.Wohi_Old_Start_date__c = sr.WOHI_Collaborator_Visit__r.Start_Date__c;
                toUpdate.Wohi_Old_End_date__c = sr.WOHI_Collaborator_Visit__r.End_Date__c;
                visit.Start_Date__c = newStart;
                visit.End_Date__c = newEnd;
                visit.Service_Request_Status2__c = VISIT_ACCEPTED;
            }
        }

        // WOHI Visit Modification: the Visit's Service Request Status follows the decision.
        //  - Drop: the Visit on the request is the one being dropped, so accepting makes its Status Inactive.
        //  - Replace: the Visit on the request is the NEW one, so accepting makes it Active and the old Visit it points at
        //    (WOHI Collaborator Visit Replaced With) Inactive. Either way the old Visit is released from its pending
        //    "Change Request" state (Accepted / Rejected), so a rejected Replace can be raised again.
        WOHI_Collaborator_Visit__c replacedVisit;
        if (sr.Request_Type__c == VISIT_MODIFICATION_TYPE && sr.WOHI_Collaborator_Visit__c != null) {
            visit = new WOHI_Collaborator_Visit__c(
                Id = sr.WOHI_Collaborator_Visit__c,
                Service_Request_Status2__c = decision == ACCEPT ? VISIT_ACCEPTED : 'Rejected',
                Service_Request_Status_Updated_Date__c = Date.today()
            );
            String visitChange = sr.WOHI_Collaborator_Visit__r.Change_Request__c;
            if (decision == ACCEPT && visitChange == EQUIPMENT_DROPPED) {
                visit.Service_Request_Status__c = VISIT_INACTIVE;
            } else if (visitChange == SPONSOR_REPLACED) {
                if (decision == ACCEPT) {
                    visit.Service_Request_Status__c = VISIT_ACTIVE;
                }
                Id oldVisitId = sr.WOHI_Collaborator_Visit__r.WOHI_Collaborator_Visit_Replaced_With__c;
                if (oldVisitId != null && oldVisitId != visit.Id) {
                    replacedVisit = new WOHI_Collaborator_Visit__c(
                        Id = oldVisitId,
                        Service_Request_Status2__c = decision == ACCEPT ? VISIT_ACCEPTED : 'Rejected',
                        Service_Request_Status_Updated_Date__c = Date.today()
                    );
                    if (decision == ACCEPT) {
                        replacedVisit.Service_Request_Status__c = VISIT_INACTIVE;
                    }
                }
            }
        }

        // Maternity: accepting copies the leave duration onto the Proposal (overwrites); Extended_End_Date__c is a formula on it
        Proposal__c proposal;
        if (decision == ACCEPT && sr.Request_Type__c == MATERNITY_TYPE) {
            if (sr.Leave_Duration_in_Days__c == null) {
                throw new AuraHandledException('The request has no Leave Duration in Days to apply.');
            }
            if (sr.Active_Grant__c == null) {
                throw new AuraHandledException('The request has no Proposal to apply the leave to.');
            }
            proposal = new Proposal__c(Id = sr.Active_Grant__c, Leave_Duration_in_Days__c = sr.Leave_Duration_in_Days__c);
        }

        // Extension Request: accepting copies the request's Proposal Extended Date onto the Proposal (overwrites)
        // (older requests tied to a Project Milestone carry no extended date: they only apply the milestone's new dates below)
        if (decision == ACCEPT && sr.Request_Type__c == EXTENSION_TYPE) {
            if (sr.Proposal_Extended_Date__c != null && sr.Active_Grant__c != null) {
                proposal = new Proposal__c(Id = sr.Active_Grant__c, Proposal_Extended_Date__c = sr.Proposal_Extended_Date__c);
            } else if (sr.Project_Milestone__c == null) {
                throw new AuraHandledException('The request has no Proposal Extended Date (or Proposal) to apply.');
            }
        }

        // Equipment Modification: accepting activates the new Equipment and deactivates the one it replaces;
        // a Dropped request deactivates the Equipment it points at
        List<Equipment__c> equipmentToUpdate = new List<Equipment__c>();
        if (decision == ACCEPT && sr.Request_Type__c == EQUIPMENT_TYPE && sr.Equipment__c != null) {
            for (Equipment__c item : [
                SELECT Id, Old_Equipment_Id__c, Change_Request__c FROM Equipment__c WHERE Id = :sr.Equipment__c
            ]) {
                Boolean isDrop = item.Change_Request__c == EQUIPMENT_DROPPED;
                equipmentToUpdate.add(new Equipment__c(Id = item.Id, Equipment_Status__c = isDrop ? 'Inactive' : 'Active', Status__c = 'Accepted'));
                if (!isDrop && item.Old_Equipment_Id__c != null) {
                    equipmentToUpdate.add(new Equipment__c(Id = item.Old_Equipment_Id__c, Equipment_Status__c = 'Inactive'));
                }
            }
        }

        // Extension Request: the Project Milestone's Service Request Status (and its updated date) follows the decision; accepting also applies
        // its New Start / End Date to Start / End Date, rejecting leaves the dates alone
        Project_Milestone__c milestone;
        if (sr.Request_Type__c == EXTENSION_TYPE && sr.Project_Milestone__c != null) {
            milestone = new Project_Milestone__c(
                Id = sr.Project_Milestone__c,
                Service_Request_Status__c = decision == ACCEPT ? 'Accepted' : 'Rejected',
                Service_Request_Status_Updated_Date__c = Date.today()
            );
            if (decision == ACCEPT) {
                Date newStart = sr.Project_Milestone__r.New_Start_Date__c;
                Date newEnd = sr.Project_Milestone__r.New_End_Date__c;
                if (newStart == null || newEnd == null) {
                    throw new AuraHandledException('The Project Milestone has no New Start Date / New End Date to apply.');
                }
                milestone.Start_Date__c = newStart;
                milestone.End_Date__c = newEnd;
            }
        }

        // External Sponsor Modification (WOHI): the WOHI Collaboration's Service Request Status follows the decision;
        // accepting a Dropped or Replaced Collaboration also makes its WOHI Status In-Active
        WOHI_Collaboration__c collaboration;
        WOHI_Collaboration__c replacedCollaboration;
        List<WOHI_Collaborator_Visit__c> visitsToCopy = new List<WOHI_Collaborator_Visit__c>();
        List<WOHI_Collaborator_Visit__c> oldVisitsToInactivate = new List<WOHI_Collaborator_Visit__c>();
        if (sr.Request_Type__c == SPONSOR_TYPE && sr.WOHI_Collaboration__c != null) {
            collaboration = new WOHI_Collaboration__c(
                Id = sr.WOHI_Collaboration__c,
                Service_Request_Status__c = decision == ACCEPT ? 'Accepted' : 'Rejected'
            );
            String changeRequest = sr.WOHI_Collaboration__r.Change_Request__c;
            // Old: accepting a Dropped or Replaced Collaboration made it In-Active (for a Replace that wrongly deactivated the new one)
            // if (decision == ACCEPT && (changeRequest == EQUIPMENT_DROPPED || changeRequest == SPONSOR_REPLACED)) {
            //     collaboration.WOHI_Status__c = 'In-Active';
            // }
            if (decision == ACCEPT && changeRequest == EQUIPMENT_DROPPED) {
                // Drop: the Collaboration on the request is the one being dropped
                collaboration.WOHI_Status__c = 'In-Active';
            } else if (decision == ACCEPT && changeRequest == SPONSOR_REPLACED) {
                // Replace: the Collaboration on the request is the NEW sponsor, so it becomes Active and the old one it
                // points at (WOHI Collaboration Replace With) becomes In-Active
                collaboration.WOHI_Status__c = 'Active';
                Id oldCollaborationId = sr.WOHI_Collaboration__r.WOHI_Collaboration_Replace_With__c;
                if (oldCollaborationId != null && oldCollaborationId != collaboration.Id) {
                    replacedCollaboration = new WOHI_Collaboration__c(Id = oldCollaborationId, WOHI_Status__c = 'In-Active');
                    visitsToCopy = buildVisitCopies(oldCollaborationId, collaboration.Id, oldVisitsToInactivate);
                }
            }
            // Accepting sends the invitation email: WOHI_CollaborationTrigger queues it when Notify through Email flips to
            // true (or Re Notify Count goes up, for a Collaboration whose flag is already true), and the queueable then
            // stores the Invitation Link and sets Notified to true once the email is sent
            if (decision == ACCEPT) {
                if (sr.WOHI_Collaboration__r.Notify_through_Email__c == true) {
                    Decimal reNotifyCount = sr.WOHI_Collaboration__r.Re_Notify_Count__c;
                    collaboration.Re_Notify_Count__c = (reNotifyCount == null ? 0 : reNotifyCount) + 1;
                }
                collaboration.Notify_through_Email__c = true;
            }
        }

        // Staff Modification: accepting activates the new Staff Budget and deactivates the one it replaces;
        // a Remove Staff request deactivates the Staff Budget it points at
        List<Staff_Budget__c> staffToUpdate = new List<Staff_Budget__c>();
        if (decision == ACCEPT && sr.Request_Type__c == STAFF_TYPE && sr.Staff_Budget__c != null) {
            Boolean isRemove = sr.Change_Proposed_for_Staff__c == STAFF_REMOVE;
            for (Staff_Budget__c item : [
                SELECT Id, Staff_Budget_replaced_with__c, Change_Request__c FROM Staff_Budget__c WHERE Id = :sr.Staff_Budget__c
            ]) {
                Boolean isDrop = isRemove || item.Change_Request__c == EQUIPMENT_DROPPED;
                staffToUpdate.add(new Staff_Budget__c(Id = item.Id, Status__c = isDrop ? 'Inactive' : 'Active', Status_for_Change_Request__c = 'Accepted'));
                if (!isDrop && item.Staff_Budget_replaced_with__c != null) {
                    staffToUpdate.add(new Staff_Budget__c(Id = item.Staff_Budget_replaced_with__c, Status__c = 'Inactive'));
                }
            }
        }

        // Host Institution Transfer: accepting swaps the old Host (AHA) and its Participants (PPA) with the new ones.
        //  - Host: the new AHA is the proposal's Inactive AHA added at a Service Request (when there are several, the one whose
        //    Host Account is the request's Proposed New Host Institution). Its Old_AhaId__c is the old AHA, which must belong to
        //    the same proposal, be Active and not be added at a Service Request. Old becomes Inactive, new becomes Active.
        //  - Participants (optional): the Participant's Account is the Host. Active PPAs not added at a Service Request whose
        //    Contact belongs to the OLD host's Account become Inactive; Inactive PPAs added at a Service Request whose Contact
        //    belongs to the NEW host's Account become Active. With none of either, only the Host is swapped.
        // A missing / unlinked Host refuses the Accept and nothing changes.
        List<Applicant_Host_Association__c> hostsToUpdate = new List<Applicant_Host_Association__c>();
        List<Proposal_Participant_Association__c> participantsToUpdate = new List<Proposal_Participant_Association__c>();
        if (decision == ACCEPT && sr.Request_Type__c == HOST_TRANSFER_TYPE) {
            if (sr.Active_Grant__c == null) {
                throw new AuraHandledException('The request has no Proposal to apply the host transfer to.');
            }
            Applicant_Host_Association__c newHost = findNewHostForTransfer(sr);
            if (newHost.Old_AhaId__c == null) {
                throw new AuraHandledException(
                    'Cannot accept the Host Institution Transfer - the new Host (AHA) is not linked to an old Host (Old AHA).'
                );
            }
            List<Applicant_Host_Association__c> oldHosts = [
                SELECT Id, Host__c
                FROM Applicant_Host_Association__c
                WHERE Id = :newHost.Old_AhaId__c AND Proposal__c = :sr.Active_Grant__c
                AND Status__c = :VISIT_ACTIVE AND Added_at_Service_Request__c = false
            ];
            if (oldHosts.isEmpty()) {
                throw new AuraHandledException(
                    'Cannot accept the Host Institution Transfer - the old Host (AHA) linked to the new Host is not an Active Host of this proposal that was added outside a Service Request.'
                );
            }
            Id oldHostAccountId = oldHosts[0].Host__c;
            Id newHostAccountId = newHost.Host__c;
            hostsToUpdate.add(new Applicant_Host_Association__c(Id = oldHosts[0].Id, Status__c = VISIT_INACTIVE));
            hostsToUpdate.add(new Applicant_Host_Association__c(Id = newHost.Id, Status__c = VISIT_ACTIVE));

            // Participants are optional: whichever old / new ones are found are swapped, and none is fine (host swap only)
            for (Proposal_Participant_Association__c ppa : [
                SELECT Id, Status__c, Added_at_Service_Request__c, Participant__r.AccountId
                FROM Proposal_Participant_Association__c
                WHERE Proposal__c = :sr.Active_Grant__c AND Participant__c != null
            ]) {
                Id participantAccountId = ppa.Participant__r.AccountId;
                if (participantAccountId == null) {
                    continue;
                }
                if (ppa.Status__c == VISIT_ACTIVE && ppa.Added_at_Service_Request__c != true && participantAccountId == oldHostAccountId) {
                    participantsToUpdate.add(new Proposal_Participant_Association__c(Id = ppa.Id, Status__c = VISIT_INACTIVE));
                } else if (ppa.Status__c == VISIT_INACTIVE && ppa.Added_at_Service_Request__c == true && participantAccountId == newHostAccountId) {
                    participantsToUpdate.add(new Proposal_Participant_Association__c(Id = ppa.Id, Status__c = VISIT_ACTIVE));
                }
            }
        }

        // Sponsor / Supervisor Change: accepting swaps the old and the new Participant (PPA). The request points at the NEW PPA
        // (it becomes Active) and its Old_PPA__c is the one it replaces (it becomes Inactive). Both must exist, be different and
        // belong to the request's proposal, otherwise the Accept is refused and nothing changes. Reject leaves both untouched.
        if (decision == ACCEPT && sr.Request_Type__c == PARTICIPANT_CHANGE_TYPE) {
            if (sr.Proposal_Participant_Association__c == null) {
                throw new AuraHandledException('Cannot accept the Sponsor / Supervisor Change - the request has no new Participant (PPA).');
            }
            List<Proposal_Participant_Association__c> newPpas = [
                SELECT Id, Proposal__c, Old_PPA__c FROM Proposal_Participant_Association__c WHERE Id = :sr.Proposal_Participant_Association__c
            ];
            if (newPpas.isEmpty() || newPpas[0].Old_PPA__c == null) {
                throw new AuraHandledException(
                    'Cannot accept the Sponsor / Supervisor Change - the new Participant (PPA) is not linked to an old Participant (Old PPA).'
                );
            }
            Id newPpaId = newPpas[0].Id;
            Id oldPpaId = newPpas[0].Old_PPA__c;
            List<Proposal_Participant_Association__c> oldPpas = [
                SELECT Id, Proposal__c FROM Proposal_Participant_Association__c WHERE Id = :oldPpaId
            ];
            if (oldPpas.isEmpty() || oldPpaId == newPpaId) {
                throw new AuraHandledException(
                    'Cannot accept the Sponsor / Supervisor Change - the old Participant (PPA) could not be found or is the same as the new one.'
                );
            }
            if (sr.Active_Grant__c != null && (newPpas[0].Proposal__c != sr.Active_Grant__c || oldPpas[0].Proposal__c != sr.Active_Grant__c)) {
                throw new AuraHandledException(
                    'Cannot accept the Sponsor / Supervisor Change - the old and the new Participant (PPA) must belong to the request\'s proposal.'
                );
            }
            participantsToUpdate.add(new Proposal_Participant_Association__c(Id = oldPpaId, Status__c = VISIT_INACTIVE));
            participantsToUpdate.add(new Proposal_Participant_Association__c(Id = newPpaId, Status__c = VISIT_ACTIVE));
        }

        try {
            update toUpdate;
            if (!hostsToUpdate.isEmpty()) {
                update hostsToUpdate;
            }
            if (!participantsToUpdate.isEmpty()) {
                update participantsToUpdate;
            }
            if (milestone != null) {
                update milestone;
            }
            // the Visits are copied to the new Collaboration before it is updated, because that update (Notify through
            // Email) is what queues the invitation email
            if (!visitsToCopy.isEmpty()) {
                insert visitsToCopy;
            }
            if (!oldVisitsToInactivate.isEmpty()) {
                update oldVisitsToInactivate;
            }
            if (collaboration != null) {
                update collaboration;
            }
            if (replacedCollaboration != null) {
                update replacedCollaboration;
            }
            if (!staffToUpdate.isEmpty()) {
                update staffToUpdate;
            }
            if (!equipmentToUpdate.isEmpty()) {
                update equipmentToUpdate;
            }
            if (visit != null) {
                update visit;
            }
            if (replacedVisit != null) {
                update replacedVisit;
            }
            if (proposal != null) {
                update proposal;
            }
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        }
    }
}