/*
 * ProposalAnnualReportAPI
 * -----------------------------------------------------------------------
 * REST API behind the portal's Annual Report chart ("Grant Release vs Utilization").
 *
 * GET /services/apexrest/ProposalAnnualReport/?proposalId=<Proposal__c Id>
 *     Returns the proposal's grant years (Yearly_Installments__c, in year order) and, inside each year, its quarters in the
 *     grant (Quarter__c with In_Grant_Period__c = true, in quarter order). All amounts are raw INR numbers.
 *
 *     Year:    approvedAmount (the reviewed Revised Amount when filled, otherwise the Amount Approved), amountApproved,
 *              revisedAmount, scheduledAmount, releasedAmount (paid), spentAmount
 *     Quarter: approvedAmount, scheduledAmount, releasedAmount (paid), spentAmount (every expense of the quarter, whatever the
 *              report state), status (Active / De-Active), reportStage (Open, Submitted, Approved, Returned)
 *
 * Not filtered by the quarter's Status: the whole history of the grant is returned. Read-only.
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/ProposalAnnualReport/*')
global without sharing class ProposalAnnualReportAPI {

    @HttpGet
    global static AnnualReportResponse getAnnualReport() {
        AnnualReportResponse response = new AnnualReportResponse();
        response.years = new List<YearWrapper>();
        String proposalId = RestContext.request.params.get('proposalId');
        if (String.isBlank(proposalId)) {
            return fail(response, 400, 'proposalId is required.');
        }
        try {
            response.proposalId = proposalId;
            for (Proposal__c proposal : [SELECT Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
                response.proposalNumber = proposal.Proposal_Id__c;
            }

            Map<Id, YearWrapper> yearById = new Map<Id, YearWrapper>();
            for (Yearly_Installments__c yearly : [
                SELECT Id, Name, Year_Number__c, Amount_Approved__c, Revised_Amount__c, Scheduled_Amount__c, Amount_Released__c,
                       Spent_Amount__c, Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c, Active_Status__c,
                       Carried_Forward_Amount__c, Unspent_Amount__c
                FROM Yearly_Installments__c
                WHERE Proposal__c = :proposalId
                ORDER BY Year_Number__c ASC, Name ASC
            ]) {
                YearWrapper year = new YearWrapper();
                year.id = yearly.Id;
                year.name = yearly.Name;
                year.yearNumber = yearly.Year_Number__c;
                year.startDate = yearly.Yearly_Installment_Start_Date__c;
                year.endDate = yearly.Yearly_Installment_End_Date__c;
                year.isActive = yearly.Active_Status__c == true;
                year.amountApproved = nz(yearly.Amount_Approved__c);
                year.revisedAmount = yearly.Revised_Amount__c;
                year.approvedAmount = yearly.Revised_Amount__c != null ? yearly.Revised_Amount__c : nz(yearly.Amount_Approved__c);
                year.scheduledAmount = nz(yearly.Scheduled_Amount__c);
                year.releasedAmount = nz(yearly.Amount_Released__c);
                year.spentAmount = nz(yearly.Spent_Amount__c);
                year.carriedForwardAmount = nz(yearly.Carried_Forward_Amount__c);
                year.unspentAmount = nz(yearly.Unspent_Amount__c);
                year.quarters = new List<QuarterWrapper>();
                yearById.put(yearly.Id, year);
                response.years.add(year);
            }

            // The grant's quarters, in sequence: the year, then the quarter within the year.
            for (Quarter__c q : [
                SELECT Id, Yearly_Installment__c, FY_Quarter__c, Financial_Year__c, Quarter_Number__c, Approved_Amount__c,
                       Scheduled_Release_Amount__c, Amount_Released__c, Spent_Amount__c, Status__c, Report_Stage__c
                FROM Quarter__c
                WHERE Proposal__c = :proposalId AND In_Grant_Period__c = true
                ORDER BY Yearly_Installment__r.Year_Number__c ASC, Quarter_Number__c ASC
            ]) {
                YearWrapper year = yearById.get(q.Yearly_Installment__c);
                if (year == null) {
                    continue;
                }
                QuarterWrapper w = new QuarterWrapper();
                w.id = q.Id;
                w.quarter = q.FY_Quarter__c;
                w.quarterNumber = q.Quarter_Number__c;
                w.financialYear = q.Financial_Year__c;
                w.label = q.FY_Quarter__c + ' ' + q.Financial_Year__c;
                w.approvedAmount = nz(q.Approved_Amount__c);
                w.scheduledAmount = nz(q.Scheduled_Release_Amount__c);
                w.releasedAmount = nz(q.Amount_Released__c);
                w.spentAmount = nz(q.Spent_Amount__c);
                w.status = q.Status__c;
                w.reportStage = q.Report_Stage__c;
                year.quarters.add(w);
                if (year.financialYear == null) {
                    year.financialYear = q.Financial_Year__c;
                }
            }
            response.success = true;
            response.message = response.years.isEmpty() ? 'No yearly installments found for this proposal.' : 'OK';
        } catch (Exception e) {
            return fail(response, 500, e.getMessage());
        }
        return response;
    }

    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }

    private static AnnualReportResponse fail(AnnualReportResponse response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    global class AnnualReportResponse {
        global Boolean success;
        global String message;
        global String proposalId;
        global String proposalNumber;
        global List<YearWrapper> years;
    }

    global class YearWrapper {
        global Id id;
        global String name;
        global Decimal yearNumber;
        // e.g. 2026-27, from the year's quarters
        global String financialYear;
        global Date startDate;
        global Date endDate;
        // the Active (current) year: the one payments are allowed for
        global Boolean isActive;
        // the reviewed Revised Amount when filled, otherwise the Amount Approved
        global Decimal approvedAmount;
        global Decimal amountApproved;
        global Decimal revisedAmount;
        global Decimal scheduledAmount;
        global Decimal releasedAmount;
        global Decimal spentAmount;
        // the previous year's unspent amount carried into this year (negative when overspent)
        global Decimal carriedForwardAmount;
        // releasedAmount + carriedForwardAmount - spentAmount
        global Decimal unspentAmount;
        global List<QuarterWrapper> quarters;
    }

    global class QuarterWrapper {
        global Id id;
        // Q1 .. Q4
        global String quarter;
        global Decimal quarterNumber;
        global String financialYear;
        // e.g. Q3 2026-27
        global String label;
        global Decimal approvedAmount;
        global Decimal scheduledAmount;
        global Decimal releasedAmount;
        global Decimal spentAmount;
        // Active / De-Active
        global String status;
        // Open, Submitted, Approved, Returned
        global String reportStage;
    }
}