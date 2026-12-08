/*
 * GsrQuarterAPI
 * -----------------------------------------------------------------------
 * REST API behind the GSR (Expense__c) screen's Quarter picklist.
 *
 * GET  /services/apexrest/GsrQuarter/?proposalId=<Proposal__c Id>
 *      Returns the Proposal's quarters that have already started
 *      (Period_Start_Date__c <= today) and are inside the grant period (In_Grant_Period__c), oldest first, so past quarters can still be reported.
 *      defaultQuarterId = the quarter containing today, else the latest started one.
 *
 * POST /services/apexrest/GsrQuarter/
 *      Body: { "proposalId": "...", "quarterId": "...", "expense": { "Expense_Date__c": "2026-10-19",
 *              "Amount_INR__c": 1500, ... any other Expense__c fields by API name } }
 *      Creates the Expense__c tagged with the chosen Quarter__c. The quarter is checked by
 *      ExpenseQuarterValidator (same Proposal, already started), which also guards every other
 *      way an Expense__c is saved. Multiple expenses per quarter are allowed.
 *
 * Independent of CreateExpenseWithQuarterAPI, which tags the old Quarterly_Master__c by month.
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/GsrQuarter/*')
global without sharing class GsrQuarterAPI {

    @HttpGet
    global static QuarterListResponse getQuarters() {
        QuarterListResponse response = new QuarterListResponse();
        response.quarters = new List<QuarterWrapper>();
        String proposalId = RestContext.request.params.get('proposalId');
        if (String.isBlank(proposalId)) {
            return failList(response, 400, 'proposalId is required.');
        }
        try {
            Date today = Date.today();
            // Running totals of the earlier quarters (only used by the old carry-forward, now off).
            Decimal cumulativeReleased = 0;
            Decimal cumulativeSpent = 0;
            // Old filter: WHERE Proposal__c = :proposalId AND Period_Start_Date__c <= :today AND In_Grant_Period__c = true
            // Previous filter: ... AND (Period_Start_Date__c <= :today OR Status__c = 'Active' OR Report_Status__c = 'Approved')
            // Now no dates: in the grant period, and Active, or with a report that was submitted, approved or returned (so a
            // returned report stays reachable). Order: the grant sequence (year, then quarter within the year).
            for (Quarter__c q : [
                SELECT Id, Quarter_Number__c, FY_Quarter__c, Financial_Year__c, Period_Start_Date__c,
                       Period_End_Date__c, Approved_Amount__c, Amount_Released__c, Spent_Amount__c, Unspent_Amount__c,
                       Report_Status__c, Report_Stage__c, Report_Submitted_On__c, Finance_Comments__c, Status__c,
                       Report_Decision_Date__c, Report_Decision_By__c, Report_Decision_By__r.Name,
                       Yearly_Installment__c, Yearly_Installment__r.Year_Number__c, Yearly_Installment__r.Yearly_Installment_Start_Date__c,
                       Yearly_Installment__r.Yearly_Installment_End_Date__c, Yearly_Installment__r.Active_Status__c,
                       Yearly_Installment__r.Base_Installment_Amount__c, Yearly_Installment__r.Additional_Amount_Total__c,
                       Yearly_Installment__r.Amount_Approved__c
                FROM Quarter__c
                WHERE Proposal__c = :proposalId AND In_Grant_Period__c = true
                  AND (Status__c = 'Active' OR Report_Status__c IN ('Submitted', 'Approved', 'Returned'))
                ORDER BY Yearly_Installment__r.Year_Number__c ASC, Quarter_Number__c ASC
            ]) {
                QuarterWrapper w = new QuarterWrapper();
                w.id = q.Id;
                w.label = label(q);
                w.fyQuarter = q.FY_Quarter__c;
                w.financialYear = q.Financial_Year__c;
                w.periodStartDate = q.Period_Start_Date__c;
                w.periodEndDate = q.Period_End_Date__c;
                w.approvedAmount = q.Approved_Amount__c;
                w.totalReleased = q.Amount_Released__c;
                w.totalSpent = q.Spent_Amount__c;
                w.unspentAmount = q.Unspent_Amount__c;
                // Old date rule: w.isCurrent = q.Period_End_Date__c == null || q.Period_End_Date__c >= today;
                w.isCurrent = q.Status__c == 'Active';
                w.reportStatus = q.Report_Status__c;
                w.reportStage = q.Report_Stage__c;
                w.reportSubmittedOn = q.Report_Submitted_On__c;
                w.financeComments = q.Finance_Comments__c;
                w.reportDecisionDate = q.Report_Decision_Date__c;
                w.reportDecisionById = q.Report_Decision_By__c;
                w.reportDecisionBy = q.Report_Decision_By__r.Name;
                // Active / De-Active (Quarter Status)
                w.status = q.Status__c;
                // The quarter's Yearly Installment (parent record, same query).
                w.yearlyInstallmentId = q.Yearly_Installment__c;
                if (q.Yearly_Installment__r != null) {
                    w.yearNumber = q.Yearly_Installment__r.Year_Number__c;
                    w.yearlyInstallmentStartDate = q.Yearly_Installment__r.Yearly_Installment_Start_Date__c;
                    w.yearlyInstallmentEndDate = q.Yearly_Installment__r.Yearly_Installment_End_Date__c;
                    w.yearlyActiveStatus = q.Yearly_Installment__r.Active_Status__c == true;
                    w.baseInstallmentAmount = q.Yearly_Installment__r.Base_Installment_Amount__c;
                    w.additionalAmountTotal = q.Yearly_Installment__r.Additional_Amount_Total__c;
                    w.yearAmountApproved = q.Yearly_Installment__r.Amount_Approved__c;
                }
                // Expenses can be added or changed until the report is submitted (again after it is returned).
                w.canEdit = !QuarterReportService.isLocked(q.Report_Status__c) && QuarterReportService.isWindowOpen(q);
                // Funds available this quarter = what was left from earlier quarters + released in this one.
                Decimal released = q.Amount_Released__c == null ? 0 : q.Amount_Released__c;
                Decimal spent = q.Spent_Amount__c == null ? 0 : q.Spent_Amount__c;
                // Old (carry-forward of the earlier quarters' leftover):
                // w.openingBalance = cumulativeReleased - cumulativeSpent;
                // w.availableFunds = w.openingBalance + released;
                // w.balance = w.availableFunds - spent;
                // No carry-forward: each quarter stands on its own. openingBalance stays in the response (always 0) so callers keep working.
                w.openingBalance = 0;
                w.availableFunds = released;
                w.balance = w.availableFunds - spent;
                cumulativeReleased += released;
                cumulativeSpent += spent;
                response.quarters.add(w);
                // Ascending order: the last started quarter wins unless a current one is found first.
                if (w.isCurrent && response.defaultQuarterId == null) {
                    response.defaultQuarterId = q.Id;
                }
            }
            if (response.defaultQuarterId == null && !response.quarters.isEmpty()) {
                response.defaultQuarterId = response.quarters[response.quarters.size() - 1].id;
            }
            response.success = true;
            response.message = response.quarters.isEmpty() ? 'No started quarters found for this proposal.' : 'OK';
        } catch (Exception e) {
            response.success = false;
            response.message = e.getMessage();
            RestContext.response.statusCode = 500;
        }
        return response;
    }

    @HttpPost
    global static SaveResponse saveExpense() {
        SaveResponse response = new SaveResponse();
        Savepoint sp = Database.setSavepoint();
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
                RestContext.request.requestBody.toString()
            );
            String proposalId = (String) body.get('proposalId');
            String quarterId = (String) body.get('quarterId');
            Map<String, Object> fields = body.get('expense') == null
                ? new Map<String, Object>()
                : (Map<String, Object>) body.get('expense');

            if (String.isBlank(proposalId)) {
                return failSave(response, 400, 'proposalId is required.');
            }
            if (String.isBlank(quarterId)) {
                return failSave(response, 400, 'quarterId is required.');
            }

            Expense__c expense = new Expense__c();
            Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.Expense__c.fields.getMap();
            for (String apiName : fields.keySet()) {
                Schema.SObjectField field = fieldMap.get(apiName);
                if (field == null) {
                    return failSave(response, 400, 'Unknown Expense__c field: ' + apiName);
                }
                expense.put(apiName, coerce(field.getDescribe(), fields.get(apiName)));
            }
            // Proposal and Quarter come from the request, never from the expense fields.
            expense.Proposal__c = proposalId;
            expense.Quarter__c = quarterId;

            insert expense;

            response.success = true;
            response.message = 'Expense created.';
            response.expenseId = expense.Id;
            response.quarterId = quarterId;
        } catch (DmlException e) {
            Database.rollback(sp);
            return failSave(response, 400, e.getDmlMessage(0));
        } catch (Exception e) {
            Database.rollback(sp);
            return failSave(response, 500, e.getMessage());
        }
        return response;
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

    private static QuarterListResponse failList(QuarterListResponse response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    private static SaveResponse failSave(SaveResponse response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    // Converts a JSON value to the type the target field expects.
    private static Object coerce(Schema.DescribeFieldResult describe, Object value) {
        if (value == null) {
            return null;
        }
        Schema.DisplayType type = describe.getType();
        if (type == Schema.DisplayType.DATE) {
            return Date.valueOf(String.valueOf(value));
        }
        if (type == Schema.DisplayType.DATETIME) {
            return (Datetime) JSON.deserialize('"' + String.valueOf(value) + '"', Datetime.class);
        }
        if (type == Schema.DisplayType.CURRENCY || type == Schema.DisplayType.DOUBLE
            || type == Schema.DisplayType.PERCENT || type == Schema.DisplayType.INTEGER) {
            return Decimal.valueOf(String.valueOf(value));
        }
        if (type == Schema.DisplayType.BOOLEAN) {
            return Boolean.valueOf(String.valueOf(value));
        }
        return String.valueOf(value);
    }

    global class QuarterListResponse {
        global Boolean success;
        global String message;
        global Id defaultQuarterId;
        global List<QuarterWrapper> quarters;
    }

    global class QuarterWrapper {
        global Id id;
        global String label;
        global String fyQuarter;
        global String financialYear;
        global Date periodStartDate;
        global Date periodEndDate;
        global Decimal approvedAmount;
        global Decimal totalReleased;
        global Decimal totalSpent;
        global Decimal unspentAmount;
        global Boolean isCurrent;
        global String reportStatus;
        global String reportStage;
        global Datetime reportSubmittedOn;
        global String financeComments;
        // when and by whom the Finance Manager approved / returned the report
        global Datetime reportDecisionDate;
        global Id reportDecisionById;
        global String reportDecisionBy;
        // the quarter's Status: Active or De-Active
        global String status;
        global Boolean canEdit;
        // Yearly Installment of the quarter
        global Id yearlyInstallmentId;
        global Decimal yearNumber;
        global Date yearlyInstallmentStartDate;
        global Date yearlyInstallmentEndDate;
        // Active Status of the year (the Active year is the one payments are allowed for)
        global Boolean yearlyActiveStatus;
        // the year's share of the Installment Base Amount
        global Decimal baseInstallmentAmount;
        // the year's Equipment + Travel to Meeting + WOHI Allowance amounts
        global Decimal additionalAmountTotal;
        // Amount Approved For This Year (base + additional)
        global Decimal yearAmountApproved;
        global Decimal openingBalance;
        global Decimal availableFunds;
        global Decimal balance;
    }

    global class SaveResponse {
        global Boolean success;
        global String message;
        global Id expenseId;
        global Id quarterId;
    }
}