/**
 * @description REST API for the Institution "Fund Utilization Report" page.
 *              Contact.AccountId (Host) -> Applicant_Host_Association__c -> Proposal__c.
 *
 *              GET /services/apexrest/InstitutionFundUtilizationAPI/?contactId=<Contact Id>[&applicantId=<Contact Id>]
 *                - no applicantId  = "All Applicants": every proposal of the Host.
 *                - applicantId     = one grantee (the coordinator, APA.Is_Coordinator__c): only that grantee's proposals.
 *
 *              Returns the grantee dropdown, the summary (utilization %, approved, spent, balance) and the budget
 *              heads split by Expense_Detail__c.Type__c (Ring Fenced / Transferable) with Approved, Spent, Balance and
 *              % Utilization. Spent = the matching Proposal "Overall Spent - <head>" roll-up (Applicant expenses) plus
 *              the "Overall Spent - <head>(Host)" field (Host expenses).
 */
@RestResource(urlMapping='/InstitutionFundUtilizationAPI/*')
global without sharing class InstitutionFundUtilizationAPI {

    private static final String TYPE_RING_FENCED  = 'Ring Fenced';
    private static final String TYPE_TRANSFERABLE = 'Transferable';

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

    // Same heads -> the "(Host)" spent fields. Spent for a head = the Applicant roll-up + the Host field.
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
    global static ResponseWrapper getFundUtilization() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            String contactId = req.params.get('contactId');
            String applicantIdParam = req.params.get('applicantId');

            if (String.isBlank(contactId)) {
                response.success = false;
                response.message = 'contactId is required.';
                return response;
            }

            Id conId;
            try {
                conId = (Id) contactId;
                if (conId.getSObjectType() != Contact.SObjectType) {
                    response.success = false;
                    response.message = 'Invalid contactId: not a Contact Id.';
                    return response;
                }
            } catch (Exception e) {
                response.success = false;
                response.message = 'Invalid contactId format.';
                return response;
            }

            Id applicantId;
            if (!String.isBlank(applicantIdParam)) {
                try {
                    applicantId = (Id) applicantIdParam;
                    if (applicantId.getSObjectType() != Contact.SObjectType) {
                        response.success = false;
                        response.message = 'Invalid applicantId: not a Contact Id.';
                        return response;
                    }
                } catch (Exception e) {
                    response.success = false;
                    response.message = 'Invalid applicantId format.';
                    return response;
                }
            }

            // Step 1: Contact -> Account (Host)
            List<Contact> conList = [
                SELECT Id, AccountId
                FROM Contact
                WHERE Id = :conId
                LIMIT 1
            ];
            if (conList.isEmpty()) {
                response.success = false;
                response.message = 'Contact not found.';
                return response;
            }
            if (conList[0].AccountId == null) {
                response.success = false;
                response.message = 'Contact is not associated with an Account.';
                return response;
            }
            Id hostId = conList[0].AccountId;

            // Step 2: Host -> AHA -> Proposal (deduped by Proposal)
            Set<Id> hostProposalIds = new Set<Id>();
            Map<Id, String> proposalToHostStatus = new Map<Id, String>();
            for (Applicant_Host_Association__c aha : [
                SELECT Proposal__c, Status__c
                FROM Applicant_Host_Association__c
                WHERE Host__c = :hostId
                AND Proposal__c != null
                ORDER BY CreatedDate ASC
            ]) {
                hostProposalIds.add(aha.Proposal__c);
                // First AHA row of the proposal wins.
                if (!proposalToHostStatus.containsKey(aha.Proposal__c)) {
                    proposalToHostStatus.put(aha.Proposal__c, aha.Status__c);
                }
            }

            FundUtilizationData data = new FundUtilizationData();
            data.applicants = new List<ApplicantOption>();
            data.selectedApplicantId = applicantId;
            data.ringFenced = newSection(TYPE_RING_FENCED);
            data.transferable = newSection(TYPE_TRANSFERABLE);
            data.summary = new SummaryInfo();
            data.summary.totalApproved = 0;
            data.summary.totalSpent = 0;
            data.summary.remainingBalance = 0;
            data.summary.utilizationPercent = 0;

            if (!hostProposalIds.isEmpty()) {
                // Step 3: grantees (coordinators) of the Host's proposals -> dropdown, and proposals per grantee.
                Map<Id, ApplicantOption> applicantMap = new Map<Id, ApplicantOption>();
                Set<Id> selectedProposalIds = new Set<Id>();
                for (Applicant_Proposal_Association__c apa : [
                    SELECT Proposal__c, Contact__c, Contact__r.Name
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c IN :hostProposalIds
                    AND Is_Coordinator__c = true
                    AND Contact__c != null
                    ORDER BY Contact__r.Name ASC, CreatedDate ASC
                ]) {
                    ApplicantOption opt = applicantMap.get(apa.Contact__c);
                    if (opt == null) {
                        opt = new ApplicantOption();
                        opt.applicantId = apa.Contact__c;
                        opt.applicantName = apa.Contact__r.Name;
                        opt.proposalCount = 0;
                        // AHA status of the grantee's first proposal at this Host.
                        opt.hostActiveStatus = proposalToHostStatus.get(apa.Proposal__c);
                        applicantMap.put(apa.Contact__c, opt);
                    }
                    opt.proposalCount++;
                    if (applicantId != null && apa.Contact__c == applicantId) {
                        selectedProposalIds.add(apa.Proposal__c);
                    }
                }
                data.applicants = applicantMap.values();

                // Step 4: which proposals feed the report.
                Set<Id> proposalIds;
                if (applicantId == null) {
                    proposalIds = hostProposalIds;   // All Applicants
                } else {
                    if (!applicantMap.containsKey(applicantId)) {
                        response.success = false;
                        response.message = 'The applicant is not a grantee of any proposal of this institution.';
                        return response;
                    }
                    proposalIds = selectedProposalIds;
                }

                // Step 5: Approved per budget head (Expense_Detail__c) and Spent per head (Proposal roll-ups).
                Set<String> spentFields = new Set<String>(BUDGET_HEAD_TO_SPENT_FIELD.values());
                spentFields.addAll(BUDGET_HEAD_TO_HOST_SPENT_FIELD.values());
                Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>((List<Proposal__c>) Database.query(
                    'SELECT Id, ' + String.join(new List<String>(spentFields), ', ')
                    + ' FROM Proposal__c WHERE Id IN :proposalIds'
                ));

                // type|head -> row, in first-seen order within each type.
                Map<String, HeadRow> rows = new Map<String, HeadRow>();
                for (Expense_Detail__c ed : [
                    SELECT Proposal__c, Budget_Head__c, Type__c, Approved_Amount__c
                    FROM Expense_Detail__c
                    WHERE Proposal__c IN :proposalIds
                    AND Budget_Head__c != null
                    ORDER BY Name ASC
                ]) {
                    String type = ed.Type__c == TYPE_RING_FENCED ? TYPE_RING_FENCED : TYPE_TRANSFERABLE;
                    String key = type + '|' + normalizeHead(ed.Budget_Head__c);
                    HeadRow row = rows.get(key);
                    if (row == null) {
                        row = new HeadRow();
                        row.budgetHead = ed.Budget_Head__c;
                        row.approved = 0;
                        row.spent = 0;
                        rows.put(key, row);
                        (type == TYPE_RING_FENCED ? data.ringFenced : data.transferable).budgetHeads.add(row);
                    }
                    row.approved += nz(ed.Approved_Amount__c);

                    String headKey = normalizeHead(ed.Budget_Head__c);
                    String spentField = BUDGET_HEAD_TO_SPENT_FIELD.get(headKey);
                    String hostSpentField = BUDGET_HEAD_TO_HOST_SPENT_FIELD.get(headKey);
                    Proposal__c p = proposals.get(ed.Proposal__c);
                    if (p != null) {
                        // One Expense_Detail__c per proposal and head; the totals already cover the whole proposal.
                        // Spent = Applicant spent + Host spent.
                        // if (spentField != null) {
                        //     row.spent += nz((Decimal) p.get(spentField));
                        // }
                        if (hostSpentField != null) {
                            row.spent += nz((Decimal) p.get(hostSpentField));
                        }
                    }
                }

                finish(data.ringFenced);
                finish(data.transferable);

                data.summary.totalApproved = data.ringFenced.totalApproved + data.transferable.totalApproved;
                data.summary.totalSpent = data.ringFenced.totalSpent + data.transferable.totalSpent;
                data.summary.remainingBalance = data.summary.totalApproved - data.summary.totalSpent;
                data.summary.utilizationPercent = percent(data.summary.totalSpent, data.summary.totalApproved);
                data.summary.proposalCount = proposalIds.size();
            }

            response.success = true;
            response.message = 'Fund utilization retrieved successfully.';
            response.data = data;
            return response;

        } catch (Exception e) {
            response.success = false;
            response.message = 'Error: ' + e.getMessage();
            return response;
        }
    }

    private static FundSection newSection(String type) {
        FundSection s = new FundSection();
        s.type = type;
        s.budgetHeads = new List<HeadRow>();
        s.totalApproved = 0;
        s.totalSpent = 0;
        s.totalBalance = 0;
        s.totalUtilizationPercent = 0;
        return s;
    }

    // Balance and % per row, then the section total.
    private static void finish(FundSection s) {
        for (HeadRow row : s.budgetHeads) {
            row.balance = row.approved - row.spent;
            row.utilizationPercent = percent(row.spent, row.approved);
            s.totalApproved += row.approved;
            s.totalSpent += row.spent;
        }
        s.totalBalance = s.totalApproved - s.totalSpent;
        s.totalUtilizationPercent = percent(s.totalSpent, s.totalApproved);
    }

    // spent / approved as a percentage with two decimals (0 when nothing is approved).
    private static Decimal percent(Decimal spent, Decimal approved) {
        if (approved == null || approved == 0) {
            return 0;
        }
        return (spent * 100 / approved).setScale(2, RoundingMode.HALF_UP);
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
        global FundUtilizationData data;
    }

    global class FundUtilizationData {
        global List<ApplicantOption> applicants;   // the "Viewing" dropdown (All Applicants = no applicantId)
        global Id selectedApplicantId;             // null = All Applicants
        global SummaryInfo summary;
        global FundSection ringFenced;
        global FundSection transferable;
    }

    global class ApplicantOption {
        global Id applicantId;        // pass back as applicantId
        global String applicantName;
        global Integer proposalCount;
        global String hostActiveStatus;   // Applicant_Host_Association__c.Status__c
    }

    // Top card: Total Grant Utilization, Total Approved, Total Spent, Remaining Balance.
    global class SummaryInfo {
        global Decimal utilizationPercent;
        global Decimal totalApproved;
        global Decimal totalSpent;
        global Decimal remainingBalance;
        global Integer proposalCount;
    }

    // One table: "Ring Fenced Funds" or "Transferable Funds".
    global class FundSection {
        global String type;
        global List<HeadRow> budgetHeads;
        global Decimal totalApproved;
        global Decimal totalSpent;
        global Decimal totalBalance;
        global Decimal totalUtilizationPercent;
    }

    global class HeadRow {
        global String budgetHead;
        global Decimal approved;
        global Decimal spent;
        global Decimal balance;
        global Decimal utilizationPercent;
    }
}