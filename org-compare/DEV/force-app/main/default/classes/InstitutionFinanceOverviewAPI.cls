/**
 * @description REST API for the Institution "Finance Overview" tab.
 *              Resolves Contact.AccountId -> Applicant_Host_Association__c.Host__c -> Proposal__c and returns:
 *                1. Funding summary card (Requested / Approved / Released / Utilized / Remaining)
 *                2. "Fund Receive" table, one row per Yearly_Installments__c of the current Financial Year (Apr-Mar).
 */
@RestResource(urlMapping='/InstitutionFinanceOverviewAPI/*')
global without sharing class InstitutionFinanceOverviewAPI {

    private static final String STATUS_RECEIVED  = 'Received';
    private static final String STATUS_PARTIAL   = 'Partially Received';

    @HttpGet
    global static ResponseWrapper getFinanceOverview() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            String contactId = req.params.get('contactId');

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
            Set<Id> proposalIds = new Set<Id>();
            Map<Id, String> proposalToHostStatus = new Map<Id, String>();
            for (Applicant_Host_Association__c aha : [
                SELECT Proposal__c, Status__c
                FROM Applicant_Host_Association__c
                WHERE Host__c = :hostId
                AND Proposal__c != null
                ORDER BY CreatedDate ASC
            ]) {
                proposalIds.add(aha.Proposal__c);
                // First AHA row of the proposal wins.
                if (!proposalToHostStatus.containsKey(aha.Proposal__c)) {
                    proposalToHostStatus.put(aha.Proposal__c, aha.Status__c);
                }
            }

            FundingSummary summary = new FundingSummary();
            summary.requested = 0;
            summary.approved  = 0;
            summary.released  = 0;
            summary.utilized  = 0;
            summary.remaining = 0;
            List<FundReceiveItem> fundReceive = new List<FundReceiveItem>();

            if (!proposalIds.isEmpty()) {
                // Step 3: card totals straight off the Proposals.
                for (Proposal__c p : [
                    SELECT Id, Grand_Total_Cost__c, Requested_Amount__c,
                           Total_Approved_Amount__c, Total_Released_Amount__c,
                           Total_Spent_Amount__c, Total_Remaining_Amount__c
                    FROM Proposal__c
                    WHERE Id IN :proposalIds
                ]) {
                    // Grand_Total_Cost__c wins when populated, else fall back to Requested_Amount__c.
                    summary.requested += (p.Grand_Total_Cost__c != null)
                        ? p.Grand_Total_Cost__c
                        : nz(p.Requested_Amount__c);
                    summary.approved  += nz(p.Total_Approved_Amount__c);
                    summary.released  += nz(p.Total_Released_Amount__c);
                    summary.utilized  += nz(p.Total_Spent_Amount__c);
                    summary.remaining += nz(p.Total_Remaining_Amount__c);
                }

                // Step 4: coordinator contact per proposal (APA.Is_Coordinator__c).
                Map<Id, String> proposalToCoordinator = new Map<Id, String>();
                for (Applicant_Proposal_Association__c apa : [
                    SELECT Proposal__c, Contact__r.Name
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c IN :proposalIds
                    AND Is_Coordinator__c = true
                    ORDER BY CreatedDate ASC
                ]) {
                    if (!proposalToCoordinator.containsKey(apa.Proposal__c)) {
                        proposalToCoordinator.put(apa.Proposal__c, apa.Contact__r.Name);
                    }
                }

                // Step 5: Yearly Installments overlapping the current Financial Year (1 Apr - 31 Mar).
                Date fyStart = getFinancialYearStart(Date.today());
                Date fyEnd   = fyStart.addYears(1).addDays(-1);

                for (Yearly_Installments__c yi : [
                    SELECT Id, Name, Proposal__c, Proposal__r.Proposal_Id__c,
                           Year_Number__c, Status__c,
                           Amount_Approved__c, Amount_Released__c, Spent_Amount__c,
                           Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c
                    FROM Yearly_Installments__c
                    WHERE Proposal__c IN :proposalIds
                    AND Yearly_Installment_Start_Date__c <= :fyEnd
                    AND Yearly_Installment_End_Date__c >= :fyStart
                    ORDER BY Proposal__r.Proposal_Id__c ASC, Year_Number__c ASC
                ]) {
                    Decimal sanctioned = nz(yi.Amount_Approved__c);
                    Decimal received   = nz(yi.Amount_Released__c);

                    FundReceiveItem item = new FundReceiveItem();
                    item.yearlyInstallmentId = yi.Id;
                    item.yearlyInstallmentName = yi.Name;
                    item.yearNumber          = yi.Year_Number__c;
                    item.applicantName       = proposalToCoordinator.get(yi.Proposal__c);
                    item.applicationId       = yi.Proposal__r.Proposal_Id__c;
                    item.proposalRecordId    = yi.Proposal__c;
                    item.totalSanctioned     = sanctioned;
                    item.amountReceived      = received;
                    item.amountSpent         = nz(yi.Spent_Amount__c);
                    item.currentState        = (sanctioned == received) ? STATUS_RECEIVED : STATUS_PARTIAL;
                    item.hostActiveStatus    = proposalToHostStatus.get(yi.Proposal__c);
                    fundReceive.add(item);
                }
            }

            FinanceData data = new FinanceData();
            data.fundingSummary = summary;
            data.fundReceive    = fundReceive;

            response.success = true;
            response.message = 'Finance overview retrieved successfully.';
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

    // Indian Financial Year starts on 1 April.
    private static Date getFinancialYearStart(Date d) {
        Integer startYear = d.month() >= 4 ? d.year() : d.year() - 1;
        return Date.newInstance(startYear, 4, 1);
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global FinanceData data;
    }

    global class FinanceData {
        global FundingSummary fundingSummary;
        global List<FundReceiveItem> fundReceive;
    }

    // Card: "Comprehensive Funding Overview (Current FY)"
    global class FundingSummary {
        global Decimal requested;
        global Decimal approved;
        global Decimal released;
        global Decimal utilized;
        global Decimal remaining;
    }

    // Table: "Fund Receive". Date of Receipt / Next Instalment intentionally omitted.
    global class FundReceiveItem {
        global String yearlyInstallmentId;
        global String yearlyInstallmentName;
        global Decimal yearNumber;
        global String applicantName;
        global String applicationId;
        global String proposalRecordId;
        global Decimal totalSanctioned;
        global Decimal amountReceived;
        global Decimal amountSpent;
        global String currentState;
        global String hostActiveStatus;   // Applicant_Host_Association__c.Status__c
    }
}