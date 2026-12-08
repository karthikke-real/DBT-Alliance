/**
 * Data behind the Finance "Expenses" popup (proposalExpenses LWC, opened from the Installments tab): the expense
 * records (Expense__c, the GSR rows the applicant reports) of ONE quarter of a proposal, read-only.
 *
 *   getQuarters(proposalId) - the proposal's quarters that are inside the grant and already started (the same rule
 *                             as GsrQuarterAPI), oldest first, with each quarter's summary figures. defaultQuarterId
 *                             is the quarter that contains today (the first one that has not ended yet), else the
 *                             latest started one.
 *   getExpenses(quarterId)  - the quarter's expense rows and their total.
 *
 * Runs without sharing like the other Finance screens (Finance is not on the Grants team's sharing).
 */
public without sharing class ProposalExpensesController {

    public class QuarterOption {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        // e.g. Q3 2026-27 (01 Oct 2026 to 31 Dec 2026)
        @AuraEnabled public String label;
        @AuraEnabled public Boolean isCurrent;
        @AuraEnabled public Decimal scheduledAmount = 0;
        @AuraEnabled public Decimal releasedAmount = 0;
        @AuraEnabled public Decimal spentAmount = 0;
        @AuraEnabled public Decimal unspentAmount = 0;
        @AuraEnabled public String reportStatus;
        @AuraEnabled public String reportStage;
    }

    public class QuarterList {
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public Id defaultQuarterId;
        @AuraEnabled public List<QuarterOption> quarters = new List<QuarterOption>();
    }

    public class ExpenseRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String budgetHead;
        @AuraEnabled public String category;
        @AuraEnabled public Date expenseDate;
        @AuraEnabled public Decimal amount = 0;
        @AuraEnabled public String vendorName;
        @AuraEnabled public String invoiceNumber;
        @AuraEnabled public Date invoiceDate;
        @AuraEnabled public String paymentMode;
        @AuraEnabled public String paidBy;
    }

    public class ExpenseList {
        @AuraEnabled public List<ExpenseRow> rows = new List<ExpenseRow>();
        @AuraEnabled public Decimal totalAmount = 0;
    }

    @AuraEnabled
    public static QuarterList getQuarters(Id proposalId) {
        QuarterList result = new QuarterList();
        if (proposalId == null) {
            return result;
        }
        for (Proposal__c proposal : [SELECT Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
            result.proposalNumber = proposal.Proposal_Id__c;
        }
        Date today = Date.today();
        for (Quarter__c q : [
            SELECT Id, Name, FY_Quarter__c, Financial_Year__c, Quarter_Number__c, Period_Start_Date__c, Period_End_Date__c,
                   Scheduled_Release_Amount__c, Amount_Released__c, Spent_Amount__c, Unspent_Amount__c,
                   Report_Status__c, Report_Stage__c, Status__c
            FROM Quarter__c
            WHERE Proposal__c = :proposalId AND Period_Start_Date__c <= :today AND In_Grant_Period__c = true
            ORDER BY Period_Start_Date__c ASC
        ]) {
            QuarterOption option = new QuarterOption();
            option.id = q.Id;
            option.name = q.Name;
            option.label = label(q);
            // Old date rule: option.isCurrent = q.Period_End_Date__c == null || q.Period_End_Date__c >= today;
            option.isCurrent = q.Status__c == 'Active';
            option.scheduledAmount = q.Scheduled_Release_Amount__c == null ? 0 : q.Scheduled_Release_Amount__c;
            option.releasedAmount = q.Amount_Released__c == null ? 0 : q.Amount_Released__c;
            option.spentAmount = q.Spent_Amount__c == null ? 0 : q.Spent_Amount__c;
            option.unspentAmount = q.Unspent_Amount__c == null ? 0 : q.Unspent_Amount__c;
            option.reportStatus = q.Report_Status__c;
            option.reportStage = q.Report_Stage__c;
            result.quarters.add(option);
            // Ascending order: the first quarter that has not ended yet is the current one.
            if (option.isCurrent && result.defaultQuarterId == null) {
                result.defaultQuarterId = q.Id;
            }
        }
        if (result.defaultQuarterId == null && !result.quarters.isEmpty()) {
            result.defaultQuarterId = result.quarters[result.quarters.size() - 1].id;
        }
        return result;
    }

    @AuraEnabled
    public static ExpenseList getExpenses(Id quarterId) {
        ExpenseList result = new ExpenseList();
        if (quarterId == null) {
            return result;
        }
        for (Expense__c expense : [
            SELECT Id, Name, Budget_Head__c, Expense_Category__c, Expense_Date__c, Amount_INR__c, Vendor_Name__c,
                   Invoice_Number__c, Invoice_Date__c, Payment_Mode__c, Paid_By__c
            FROM Expense__c
            WHERE Quarter__c = :quarterId
            ORDER BY Expense_Date__c DESC NULLS LAST, CreatedDate DESC
            LIMIT 2000
        ]) {
            ExpenseRow row = new ExpenseRow();
            row.id = expense.Id;
            row.name = expense.Name;
            row.budgetHead = expense.Budget_Head__c;
            row.category = expense.Expense_Category__c;
            row.expenseDate = expense.Expense_Date__c;
            row.amount = expense.Amount_INR__c == null ? 0 : expense.Amount_INR__c;
            row.vendorName = expense.Vendor_Name__c;
            row.invoiceNumber = expense.Invoice_Number__c;
            row.invoiceDate = expense.Invoice_Date__c;
            row.paymentMode = expense.Payment_Mode__c;
            row.paidBy = expense.Paid_By__c;
            result.rows.add(row);
            result.totalAmount += row.amount;
        }
        return result;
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
}