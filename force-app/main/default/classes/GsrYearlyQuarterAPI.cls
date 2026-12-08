/*
 * GsrYearlyQuarterAPI
 * -----------------------------------------------------------------------
 * Year wise version of GsrQuarterAPI's GET (that class is unchanged and still creates expenses through its POST).
 *
 * GET  /services/apexrest/GsrYearlyQuarter/?proposalId=<Proposal__c Id>
 *      Queries the Proposal's Yearly Installments (oldest first), each with its quarters.
 *      Quarter conditions are the same as GsrQuarterAPI: inside the grant period (In_Grant_Period__c), and Active, or with
 *      a report that was Submitted, Approved or Returned. A Yearly Installment is returned only when at least one of its
 *      quarters meets them.
 *      defaultQuarterId = the first Active quarter, else the last quarter returned.
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/GsrYearlyQuarter/*')
global without sharing class GsrYearlyQuarterAPI {

    @HttpGet
    global static YearListResponse getYearlyQuarters() {
        YearListResponse response = new YearListResponse();
        response.yearlyInstallments = new List<YearWrapper>();
        String proposalId = RestContext.request.params.get('proposalId');
        if (String.isBlank(proposalId)) {
            response.success = false;
            response.message = 'proposalId is required.';
            RestContext.response.statusCode = 400;
            return response;
        }
        try {
            Id lastQuarterId;
            for (Yearly_Installments__c installment : [
                SELECT Id, Name__c, Year_Number__c, Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c,
                       Active_Status__c, Base_Installment_Amount__c, Additional_Amount_Total__c, Amount_Approved__c,
                       Revised_Amount__c, Carried_Forward_Amount__c, Previous_Year_s_Interest_Amount__c,
                       Amount_Released__c, Spent_Amount__c, Unspent_Amount__c,
                       (SELECT Id, Quarter_Number__c, FY_Quarter__c, Financial_Year__c, Period_Start_Date__c,
                               Period_End_Date__c, Approved_Amount__c, Amount_Released__c, Spent_Amount__c, Unspent_Amount__c,
                               Report_Status__c, Report_Stage__c, Report_Submitted_On__c, Finance_Comments__c, Status__c,
                               Report_Decision_Date__c, Report_Decision_By__c, Report_Decision_By__r.Name
                        FROM Quarters__r
                        WHERE In_Grant_Period__c = true
                          AND (Status__c = 'Active' OR Report_Status__c IN ('Submitted', 'Approved', 'Returned'))
                        ORDER BY Quarter_Number__c ASC)
                FROM Yearly_Installments__c
                WHERE Proposal__c = :proposalId
                ORDER BY Year_Number__c ASC
            ]) {
                // A year with no quarter meeting the conditions is not returned.
                if (installment.Quarters__r.isEmpty()) {
                    continue;
                }
                YearWrapper year = toYear(installment);
                for (Quarter__c q : installment.Quarters__r) {
                    QuarterWrapper quarter = toQuarter(q);
                    year.quarters.add(quarter);
                    lastQuarterId = q.Id;
                    if (quarter.isCurrent && response.defaultQuarterId == null) {
                        response.defaultQuarterId = q.Id;
                    }
                }
                response.yearlyInstallments.add(year);
            }
            if (response.defaultQuarterId == null) {
                response.defaultQuarterId = lastQuarterId;
            }
            response.success = true;
            response.message = response.yearlyInstallments.isEmpty() ? 'No started quarters found for this proposal.' : 'OK';
        } catch (Exception e) {
            response.success = false;
            response.message = e.getMessage();
            response.yearlyInstallments = new List<YearWrapper>();
            response.defaultQuarterId = null;
            RestContext.response.statusCode = 500;
        }
        return response;
    }

    private static YearWrapper toYear(Yearly_Installments__c installment) {
        YearWrapper year = new YearWrapper();
        // Yearly_Installments__c.Id
        year.yearlyInstallmentId = installment.Id;
        // Yearly_Installments__c.Name__c
        year.name = installment.Name__c;
        // Yearly_Installments__c.Year_Number__c
        year.yearNumber = installment.Year_Number__c;
        // Yearly_Installments__c.Yearly_Installment_Start_Date__c
        year.yearlyInstallmentStartDate = installment.Yearly_Installment_Start_Date__c;
        // Yearly_Installments__c.Yearly_Installment_End_Date__c
        year.yearlyInstallmentEndDate = installment.Yearly_Installment_End_Date__c;
        // Yearly_Installments__c.Active_Status__c
        year.yearlyActiveStatus = installment.Active_Status__c == true;
        // Yearly_Installments__c.Base_Installment_Amount__c
        year.baseInstallmentAmount = installment.Base_Installment_Amount__c;
        // Yearly_Installments__c.Additional_Amount_Total__c
        year.additionalAmountTotal = installment.Additional_Amount_Total__c;
        // Yearly_Installments__c.Amount_Approved__c
        year.yearAmountApproved = installment.Amount_Approved__c;
        // Yearly_Installments__c.Revised_Amount__c
        year.revisedAmount = installment.Revised_Amount__c;
        // Yearly_Installments__c.Carried_Forward_Amount__c
        year.carriedForwardAmount = installment.Carried_Forward_Amount__c;
        // Yearly_Installments__c.Previous_Year_s_Interest_Amount__c
        year.previousYearInterestAmount = installment.Previous_Year_s_Interest_Amount__c;
        // Yearly_Installments__c.Amount_Released__c
        year.amountReleased = installment.Amount_Released__c;
        // Yearly_Installments__c.Spent_Amount__c
        year.spentAmount = installment.Spent_Amount__c;
        // Yearly_Installments__c.Unspent_Amount__c = (Amount_Released__c + Previous_Year_s_Interest_Amount__c) - Spent_Amount__c
        year.unspentAmount = installment.Unspent_Amount__c;
        year.quarters = new List<QuarterWrapper>();
        return year;
    }

    private static QuarterWrapper toQuarter(Quarter__c q) {
        QuarterWrapper w = new QuarterWrapper();
        // Quarter__c.Id
        w.id = q.Id;
        // e.g. Q3 2026-27 (01 Oct 2026 to 31 Dec 2026): FY_Quarter__c, Financial_Year__c, Period_Start_Date__c, Period_End_Date__c
        w.label = label(q);
        // Quarter__c.FY_Quarter__c
        w.fyQuarter = q.FY_Quarter__c;
        // Quarter__c.Financial_Year__c
        w.financialYear = q.Financial_Year__c;
        // Quarter__c.Period_Start_Date__c
        w.periodStartDate = q.Period_Start_Date__c;
        // Quarter__c.Period_End_Date__c
        w.periodEndDate = q.Period_End_Date__c;
        // Quarter__c.Approved_Amount__c
        w.approvedAmount = q.Approved_Amount__c;
        // Quarter__c.Amount_Released__c
        w.totalReleased = q.Amount_Released__c;
        // Quarter__c.Spent_Amount__c
        w.totalSpent = q.Spent_Amount__c;
        // Quarter__c.Unspent_Amount__c
        w.unspentAmount = q.Unspent_Amount__c;
        // Quarter__c.Status__c = 'Active'
        w.isCurrent = q.Status__c == 'Active';
        // Quarter__c.Report_Status__c
        w.reportStatus = q.Report_Status__c;
        // Quarter__c.Report_Stage__c
        w.reportStage = q.Report_Stage__c;
        // Quarter__c.Report_Submitted_On__c
        w.reportSubmittedOn = q.Report_Submitted_On__c;
        // Quarter__c.Finance_Comments__c
        w.financeComments = q.Finance_Comments__c;
        // Quarter__c.Report_Decision_Date__c
        w.reportDecisionDate = q.Report_Decision_Date__c;
        // Quarter__c.Report_Decision_By__c
        w.reportDecisionById = q.Report_Decision_By__c;
        // Quarter__c.Report_Decision_By__r.Name
        w.reportDecisionBy = q.Report_Decision_By__r.Name;
        // Quarter__c.Status__c
        w.status = q.Status__c;
        // Report not Submitted / Approved, and the report window is open (QuarterReportService)
        w.canEdit = !QuarterReportService.isLocked(q.Report_Status__c) && QuarterReportService.isWindowOpen(q);
        // No carry-forward between quarters: openingBalance is always 0
        Decimal released = q.Amount_Released__c == null ? 0 : q.Amount_Released__c;
        Decimal spent = q.Spent_Amount__c == null ? 0 : q.Spent_Amount__c;
        w.openingBalance = 0;
        // Quarter__c.Amount_Released__c (0 when blank)
        w.availableFunds = released;
        // availableFunds - Quarter__c.Spent_Amount__c
        w.balance = w.availableFunds - spent;
        return w;
    }

    // e.g. Q3 2026-27 (01 Oct 2026 to 31 Dec 2026)
    private static String label(Quarter__c q) {
        String text = String.isBlank(q.FY_Quarter__c) ? 'Quarter ' + q.Quarter_Number__c : q.FY_Quarter__c;
        if (!String.isBlank(q.Financial_Year__c)) {
            text += ' ' + q.Financial_Year__c;
        }
        if (q.Period_Start_Date__c != null && q.Period_End_Date__c != null) {
            text += ' (' + formatDate(q.Period_Start_Date__c) + ' to ' + formatDate(q.Period_End_Date__c) + ')';
        }
        return text;
    }

    private static String formatDate(Date d) {
        return Datetime.newInstance(d, Time.newInstance(0, 0, 0, 0)).format('dd MMM yyyy');
    }

    global class YearListResponse {
        global Boolean success;
        global String message;
        global Id defaultQuarterId;                       // first Active quarter, else the last quarter returned
        global List<YearWrapper> yearlyInstallments;      // Yearly_Installments__c of the proposal, oldest first
    }

    global class YearWrapper {
        global Id yearlyInstallmentId;                    // Yearly_Installments__c.Id
        global String name;                               // Yearly_Installments__c.Name__c
        global Decimal yearNumber;                        // Yearly_Installments__c.Year_Number__c
        global Date yearlyInstallmentStartDate;           // Yearly_Installments__c.Yearly_Installment_Start_Date__c
        global Date yearlyInstallmentEndDate;             // Yearly_Installments__c.Yearly_Installment_End_Date__c
        global Boolean yearlyActiveStatus;                // Yearly_Installments__c.Active_Status__c
        global Decimal baseInstallmentAmount;             // Yearly_Installments__c.Base_Installment_Amount__c
        global Decimal additionalAmountTotal;             // Yearly_Installments__c.Additional_Amount_Total__c
        global Decimal yearAmountApproved;                // Yearly_Installments__c.Amount_Approved__c
        global Decimal revisedAmount;                     // Yearly_Installments__c.Revised_Amount__c
        global Decimal carriedForwardAmount;              // Yearly_Installments__c.Carried_Forward_Amount__c
        global Decimal previousYearInterestAmount;        // Yearly_Installments__c.Previous_Year_s_Interest_Amount__c
        global Decimal amountReleased;                    // Yearly_Installments__c.Amount_Released__c
        global Decimal spentAmount;                       // Yearly_Installments__c.Spent_Amount__c
        global Decimal unspentAmount;                     // Yearly_Installments__c.Unspent_Amount__c
        global List<QuarterWrapper> quarters;             // this year's Quarter__c records meeting the conditions
    }

    global class QuarterWrapper {
        global Id id;                                     // Quarter__c.Id
        global String label;                              // FY_Quarter__c + Financial_Year__c + period dates
        global String fyQuarter;                          // Quarter__c.FY_Quarter__c
        global String financialYear;                      // Quarter__c.Financial_Year__c
        global Date periodStartDate;                      // Quarter__c.Period_Start_Date__c
        global Date periodEndDate;                        // Quarter__c.Period_End_Date__c
        global Decimal approvedAmount;                    // Quarter__c.Approved_Amount__c
        global Decimal totalReleased;                     // Quarter__c.Amount_Released__c
        global Decimal totalSpent;                        // Quarter__c.Spent_Amount__c
        global Decimal unspentAmount;                     // Quarter__c.Unspent_Amount__c
        global Boolean isCurrent;                         // Quarter__c.Status__c = 'Active'
        global String reportStatus;                       // Quarter__c.Report_Status__c
        global String reportStage;                        // Quarter__c.Report_Stage__c
        global Datetime reportSubmittedOn;                // Quarter__c.Report_Submitted_On__c
        global String financeComments;                    // Quarter__c.Finance_Comments__c
        global Datetime reportDecisionDate;               // Quarter__c.Report_Decision_Date__c
        global Id reportDecisionById;                     // Quarter__c.Report_Decision_By__c
        global String reportDecisionBy;                   // Quarter__c.Report_Decision_By__r.Name
        global String status;                             // Quarter__c.Status__c
        global Boolean canEdit;                           // report not locked and report window open
        global Decimal openingBalance;                    // always 0 (no carry-forward between quarters)
        global Decimal availableFunds;                    // Quarter__c.Amount_Released__c, blank as 0
        global Decimal balance;                           // availableFunds - Quarter__c.Spent_Amount__c
    }
}