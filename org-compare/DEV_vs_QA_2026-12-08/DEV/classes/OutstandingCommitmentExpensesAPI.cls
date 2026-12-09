/*
 * OutstandingCommitmentExpensesAPI
 * -----------------------------------------------------------------------
 * GET /services/apexrest/OutstandingCommitmentExpenses/?proposalId=<Proposal__c Id>
 *
 * Returns the Proposal's Expense__c records with Commitment_Status__c = 'Outstanding Commitment' and Type__c = 'Applicant',
 * grouped Yearly Installment -> Quarter -> expenses, with totals (quarter, year, grand).
 *   - Years in year-number order, quarters in quarter-number order, expenses by Expense_Date__c.
 *   - The year of an expense is its Yearly_Installment__c, or (if blank) its Quarter's year.
 *   - Expenses with no quarter sit in a quarter group named 'Unassigned' (quarterId null);
 *     expenses with no year at all sit in a year group named 'Unassigned' (yearlyInstallmentId null).
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/OutstandingCommitmentExpenses/*')
global without sharing class OutstandingCommitmentExpensesAPI {

    private static final String COMMITMENT_STATUS = 'Outstanding Commitment';
    private static final String EXPENSE_TYPE = 'Applicant';
    private static final String UNASSIGNED = 'Unassigned';

    @HttpGet
    global static ExpensesResponse getExpenses() {
        ExpensesResponse response = new ExpensesResponse();
        response.years = new List<YearGroup>();

        String proposalId = RestContext.request.params.get('proposalId');
        if (String.isBlank(proposalId)) {
            return fail(response, 400, 'proposalId is required.');
        }
        Id proposalRecordId;
        try {
            proposalRecordId = (Id) proposalId;
        } catch (Exception e) {
            return fail(response, 400, 'proposalId is not a valid Id.');
        }
        if (proposalRecordId.getSobjectType() != Proposal__c.SObjectType) {
            return fail(response, 400, 'proposalId is not a Proposal__c Id.');
        }

        try {
            response.proposalId = proposalRecordId;
            response.totalAmount = 0;
            response.expenseCount = 0;

            Map<String, YearGroup> yearByKey = new Map<String, YearGroup>();
            Map<String, QuarterGroup> quarterByKey = new Map<String, QuarterGroup>();

            for (Expense__c expense : [
                SELECT Id, Name, Expense_Date__c, Amount_INR__c, Budget_Head__c, Type__c, Description__c,
                       Commitment_Status__c, Commitment_Amount__c, Commitment_Date__c, Commitment_Description__c,
                       Vendor_Name__c, Voucher_Number__c, Invoice_Number__c, Invoice_Date__c, Payment_Mode__c,
                       Paid_By__c, Document_Uploaded__c, Invoice_Link__c, Interest_Amount__c, Source_of_Interest__c,
                       Bank_Account_Instrument_Details__c,
                       Yearly_Installment__c, Yearly_Installment__r.Name, Yearly_Installment__r.Year_Number__c,
                       Yearly_Installment__r.Yearly_Installment_Start_Date__c, Yearly_Installment__r.Yearly_Installment_End_Date__c,
                       Quarter__c, Quarter__r.Name, Quarter__r.Quarter_Number__c, Quarter__r.FY_Quarter__c,
                       Quarter__r.Financial_Year__c, Quarter__r.Period_Start_Date__c, Quarter__r.Period_End_Date__c,
                       Quarter__r.Yearly_Installment__c, Quarter__r.Yearly_Installment__r.Name,
                       Quarter__r.Yearly_Installment__r.Year_Number__c,
                       Quarter__r.Yearly_Installment__r.Yearly_Installment_Start_Date__c,
                       Quarter__r.Yearly_Installment__r.Yearly_Installment_End_Date__c
                FROM Expense__c
                WHERE Commitment_Status__c = :COMMITMENT_STATUS
                  AND Type__c = :EXPENSE_TYPE
                  AND Proposal__c = :proposalRecordId
                ORDER BY Expense_Date__c ASC NULLS LAST, CreatedDate ASC
            ]) {
                Yearly_Installments__c year = expense.Yearly_Installment__r != null
                    ? expense.Yearly_Installment__r
                    : expense.Quarter__r?.Yearly_Installment__r;
                Id yearId = expense.Yearly_Installment__c != null
                    ? expense.Yearly_Installment__c
                    : expense.Quarter__r?.Yearly_Installment__c;

                String yearKey = String.valueOf(yearId);
                YearGroup yearGroup = yearByKey.get(yearKey);
                if (yearGroup == null) {
                    yearGroup = new YearGroup();
                    yearGroup.yearlyInstallmentId = yearId;
                    yearGroup.name = year == null ? UNASSIGNED : year.Name;
                    yearGroup.yearNumber = year == null ? null : year.Year_Number__c;
                    yearGroup.startDate = year == null ? null : year.Yearly_Installment_Start_Date__c;
                    yearGroup.endDate = year == null ? null : year.Yearly_Installment_End_Date__c;
                    yearGroup.totalAmount = 0;
                    yearGroup.quarters = new List<QuarterGroup>();
                    yearByKey.put(yearKey, yearGroup);
                    response.years.add(yearGroup);
                }

                String quarterKey = yearKey + '|' + String.valueOf(expense.Quarter__c);
                QuarterGroup quarterGroup = quarterByKey.get(quarterKey);
                if (quarterGroup == null) {
                    Quarter__c quarter = expense.Quarter__r;
                    quarterGroup = new QuarterGroup();
                    quarterGroup.quarterId = expense.Quarter__c;
                    quarterGroup.name = quarter == null ? UNASSIGNED : quarter.Name;
                    quarterGroup.quarterNumber = quarter == null ? null : quarter.Quarter_Number__c;
                    quarterGroup.fyQuarter = quarter == null ? null : quarter.FY_Quarter__c;
                    quarterGroup.financialYear = quarter == null ? null : quarter.Financial_Year__c;
                    quarterGroup.periodStartDate = quarter == null ? null : quarter.Period_Start_Date__c;
                    quarterGroup.periodEndDate = quarter == null ? null : quarter.Period_End_Date__c;
                    quarterGroup.totalAmount = 0;
                    quarterGroup.expenses = new List<ExpenseRow>();
                    quarterByKey.put(quarterKey, quarterGroup);
                    yearGroup.quarters.add(quarterGroup);
                }

                Decimal amount = expense.Amount_INR__c == null ? 0 : expense.Amount_INR__c;
                quarterGroup.expenses.add(toRow(expense));
                quarterGroup.totalAmount += amount;
                yearGroup.totalAmount += amount;
                response.totalAmount += amount;
                response.expenseCount++;
            }

            sortGroups(response.years);

            response.success = true;
            response.statusCode = 200;
            response.message = response.expenseCount == 0 ? 'No Outstanding Commitment expenses found for this proposal.' : 'OK';
        } catch (Exception e) {
            return fail(response, 500, e.getMessage());
        }
        return response;
    }

    private static ExpenseRow toRow(Expense__c expense) {
        ExpenseRow row = new ExpenseRow();
        row.id = expense.Id;
        row.name = expense.Name;
        row.expenseDate = expense.Expense_Date__c;
        row.amount = expense.Amount_INR__c;
        row.budgetHead = expense.Budget_Head__c;
        row.type = expense.Type__c;
        row.commitmentStatus = expense.Commitment_Status__c;
        row.commitmentAmount = expense.Commitment_Amount__c;
        row.commitmentDate = expense.Commitment_Date__c;
        row.commitmentDescription = expense.Commitment_Description__c;
        row.description = expense.Description__c;
        row.vendorName = expense.Vendor_Name__c;
        row.voucherNumber = expense.Voucher_Number__c;
        row.invoiceNumber = expense.Invoice_Number__c;
        row.invoiceDate = expense.Invoice_Date__c;
        row.paymentMode = expense.Payment_Mode__c;
        row.paidBy = expense.Paid_By__c;
        row.documentUploaded = expense.Document_Uploaded__c;
        row.invoiceLink = expense.Invoice_Link__c;
        row.interestAmount = expense.Interest_Amount__c;
        row.sourceOfInterest = expense.Source_of_Interest__c;
        row.bankAccountInstrumentDetails = expense.Bank_Account_Instrument_Details__c;
        return row;
    }

    // years by year number, quarters by quarter number; 'Unassigned' groups last
    private static void sortGroups(List<YearGroup> years) {
        List<YearGroup> assigned = new List<YearGroup>();
        YearGroup unassigned;
        for (YearGroup yearGroup : years) {
            if (yearGroup.yearlyInstallmentId == null) {
                unassigned = yearGroup;
            } else {
                assigned.add(yearGroup);
            }
        }
        // selection sort: group counts are tiny (a handful of years / quarters)
        for (Integer i = 0; i < assigned.size(); i++) {
            Integer min = i;
            for (Integer j = i + 1; j < assigned.size(); j++) {
                if (rank(assigned[j].yearNumber) < rank(assigned[min].yearNumber)) {
                    min = j;
                }
            }
            YearGroup swap = assigned[i];
            assigned[i] = assigned[min];
            assigned[min] = swap;
        }
        years.clear();
        years.addAll(assigned);
        if (unassigned != null) {
            years.add(unassigned);
        }
        for (YearGroup yearGroup : years) {
            sortQuarters(yearGroup.quarters);
        }
    }

    private static void sortQuarters(List<QuarterGroup> quarters) {
        List<QuarterGroup> assigned = new List<QuarterGroup>();
        QuarterGroup unassigned;
        for (QuarterGroup quarterGroup : quarters) {
            if (quarterGroup.quarterId == null) {
                unassigned = quarterGroup;
            } else {
                assigned.add(quarterGroup);
            }
        }
        for (Integer i = 0; i < assigned.size(); i++) {
            Integer min = i;
            for (Integer j = i + 1; j < assigned.size(); j++) {
                if (rank(assigned[j].quarterNumber) < rank(assigned[min].quarterNumber)) {
                    min = j;
                }
            }
            QuarterGroup swap = assigned[i];
            assigned[i] = assigned[min];
            assigned[min] = swap;
        }
        quarters.clear();
        quarters.addAll(assigned);
        if (unassigned != null) {
            quarters.add(unassigned);
        }
    }

    private static Decimal rank(Decimal value) {
        return value == null ? 999999 : value;
    }

    private static ExpensesResponse fail(ExpensesResponse response, Integer statusCode, String message) {
        response.success = false;
        response.statusCode = statusCode;
        response.message = message;
        RestContext.response.statusCode = statusCode;
        return response;
    }

    global class ExpensesResponse {
        global Boolean success;
        global Integer statusCode;
        global String message;
        global Id proposalId;
        global Decimal totalAmount;
        global Integer expenseCount;
        global List<YearGroup> years;
    }

    global class YearGroup {
        global Id yearlyInstallmentId;
        global String name;
        global Decimal yearNumber;
        global Date startDate;
        global Date endDate;
        global Decimal totalAmount;
        global List<QuarterGroup> quarters;
    }

    global class QuarterGroup {
        global Id quarterId;
        global String name;
        global Decimal quarterNumber;
        global String fyQuarter;
        global String financialYear;
        global Date periodStartDate;
        global Date periodEndDate;
        global Decimal totalAmount;
        global List<ExpenseRow> expenses;
    }

    global class ExpenseRow {
        global Id id;
        global String name;
        global Date expenseDate;
        global Decimal amount;
        global String budgetHead;
        global String type;
        global String commitmentStatus;
        global Decimal commitmentAmount;
        global Date commitmentDate;
        global String commitmentDescription;
        global String description;
        global String vendorName;
        global String voucherNumber;
        global String invoiceNumber;
        global Date invoiceDate;
        global String paymentMode;
        global String paidBy;
        global Boolean documentUploaded;
        global String invoiceLink;
        global Decimal interestAmount;
        global String sourceOfInterest;
        global String bankAccountInstrumentDetails;
    }
}