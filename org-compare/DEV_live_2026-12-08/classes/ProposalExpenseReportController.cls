/**
 * Data behind the Finance "Expense Report" popup (proposalExpenseReport LWC, opened from the Installments tab): ALL the
 * expense records (Expense__c, the GSR rows the applicant reports) of one proposal, grouped by quarter, read-only.
 *
 * A quarter is listed when its Status is Active, or when it has expense records (so nothing that was reported is ever
 * hidden). Old rule: in the grant period and already started. Oldest first; `isCurrent` marks the quarter that contains today.
 * Runs without sharing like the other Finance screens.
 */
public without sharing class ProposalExpenseReportController {

    public class ExpenseRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String budgetHead;
        @AuraEnabled public String category;
        @AuraEnabled public Date expenseDate;
        @AuraEnabled public Decimal amount = 0;
        @AuraEnabled public String vendorName;
        @AuraEnabled public String commitmentStatus;
        @AuraEnabled public String invoiceNumber;
        @AuraEnabled public Date invoiceDate;
        @AuraEnabled public String paymentMode;
        @AuraEnabled public String paidBy;
    }

    public class QuarterSection {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        // e.g. Q3 2026-27 (01 Oct 2026 to 31 Dec 2026)
        @AuraEnabled public String label;
        @AuraEnabled public Boolean isCurrent = false;
        // the yearly installment (grant year) the quarter belongs to, for the year-wise grouping on the screen
        @AuraEnabled public Id yearlyInstallmentId;
        @AuraEnabled public Decimal yearNumber;
        @AuraEnabled public String yearName;
        @AuraEnabled public Date yearStartDate;
        @AuraEnabled public Date yearEndDate;
        @AuraEnabled public Decimal releasedAmount = 0;
        @AuraEnabled public Decimal spentAmount = 0;
        @AuraEnabled public Decimal unspentAmount = 0;
        @AuraEnabled public String reportStatus;
        @AuraEnabled public String reportStage;
        @AuraEnabled public List<ExpenseRow> rows = new List<ExpenseRow>();
    }

    public class Report {
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public Decimal totalSpent = 0;
        @AuraEnabled public Decimal totalReleased = 0;
        @AuraEnabled public Integer expenseCount = 0;
        @AuraEnabled public List<QuarterSection> quarters = new List<QuarterSection>();
    }

    @AuraEnabled
    public static Report getReport(Id proposalId) {
        Report report = new Report();
        if (proposalId == null) {
            return report;
        }
        for (Proposal__c proposal : [SELECT Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
            report.proposalNumber = proposal.Proposal_Id__c;
        }
        Date today = Date.today();
        for (Quarter__c q : [
            SELECT Id, Name, FY_Quarter__c, Financial_Year__c, Quarter_Number__c, Period_Start_Date__c, Period_End_Date__c, In_Grant_Period__c, Status__c,
                   Yearly_Installment__c, Yearly_Installment__r.Name__c, Yearly_Installment__r.Year_Number__c,
                   Yearly_Installment__r.Yearly_Installment_Start_Date__c, Yearly_Installment__r.Yearly_Installment_End_Date__c,
                   Amount_Released__c, Spent_Amount__c, Unspent_Amount__c, Report_Status__c, Report_Stage__c,
                   (SELECT Id, Name, Budget_Head__c, Expense_Category__c, Expense_Date__c, Amount_INR__c, Vendor_Name__c,
                           Invoice_Number__c, Invoice_Date__c, Payment_Mode__c, Commitment_Status__c, Paid_By__c
                    FROM Expenses__r
                    ORDER BY Expense_Date__c ASC NULLS LAST, CreatedDate ASC)
            FROM Quarter__c
            WHERE Proposal__c = :proposalId
            // Old order: ORDER BY Period_Start_Date__c ASC. Now the grant sequence: year, then quarter within the year.
            ORDER BY Yearly_Installment__r.Year_Number__c ASC, Quarter_Number__c ASC
        ]) {
            // Active, or holding expenses (a semi-join cannot sit inside an OR).
            // Old rule: Boolean started = q.In_Grant_Period__c == true && q.Period_Start_Date__c != null && q.Period_Start_Date__c <= today;
            Boolean listed = q.Status__c == 'Active';
            if (!listed && q.Expenses__r.isEmpty()) {
                continue;
            }
            QuarterSection section = new QuarterSection();
            section.id = q.Id;
            section.name = q.Name;
            section.label = label(q);
            // Old date rule: q.Period_Start_Date__c <= today && (q.Period_End_Date__c == null || q.Period_End_Date__c >= today)
            section.isCurrent = q.Status__c == 'Active';
            section.yearlyInstallmentId = q.Yearly_Installment__c;
            if (q.Yearly_Installment__r != null) {
                section.yearNumber = q.Yearly_Installment__r.Year_Number__c;
                section.yearName = q.Yearly_Installment__r.Name__c;
                section.yearStartDate = q.Yearly_Installment__r.Yearly_Installment_Start_Date__c;
                section.yearEndDate = q.Yearly_Installment__r.Yearly_Installment_End_Date__c;
            }
            section.releasedAmount = nz(q.Amount_Released__c);
            section.spentAmount = nz(q.Spent_Amount__c);
            section.unspentAmount = nz(q.Unspent_Amount__c);
            section.reportStatus = q.Report_Status__c;
            section.reportStage = q.Report_Stage__c;
            for (Expense__c expense : q.Expenses__r) {
                ExpenseRow row = new ExpenseRow();
                row.id = expense.Id;
                row.name = expense.Name;
                row.budgetHead = expense.Budget_Head__c;
                row.category = expense.Expense_Category__c;
                row.expenseDate = expense.Expense_Date__c;
                row.amount = nz(expense.Amount_INR__c);
                row.vendorName = expense.Vendor_Name__c;
                row.commitmentStatus = expense.Commitment_Status__c;
                row.invoiceNumber = expense.Invoice_Number__c;
                row.invoiceDate = expense.Invoice_Date__c;
                row.paymentMode = expense.Payment_Mode__c;
                row.paidBy = expense.Paid_By__c;
                section.rows.add(row);
            }
            report.quarters.add(section);
            report.totalSpent += section.spentAmount;
            report.totalReleased += section.releasedAmount;
            report.expenseCount += section.rows.size();
        }
        return report;
    }

    // Approve or return the quarter's expense report (QuarterReportService does the Report Status, decision user / date and
    // comments). Approving the Active quarter also makes it De-Active and activates the next quarter of the proposal. One
    // transaction: if anything fails nothing is saved.
    @AuraEnabled
    public static void approveReport(Id quarterId, String comments) {
        decideReport(quarterId, comments, true);
    }

    // Returning needs a comment; the quarter's Status is not changed (the applicant corrects the same quarter).
    @AuraEnabled
    public static void returnReport(Id quarterId, String comments) {
        decideReport(quarterId, comments, false);
    }

    private static void decideReport(Id quarterId, String comments, Boolean approve) {
        Savepoint sp = Database.setSavepoint();
        try {
            if (approve) {
                QuarterReportService.approve(quarterId, comments);
                rotateActiveQuarter(quarterId);
            } else {
                QuarterReportService.returnForCorrection(quarterId, comments);
            }
        } catch (QuarterReportService.ReportException e) {
            Database.rollback(sp);
            throw fail(e.getMessage());
        } catch (DmlException e) {
            Database.rollback(sp);
            throw fail(e.getDmlMessage(0));
        }
        // The decision is saved: mail the applicant(s) of the proposal through SES (queueable). A mail problem never undoes the decision.
        try {
            System.enqueueJob(new EmailNotificationQueueable(
                approve ? 'EXPENSE_REPORT_APPROVED' : 'EXPENSE_REPORT_RETURNED',
                new List<Id>{ quarterId }
            ));
        } catch (Exception e) {
            System.debug('Expense report decision email not queued: ' + e.getMessage());
        }
    }

    // Only the Active quarter hands over: it becomes De-Active and the next quarter of the grant becomes Active. "Next" follows the
    // grant sequence (Year Number, then Quarter Number), with no dates involved: Y1 Q3, Y1 Q4, Y2 Q1, Y2 Q2 ... At the last
    // quarter of the grant nothing is activated.
    // The Active YEAR moves in the same step: when the next quarter belongs to another yearly installment (the approved quarter
    // was the last of its year), the approved quarter's year is switched off and the next quarter's year is switched on.
    // At the last quarter of the grant the last year stays Active (payments of the final year can still be made).
    private static void rotateActiveQuarter(Id quarterId) {
        Quarter__c approved = [SELECT Id, Proposal__c, Status__c, Yearly_Installment__c FROM Quarter__c WHERE Id = :quarterId LIMIT 1];
        if (approved.Status__c != 'Active') {
            return;
        }
        List<Quarter__c> updates = new List<Quarter__c>{ new Quarter__c(Id = approved.Id, Status__c = 'De-Active') };
        List<Yearly_Installments__c> yearUpdates = new List<Yearly_Installments__c>();
        Boolean seenApproved = false;
        Id nextYearId;
        for (Quarter__c q : [
            SELECT Id, Yearly_Installment__c FROM Quarter__c
            WHERE Proposal__c = :approved.Proposal__c AND In_Grant_Period__c = true
            ORDER BY Yearly_Installment__r.Year_Number__c ASC, Quarter_Number__c ASC
        ]) {
            if (seenApproved) {
                updates.add(new Quarter__c(Id = q.Id, Status__c = 'Active'));
                if (q.Yearly_Installment__c != approved.Yearly_Installment__c) {
                    // The year can close only when the Host report is Submitted (or Approved) in any quarter of the closing year.
                    // Otherwise the whole approval is rolled back (decideReport catches this) and the message is shown to the user.
                    if (!QuarterReportService.hostLockedInstallments(new Set<Id>{ approved.Yearly_Installment__c }).contains(approved.Yearly_Installment__c)) {
                        throw new QuarterReportService.ReportException('Host Institution\' Report is pending. Request them to submit it for this year before closing it and opening the next year.');
                    }
                    yearUpdates.add(new Yearly_Installments__c(Id = approved.Yearly_Installment__c, Active_Status__c = false));
                    // Old: yearUpdates.add(new Yearly_Installments__c(Id = q.Yearly_Installment__c, Active_Status__c = true));
                    // The next year is switched on below, after the loop (it also receives the carry-forward, which needs a query).
                    nextYearId = q.Yearly_Installment__c;
                }
                break;
            }
            seenApproved = q.Id == approved.Id;
        }
        if (nextYearId != null) {
            // The year that closes hands its Unspent Amount (the Unspent_Amount__c formula field, negative when overspent) to the
            // next year as "Carried Forward from Previous Year" (a snapshot, informational). The formula lives only on the field.
            // Old: queried Amount_Released__c, Spent_Amount__c, Carried_Forward_Amount__c and computed released + carry - spent here.
            Yearly_Installments__c closing = [
                SELECT Unspent_Amount__c, Interest_Amount__c
                FROM Yearly_Installments__c WHERE Id = :approved.Yearly_Installment__c LIMIT 1
            ];
            Decimal unspent = closing.Unspent_Amount__c == null ? 0 : closing.Unspent_Amount__c;
            // The closing year's Interest Amount (Host) becomes the next year's Previous Year's Interest Amount.
            // Old: Previous_Year_s_Interest_Amount__c = closing.Previous_Year_s_Interest_Amount__c (copied the closing year's same field)
            yearUpdates.add(new Yearly_Installments__c(
                Id = nextYearId,
                Active_Status__c = true,
                Carried_Forward_Amount__c = unspent,
                Previous_Year_s_Interest_Amount__c = closing.Interest_Amount__c
            ));
        }
        update updates;
        if (!yearUpdates.isEmpty()) {
            update yearUpdates;
        }
    }

    // Previous version (the Active year did not move):
    // // Only the Active quarter hands over: it becomes De-Active and the next quarter of the grant becomes Active. "Next" follows the
    // // grant sequence (Year Number, then Quarter Number), with no dates involved: Y1 Q3, Y1 Q4, Y2 Q1, Y2 Q2 ... At the last
    // // quarter of the grant nothing is activated.
    // private static void rotateActiveQuarter(Id quarterId) {
    //     Quarter__c approved = [SELECT Id, Proposal__c, Status__c FROM Quarter__c WHERE Id = :quarterId LIMIT 1];
    //     if (approved.Status__c != 'Active') {
    //         return;
    //     }
    //     List<Quarter__c> updates = new List<Quarter__c>{ new Quarter__c(Id = approved.Id, Status__c = 'De-Active') };
    //     Boolean seenApproved = false;
    //     for (Quarter__c q : [
    //         SELECT Id FROM Quarter__c
    //         WHERE Proposal__c = :approved.Proposal__c AND In_Grant_Period__c = true
    //         ORDER BY Yearly_Installment__r.Year_Number__c ASC, Quarter_Number__c ASC
    //     ]) {
    //         if (seenApproved) {
    //             updates.add(new Quarter__c(Id = q.Id, Status__c = 'Active'));
    //             break;
    //         }
    //         seenApproved = q.Id == approved.Id;
    //     }
    //     update updates;
    // }

    // Old version (next quarter by Period_Start_Date__c):
    // private static void rotateActiveQuarter(Id quarterId) {
    //     Quarter__c approved = [SELECT Id, Proposal__c, Status__c, Period_Start_Date__c FROM Quarter__c WHERE Id = :quarterId LIMIT 1];
    //     if (approved.Status__c != 'Active') {
    //         return;
    //     }
    //     List<Quarter__c> updates = new List<Quarter__c>{ new Quarter__c(Id = approved.Id, Status__c = 'De-Active') };
    //     for (Quarter__c next : [
    //         SELECT Id FROM Quarter__c
    //         WHERE Proposal__c = :approved.Proposal__c AND In_Grant_Period__c = true AND Period_Start_Date__c > :approved.Period_Start_Date__c
    //         ORDER BY Period_Start_Date__c ASC LIMIT 1
    //     ]) {
    //         updates.add(new Quarter__c(Id = next.Id, Status__c = 'Active'));
    //     }
    //     update updates;
    // }

    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }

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