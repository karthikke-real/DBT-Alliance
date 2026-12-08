/**
 * @description REST API for the Institution "Grant Details" page (header, summary cards, Overview tab),
 *              driven by a single Proposal record Id.
 *              Applicant / PI / Department come from the coordinator APA (Is_Coordinator__c = true);
 *              Institution comes from Applicant_Host_Association__c.Host__c.
 */
@RestResource(urlMapping='/InstitutionGrantDetailsAPI/*')
global without sharing class InstitutionGrantDetailsAPI {

    // Budget head (lower-cased, "&" written as "and") -> Proposal "Overall Spent" roll-up field.
    private static final Map<String, String> BUDGET_HEAD_TO_SPENT_FIELD = new Map<String, String>{
        'access charges'                       => 'Overall_Spent_Access_Charges__c',
        'animal - associated cost'             => 'Overall_Spent_Animal_Associated_Cost__c',
        'animal - purchase cost'               => 'Overall_Spent_Animal_Purchase_Cost__c',
        'animal - experimental procedure cost' => 'Overall_Spent_Animal_Experimental_Cost__c',
        'animal - maintenance cost'            => 'Overall_Spent_Animal_Maintenance_Cost__c',
        'equipment'                            => 'Overall_Spent_Equipment__c',
        'flexible funding'                     => 'Overall_Spent_Flexible_Funding__c',
        'host institution salary'              => 'Overall_Spent_Host_Institution_Salary__c',
        'ia salary'                            => 'Overall_Spent_IA_Salary__c',
        'materials and consumables'            => 'Overall_Spent_Materials_and_Consumables__c',
        'miscellaneous'                        => 'Overall_Spent_Miscellaneous__c',
        'staff'                                => 'Overall_Spent_Staff__c',
        'training'                             => 'Overall_Spent_Training__c',
        'travel to meeting'                    => 'Overall_Spent_Travel_to_Meeting__c',
        'wohi allowance'                       => 'Overall_Spent_WOHI_Allowance__c',
        'wohi period salary'                   => 'Overall_Spent_WOHI_Period_Salary__c'
    };

    // Same heads -> the "(Host)" spent fields. Utilised for a head = the Applicant roll-up + the Host field.
    private static final Map<String, String> BUDGET_HEAD_TO_HOST_SPENT_FIELD = new Map<String, String>{
        'access charges'                       => 'Overall_Spent_Access_Charges_Host__c',
        'animal - associated cost'             => 'Overall_Spent_Animal_Assoc_Cost_Host__c',
        'animal - purchase cost'               => 'Overall_Spent_Animal_Purchase_Cost_Host__c',
        'animal - experimental procedure cost' => 'Overall_Spent_Animal_Exp_Cost_Host__c',
        'animal - maintenance cost'            => 'Overall_Spent_Animal_Maint_Cost_Host__c',
        'equipment'                            => 'Overall_Spent_Equipment_Host__c',
        'flexible funding'                     => 'Overall_Spent_Flexible_Funding_Host__c',
        'host institution salary'              => 'Overall_Spent_Host_Inst_Salary_Host__c',
        'ia salary'                            => 'Overall_Spent_IA_Salary_Host__c',
        'materials and consumables'            => 'Overall_Spent_Materials_Consumables_Host__c',
        'miscellaneous'                        => 'Overall_Spent_Miscellaneous_Host__c',
        'staff'                                => 'Overall_Spent_Staff_Host__c',
        'training'                             => 'Overall_Spent_Training_Host__c',
        'travel to meeting'                    => 'Overall_Spent_Travel_to_Meeting_Host__c',
        'wohi allowance'                       => 'Overall_Spent_WOHI_Allowance_Host__c',
        'wohi period salary'                   => 'Overall_Spent_WOHI_Period_Salary_Host__c'
    };

    @HttpGet
    global static ResponseWrapper getGrantDetails() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            String proposalIdParam = req.params.get('proposalId');

            if (String.isBlank(proposalIdParam)) {
                response.success = false;
                response.message = 'proposalId is required.';
                return response;
            }

            Id proposalRecordId;
            try {
                proposalRecordId = (Id) proposalIdParam;
                if (proposalRecordId.getSObjectType() != Proposal__c.SObjectType) {
                    response.success = false;
                    response.message = 'Invalid proposalId: not a Proposal Id.';
                    return response;
                }
            } catch (Exception e) {
                response.success = false;
                response.message = 'Invalid proposalId format.';
                return response;
            }

            // Step 1: the Proposal itself.
            List<Proposal__c> proposals = [
                SELECT Id, Proposal_Id__c, Project_Title__c, Keywords__c,
                       Proposed_Research_highlighting_Elements__c,
                       Total_Approved_Amount__c, Total_Released_Amount__c,
                       Total_Spent_Amount__c, Total_Remaining_Amount__c,
                       Requested_Start_Date__c, Proposed_Start_Date__c,
                       Yearly_Scheme__r.Scheme_Items__r.Name,
                       Yearly_Scheme__r.Scheme_Items__r.Duration__c,
                       Overall_Spent_Access_Charges__c, Overall_Spent_Animal_Associated_Cost__c,
                       Overall_Spent_Animal_Purchase_Cost__c, Overall_Spent_Animal_Experimental_Cost__c,
                       Overall_Spent_Animal_Maintenance_Cost__c, Overall_Spent_Equipment__c,
                       Overall_Spent_Flexible_Funding__c, Overall_Spent_Host_Institution_Salary__c,
                       Overall_Spent_IA_Salary__c, Overall_Spent_Materials_and_Consumables__c,
                       Overall_Spent_Miscellaneous__c, Overall_Spent_Staff__c,
                       Overall_Spent_Training__c, Overall_Spent_Travel_to_Meeting__c,
                       Overall_Spent_WOHI_Allowance__c, Overall_Spent_WOHI_Period_Salary__c,
                       Overall_Spent_Access_Charges_Host__c, Overall_Spent_Animal_Assoc_Cost_Host__c,
                       Overall_Spent_Animal_Purchase_Cost_Host__c, Overall_Spent_Animal_Exp_Cost_Host__c,
                       Overall_Spent_Animal_Maint_Cost_Host__c, Overall_Spent_Equipment_Host__c,
                       Overall_Spent_Flexible_Funding_Host__c, Overall_Spent_Host_Inst_Salary_Host__c,
                       Overall_Spent_IA_Salary_Host__c, Overall_Spent_Materials_Consumables_Host__c,
                       Overall_Spent_Miscellaneous_Host__c, Overall_Spent_Staff_Host__c,
                       Overall_Spent_Training_Host__c, Overall_Spent_Travel_to_Meeting_Host__c,
                       Overall_Spent_WOHI_Allowance_Host__c, Overall_Spent_WOHI_Period_Salary_Host__c
                FROM Proposal__c
                WHERE Id = :proposalRecordId
                LIMIT 1
            ];
            if (proposals.isEmpty()) {
                response.success = false;
                response.message = 'Proposal not found.';
                return response;
            }
            Proposal__c p = proposals[0];

            // Step 2: coordinator (Applicant / Principal Investigator / Department).
            List<Applicant_Proposal_Association__c> apaList = [
                SELECT Contact__c, Contact__r.Name, Contact__r.Department
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c = :proposalRecordId
                AND Is_Coordinator__c = true
                ORDER BY CreatedDate ASC
                LIMIT 1
            ];
            Applicant_Proposal_Association__c coordinator = apaList.isEmpty() ? null : apaList[0];

            // Step 3: host institution via AHA.
            List<Applicant_Host_Association__c> ahaList = [
                SELECT Host__c, Host__r.Name, Status__c
                FROM Applicant_Host_Association__c
                WHERE Proposal__c = :proposalRecordId
                AND Host__c != null
                ORDER BY CreatedDate ASC
                LIMIT 1
            ];
            String institutionName = ahaList.isEmpty() ? null : ahaList[0].Host__r.Name;
            String hostActiveStatus = ahaList.isEmpty() ? null : ahaList[0].Status__c;

            String applicantName = coordinator != null ? coordinator.Contact__r.Name : null;

            // Requested_Start_Date__c wins when populated, else Proposed_Start_Date__c.
            Date startDate = p.Requested_Start_Date__c != null
                ? p.Requested_Start_Date__c
                : p.Proposed_Start_Date__c;
            // End date = start date + scheme duration (Duration__c is in years).
            Decimal durationYears = p.Yearly_Scheme__r?.Scheme_Items__r?.Duration__c;
            Date endDate = (startDate != null && durationYears != null)
                ? startDate.addYears(durationYears.intValue())
                : null;

            HeaderInfo header = new HeaderInfo();
            header.projectTitle      = p.Project_Title__c;
            header.applicantName     = applicantName;
            header.institution       = institutionName;
            header.hostActiveStatus  = hostActiveStatus;
            header.proposalStartDate = startDate;
            header.proposalEndDate   = endDate;
            header.grantId           = p.Proposal_Id__c;
            header.scheme            = p.Yearly_Scheme__r?.Scheme_Items__r?.Name;

            CardsInfo cards = new CardsInfo();
            cards.approvedBudget   = nz(p.Total_Approved_Amount__c);
            cards.releasedAmount   = nz(p.Total_Released_Amount__c);
            cards.utilizedAmount   = nz(p.Total_Spent_Amount__c);
            cards.unspent          = nz(p.Total_Remaining_Amount__c);
            // Remaining = Approved - Utilized.
            cards.remainingAmount  = cards.approvedBudget - cards.utilizedAmount;

            OverviewInfo overview = new OverviewInfo();
            overview.projectTitle          = p.Project_Title__c;
            overview.keywords              = p.Keywords__c;
            overview.principalInvestigator = applicantName;
            overview.hostInstitution       = institutionName;
            overview.hostActiveStatus      = hostActiveStatus;
            overview.projectAbstract       = p.Proposed_Research_highlighting_Elements__c;
            overview.department            = coordinator != null ? coordinator.Contact__r.Department : null;

            // Step 4: Financials tab - one row per Expense_Detail__c (budget head).
            // Utilised = the matching Proposal "Overall Spent - <head>" roll-up (Applicant) plus its "(Host)" field.
            FinancialsInfo financials = new FinancialsInfo();
            financials.budgetHeads     = new List<BudgetHeadItem>();
            financials.totalApproved   = 0;
            financials.totalUtilised   = 0;
            financials.totalRemaining  = 0;

            for (Expense_Detail__c ed : [
                SELECT Id, Budget_Head__c, Approved_Amount__c
                FROM Expense_Detail__c
                WHERE Proposal__c = :proposalRecordId
                ORDER BY Name ASC
            ]) {
                String headKey        = normalizeHead(ed.Budget_Head__c);
                String spentField     = BUDGET_HEAD_TO_SPENT_FIELD.get(headKey);
                String hostSpentField = BUDGET_HEAD_TO_HOST_SPENT_FIELD.get(headKey);
                Decimal approved  = nz(ed.Approved_Amount__c);
                // Applicant spent + Host spent.
                Decimal utilised  = (hostSpentField != null ? nz((Decimal) p.get(hostSpentField)) : 0);
                                    //(spentField != null ? nz((Decimal) p.get(spentField)) : 0)+ 
                BudgetHeadItem row = new BudgetHeadItem();
                row.expenseDetailId = ed.Id;
                row.budgetHead      = ed.Budget_Head__c;
                row.approved        = approved;
                row.utilised        = utilised;
                row.remaining       = approved - utilised;
                financials.budgetHeads.add(row);

                financials.totalApproved  += approved;
                financials.totalUtilised  += utilised;
                financials.totalRemaining += row.remaining;
            }

            // Step 5: Change Request tab - Service_Request__c rows of this proposal (Active_Grant__c).
            ChangeRequestInfo changeRequest = new ChangeRequestInfo();
            changeRequest.changeRequestCards    = new ChangeRequestCards();
            changeRequest.requests = new List<ChangeRequestRow>();

            for (Service_Request__c sr : [
                SELECT Id, Name, Request_Type__c, Status__c, CreatedDate, Applicant__c, Applicant__r.Name
                FROM Service_Request__c
                WHERE Active_Grant__c = :proposalRecordId
                ORDER BY CreatedDate DESC
            ]) {
                ChangeRequestRow row = new ChangeRequestRow();
                row.id            = sr.Id;
                row.requestId     = sr.Name;
                row.requestType   = sr.Request_Type__c;
                // Applicant when set, else the proposal's coordinator.
                row.submittedBy   = sr.Applicant__c != null ? sr.Applicant__r.Name : applicantName;
                row.dateSubmitted = sr.CreatedDate;
                row.status        = sr.Status__c;
                changeRequest.requests.add(row);

                changeRequest.changeRequestCards.totalRequests++;
                if (sr.Status__c == 'Pending') {
                    changeRequest.changeRequestCards.pendingRequests++;
                } else if (sr.Status__c == 'Accept') {
                    changeRequest.changeRequestCards.acceptedRequests++;
                } else if (sr.Status__c == 'Under Approval') {
                    changeRequest.changeRequestCards.underReviewRequests++;
                } else if (sr.Status__c == 'Reject') {
                    changeRequest.changeRequestCards.rejectedRequests++;
                }
            }

            GrantDetailsData data = new GrantDetailsData();
            data.changeRequest    = changeRequest;
            data.proposalRecordId = p.Id;
            data.header           = header;
            data.cards            = cards;
            data.overview         = overview;
            data.financials       = financials;

            response.success = true;
            response.message = 'Grant details retrieved successfully.';
            response.data    = data;
            return response;

        } catch (Exception e) {
            response.success = false;
            response.message = 'Error: ' + e.getMessage();
            return response;
        }
    }

    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }

    private static String normalizeHead(String head) {
        return head == null ? '' : head.trim().toLowerCase().replace('&', 'and').replaceAll('\\s+', ' ');
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global GrantDetailsData data;
    }

    global class GrantDetailsData {
        global String proposalRecordId;
        global HeaderInfo header;
        global CardsInfo cards;
        global OverviewInfo overview;
        global FinancialsInfo financials;
        global ChangeRequestInfo changeRequest;
    }

    // Change Request tab: summary cards + table of Service_Request__c rows.
    global class ChangeRequestInfo {
        global ChangeRequestCards changeRequestCards;
        global List<ChangeRequestRow> requests;
    }

    global class ChangeRequestCards {
        global Integer totalRequests = 0;
        global Integer pendingRequests = 0;       // Status__c = Pending
        global Integer acceptedRequests = 0;      // Status__c = Accept
        global Integer underReviewRequests = 0;   // Status__c = Under Approval
        global Integer rejectedRequests = 0;      // Status__c = Reject
    }

    global class ChangeRequestRow {
        global String id;
        global String requestId;      // Service_Request__c.Name
        global String requestType;    // Request_Type__c
        global String submittedBy;    // Applicant__r.Name, else coordinator
        global Datetime dateSubmitted; // CreatedDate
        global String status;         // Status__c
    }

    // Financials tab: "Budget Utilization by Head".
    global class FinancialsInfo {
        global List<BudgetHeadItem> budgetHeads;
        global Decimal totalApproved;
        global Decimal totalUtilised;
        global Decimal totalRemaining;
    }

    global class BudgetHeadItem {
        global String expenseDetailId;
        global String budgetHead;   // Expense_Detail__c.Budget_Head__c
        global Decimal approved;    // Expense_Detail__c.Approved_Amount__c
        global Decimal utilised;    // Proposal "Overall Spent - <head>" field
        global Decimal remaining;   // approved - utilised
    }

    global class HeaderInfo {
        global String projectTitle;
        global String applicantName;
        global String institution;
        global String hostActiveStatus;   // Applicant_Host_Association__c.Status__c
        global Date proposalStartDate;
        global Date proposalEndDate;
        global String grantId;   // Proposal_Id__c
        global String scheme;
    }

    global class CardsInfo {
        global Decimal approvedBudget;   // Total_Approved_Amount__c
        global Decimal releasedAmount;   // Total_Released_Amount__c
        global Decimal utilizedAmount;   // Total_Spent_Amount__c
        global Decimal unspent;          // Total_Remaining_Amount__c
        global Decimal remainingAmount;  // approvedBudget - utilizedAmount
    }

    global class OverviewInfo {
        global String projectTitle;
        global String keywords;
        global String principalInvestigator;
        global String hostInstitution;
        global String hostActiveStatus;   // Applicant_Host_Association__c.Status__c
        global String projectAbstract;
        global String department;
    }
}