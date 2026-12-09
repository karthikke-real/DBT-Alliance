/*
 * GsrHostReportAPI
 * -----------------------------------------------------------------------
 * REST API behind the Host Finance "Grant Settlement Report" (GSR) first page.
 *
 * GET  /services/apexrest/GsrHostReport/?proposalId=<Proposal__c Id>[&quarterId=<Quarter__c Id>]
 *      header: applicantName (coordinator), applicationId (Proposal_Id__c), institution (Host account).
 *      quarters / defaultQuarterId: the quarter picklist (replaces GsrQuarterAPI for the Host screen).
 *      quarterId is optional: when omitted the default quarter (first Active, else the latest) is shown.
 *      Head-wise amounts of the Host expenses (Expense__c.Type__c = 'Host'), one row per Budget Head:
 *        quarterAmount   = this quarter only
 *        aggregateAmount = all quarters of the proposal
 *      (The Interest head uses Interest_Amount__c, falling back to Amount_INR__c; every other head Amount_INR__c.)
 *      Also returns the Host report state of the quarter and canAdd / canSubmit flags for the buttons.
 *      The Host report is locked per Yearly Installment: if any quarter under the same Yearly Installment has its
 *      Host report Submitted or Approved, hostLocked is true and canAdd / canSubmit are false for all of them.
 *
 * POST /services/apexrest/GsrHostReport/
 *      Body: { "quarterId": "<Quarter__c Id>" }
 *      Host Finance submits its report for the quarter (Report_Status_Host__c = Submitted). The Host expense rows of
 *      the quarter then lock (ExpenseQuarterValidator). The applicant report (GsrReportAPI) is unaffected.
 *
 * Expenses are added from the Add Expense screen through GsrExpenseCaptureAPI.
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/GsrHostReport/*')
global without sharing class GsrHostReportAPI {

    private static final String HEAD_INTEREST = 'Interest';
    private static final String TYPE_HOST = 'Host';

    @HttpGet
    global static HeadwiseResponse getHeadwise() {
        HeadwiseResponse response = new HeadwiseResponse();
        response.budgetHeads = new List<BudgetHeadAmount>();
        response.quarters = new List<QuarterOption>();
        String proposalId = RestContext.request.params.get('proposalId');
        String quarterId = RestContext.request.params.get('quarterId');
        if (String.isBlank(proposalId)) {
            return failGet(response, 400, 'proposalId is required.');
        }
        try {
            // Page header (Applicant · Application Id · Institution), filled even when no quarter is reportable.
            response.header = buildHeader(proposalId);

            // Quarter picklist (same rule as GsrQuarterAPI, but with the Host report state): in the grant period and
            // Active, or with a host report that was submitted, approved or returned. Grant order.
            for (Quarter__c opt : [
                SELECT Id, FY_Quarter__c, Financial_Year__c, Quarter_Number__c, Period_Start_Date__c,
                       Period_End_Date__c, Status__c, Report_Status_Host__c, Report_Stage_Host__c
                FROM Quarter__c
                WHERE Proposal__c = :proposalId AND In_Grant_Period__c = true
                  AND (Status__c = 'Active' OR Report_Status_Host__c IN ('Submitted', 'Approved', 'Returned'))
                ORDER BY Yearly_Installment__r.Year_Number__c ASC, Quarter_Number__c ASC
            ]) {
                QuarterOption o = new QuarterOption();
                o.id = opt.Id;
                o.label = quarterLabel(opt);
                o.fyQuarter = opt.FY_Quarter__c;
                o.financialYear = opt.Financial_Year__c;
                o.periodStartDate = opt.Period_Start_Date__c;
                o.periodEndDate = opt.Period_End_Date__c;
                o.status = opt.Status__c;
                o.isCurrent = opt.Status__c == 'Active';
                o.reportStatus = opt.Report_Status_Host__c;
                o.reportStage = opt.Report_Stage_Host__c;
                response.quarters.add(o);
                // Ascending order: the first Active quarter wins.
                if (o.isCurrent && response.defaultQuarterId == null) {
                    response.defaultQuarterId = opt.Id;
                }
            }
            if (response.defaultQuarterId == null && !response.quarters.isEmpty()) {
                response.defaultQuarterId = response.quarters[response.quarters.size() - 1].id;
            }

            // No quarterId sent: show the default quarter.
            if (String.isBlank(quarterId)) {
                if (response.defaultQuarterId == null) {
                    response.success = true;
                    response.message = 'No reportable quarters found for this proposal.';
                    return response;
                }
                quarterId = response.defaultQuarterId;
            }

            List<Quarter__c> quarters = [
                SELECT Id, Proposal__c, FY_Quarter__c, Financial_Year__c, Period_Start_Date__c, Period_End_Date__c,
                       Status__c, In_Grant_Period__c, Report_Status_Host__c, Report_Stage_Host__c,
                       Report_Submitted_On_Host__c, Yearly_Installment__c,
                       Yearly_Installment__r.Yearly_Installment_Start_Date__c,
                       Yearly_Installment__r.Yearly_Installment_End_Date__c
                FROM Quarter__c
                WHERE Id = :quarterId
                LIMIT 1
            ];
            if (quarters.isEmpty()) {
                return failGet(response, 404, 'Quarter not found.');
            }
            Quarter__c q = quarters[0];
            if (q.Proposal__c != proposalId) {
                return failGet(response, 400, 'The quarter does not belong to this proposal.');
            }

            Map<String, Decimal> quarterTotals = sumByHead(proposalId, quarterId);
            Map<String, Decimal> aggregateTotals = sumByHead(proposalId, null);

            // Every Budget Head in picklist order, so heads without expenses still show (as 0).
            Decimal quarterTotal = 0;
            Decimal aggregateTotal = 0;
            for (Schema.PicklistEntry entry : Expense__c.Budget_Head__c.getDescribe().getPicklistValues()) {
                if (!entry.isActive()) {
                    continue;
                }
                BudgetHeadAmount row = new BudgetHeadAmount();
                row.budgetHead = entry.getValue();
                row.quarterAmount = quarterTotals.containsKey(row.budgetHead) ? quarterTotals.get(row.budgetHead) : 0;
                row.aggregateAmount = aggregateTotals.containsKey(row.budgetHead) ? aggregateTotals.get(row.budgetHead) : 0;
                // Interest is shown as a row but left out of the totals (neither added nor deducted).
                if (row.budgetHead != HEAD_INTEREST) {
                    quarterTotal += row.quarterAmount;
                    aggregateTotal += row.aggregateAmount;
                }
                response.budgetHeads.add(row);
            }
            response.totalQuarterAmount = quarterTotal;
            response.totalAggregateAmount = aggregateTotal;

            response.quarterId = q.Id;
            response.fyQuarter = q.FY_Quarter__c;
            response.financialYear = q.Financial_Year__c;
            response.periodStartDate = q.Period_Start_Date__c;
            response.periodEndDate = q.Period_End_Date__c;
            response.yearlyInstallmentStartDate = q.Yearly_Installment__r.Yearly_Installment_Start_Date__c;
            response.yearlyInstallmentEndDate = q.Yearly_Installment__r.Yearly_Installment_End_Date__c;
            response.reportStatus = q.Report_Status_Host__c;
            response.reportStage = q.Report_Stage_Host__c;
            response.reportSubmittedOn = q.Report_Submitted_On_Host__c;
            // The Host report is locked per Yearly Installment: a Submitted/Approved Host report on any quarter of
            // the installment closes Add Expense and Submit GSR for all of its quarters.
            Boolean installmentLocked = QuarterReportService.isHostReportLocked(q);
            response.hostLocked = installmentLocked;
            Boolean open = !installmentLocked && QuarterReportService.isWindowOpen(q);
            response.canAdd = open;                                   // Add Expense
            response.canSubmit = open && q.Status__c == 'Active' && q.In_Grant_Period__c != false;  // Submit GSR

            response.success = true;
            response.message = 'OK';
        } catch (Exception e) {
            return failGet(response, 500, e.getMessage());
        }
        return response;
    }

    @HttpPost
    global static SubmitResponse submit() {
        SubmitResponse response = new SubmitResponse();
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
                RestContext.request.requestBody.toString()
            );
            Id quarterId = body.get('quarterId') == null ? null : (Id) String.valueOf(body.get('quarterId'));

            QuarterReportService.submitHost(quarterId);

            Quarter__c q = [
                SELECT Id, Report_Status_Host__c, Report_Stage_Host__c, Report_Submitted_On_Host__c
                FROM Quarter__c WHERE Id = :quarterId
            ];
            response.success = true;
            response.message = 'Host report submitted.';
            response.quarterId = q.Id;
            response.reportStatus = q.Report_Status_Host__c;
            response.reportStage = q.Report_Stage_Host__c;
            response.submittedOn = q.Report_Submitted_On_Host__c;
        } catch (QuarterReportService.ReportException e) {
            return failSubmit(response, 400, e.getMessage());
        } catch (Exception e) {
            return failSubmit(response, 500, e.getMessage());
        }
        return response;
    }

    // Header of the page: coordinator contact (APA.Is_Coordinator__c), Proposal_Id__c and the Host (AHA) Account name.
    private static HeaderInfo buildHeader(Id proposalId) {
        HeaderInfo header = new HeaderInfo();
        for (Proposal__c p : [SELECT Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
            header.applicationId = p.Proposal_Id__c;
        }
        for (Applicant_Proposal_Association__c apa : [
            SELECT Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true
            ORDER BY CreatedDate ASC
            LIMIT 1
        ]) {
            header.applicantName = apa.Contact__r.Name;
        }
        for (Applicant_Host_Association__c aha : [
            SELECT Host__r.Name, Status__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId AND Host__c != null
            ORDER BY CreatedDate ASC
            LIMIT 1
        ]) {
            header.institution = aha.Host__r.Name;
            header.hostActiveStatus = aha.Status__c;
        }
        return header;
    }

    // Budget Head -> total of the Host expenses (whole proposal, or one quarter when quarterId is given).
    private static Map<String, Decimal> sumByHead(Id proposalId, Id quarterId) {
        List<AggregateResult> rows = quarterId == null
            ? [SELECT Budget_Head__c head, SUM(Amount_INR__c) amount, SUM(Interest_Amount__c) interest
               FROM Expense__c
               WHERE Proposal__c = :proposalId AND Type__c = :TYPE_HOST
               GROUP BY Budget_Head__c]
            : [SELECT Budget_Head__c head, SUM(Amount_INR__c) amount, SUM(Interest_Amount__c) interest
               FROM Expense__c
               WHERE Proposal__c = :proposalId AND Quarter__c = :quarterId AND Type__c = :TYPE_HOST
               GROUP BY Budget_Head__c];

        Map<String, Decimal> totals = new Map<String, Decimal>();
        for (AggregateResult ar : rows) {
            String head = (String) ar.get('head');
            if (head == null) {
                continue;
            }
            // Interest rows carry Interest_Amount__c; older rows only have Amount_INR__c, so fall back to it.
            Decimal amount = (Decimal) ar.get('amount');
            if (head == HEAD_INTEREST && ar.get('interest') != null) {
                amount = (Decimal) ar.get('interest');
            }
            totals.put(head, amount == null ? 0 : amount);
        }
        return totals;
    }

    // e.g. Q3 2026-27 (01 Oct 2026 to 31 Dec 2026)
    private static String quarterLabel(Quarter__c q) {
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

    private static HeadwiseResponse failGet(HeadwiseResponse response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    private static SubmitResponse failSubmit(SubmitResponse response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    global class HeadwiseResponse {
        global Boolean success;
        global String message;
        global HeaderInfo header;            // "Applicant: … · <Application Id> · <Institution>"
        global Id defaultQuarterId;          // the quarter shown when quarterId is not sent
        global List<QuarterOption> quarters; // the quarter picklist
        global Id quarterId;                 // the quarter the amounts below belong to
        global String fyQuarter;
        global String financialYear;
        global Date periodStartDate;
        global Date periodEndDate;
        global Date yearlyInstallmentStartDate; // Yearly_Installments__c.Yearly_Installment_Start_Date__c
        global Date yearlyInstallmentEndDate;   // Yearly_Installments__c.Yearly_Installment_End_Date__c
        global String reportStatus;          // Report_Status_Host__c
        global String reportStage;           // Report_Stage_Host__c
        global Datetime reportSubmittedOn;   // Report_Submitted_On_Host__c
        global Boolean hostLocked;           // Host report Submitted/Approved on this quarter or any quarter of its Yearly Installment
        global Boolean canAdd;              // Add Expense allowed
        global Boolean canSubmit;            // Submit GSR allowed
        global List<BudgetHeadAmount> budgetHeads;
        global Decimal totalQuarterAmount;
        global Decimal totalAggregateAmount;
    }

    global class HeaderInfo {
        global String applicantName;   // coordinator contact name (APA.Is_Coordinator__c)
        global String applicationId;   // Proposal_Id__c
        global String institution;     // Host Account name (AHA)
        global String hostActiveStatus; // Applicant_Host_Association__c.Status__c
    }

    global class QuarterOption {
        global Id id;
        global String label;
        global String fyQuarter;
        global String financialYear;
        global Date periodStartDate;
        global Date periodEndDate;
        global String status;        // Quarter Status: Active / De-Active
        global Boolean isCurrent;
        global String reportStatus;  // Report_Status_Host__c
        global String reportStage;   // Report_Stage_Host__c
    }

    global class BudgetHeadAmount {
        global String budgetHead;
        global Decimal quarterAmount;
        global Decimal aggregateAmount;
    }

    global class SubmitResponse {
        global Boolean success;
        global String message;
        global Id quarterId;
        global String reportStatus;
        global String reportStage;
        global Datetime submittedOn;
    }
}