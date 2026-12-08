/**
 * Data + submit for the Finance View > Under FM > "Payments" sub-tab (proposalInstallmentsTab LWC) and its "FM Review" popup
 * (financeManagerPaymentReview LWC). Same idea as the Yearly Installments review (FinanceMgrInstallmentReviewController), but on Payments__c:
 *  - the list shows the proposals that have at least one payment with Approval_Status__c = 'Reviewed by Financial Officer' and Status__c = 'Pending';
 *  - the popup lists ALL the payments of a proposal; only the ones waiting for the Finance Manager (that same Approval Status + Pending)
 *    can be decided, the others are shown locked;
 *  - "Approved"    -> Approval_Status__c = 'Reviewed by Finance Manager';
 *    "Re-Evaluate" -> Approval_Status__c = 'Re-Evaluate'.
 * The payment's Status__c is not changed here.
 *
 * Runs without sharing on purpose, like FinanceInstallmentsController (the Finance list must not depend on the proposal sharing).
 */
public without sharing class FinancePaymentReviewController {

    private static final String FO_REVIEWED = 'Reviewed by Financial Officer';
    private static final String FM_REVIEWED = 'Reviewed by Finance Manager';
    private static final String RE_EVALUATE = 'Re-Evaluate';
    private static final String STATUS_PENDING = 'Pending';
    // what the Finance Manager sees / sends
    private static final String CHOICE_APPROVED = 'Approved';
    private static final String CHOICE_RE_EVALUATE = 'Re-Evaluate';
    // safety cap for one list load
    private static final Integer MAX_PROPOSALS = 2000;

    public class ProposalRow {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public String applicantName;
        @AuraEnabled public Id applicantContactId;
        @AuraEnabled public String schemeName;
        @AuraEnabled public String applicationStage;
        @AuraEnabled public Decimal requestedAmount = 0;
        @AuraEnabled public Decimal totalApprovedAmount = 0;
        // payments waiting for the Finance Manager
        @AuraEnabled public Integer pendingCount = 0;
        @AuraEnabled public Decimal pendingAmount = 0;
    }

    public class Row {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        // Yearly_Installments__c.Name__c (e.g. "YI- 2028-2029"); falls back to the record Name
        @AuraEnabled public String yearlyInstallmentName;
        // Yearly_Installments__c.Yearly_Installment_Start_Date__c / Yearly_Installment_End_Date__c
        // Old: Quarter__c.Period_Start_Date__c / Period_End_Date__c (the quarter's dates)
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Decimal amount;
        // the Revised Amount of that yearly installment: the total this payment is made from
        @AuraEnabled public Decimal revisedAmount;
        @AuraEnabled public String paymentStatus;
        @AuraEnabled public String approvalStatus;
        // only a Pending payment reviewed by the Financial Officer can be decided
        @AuraEnabled public Boolean editable;
    }

    // One yearly installment that has payments waiting for the Finance Manager: how much it is, what was paid out of it so far.
    public class YearSummary {
        @AuraEnabled public Id id;
        @AuraEnabled public String yearlyInstallmentName;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        // Revised Amount of the year (else its Head Wise amount, else its Amount Approved)
        @AuraEnabled public Decimal revisedAmount = 0;
        // payments already made for the year (Success)
        @AuraEnabled public Decimal paidAmount = 0;
        // payments in process (initiated, not yet Success)
        @AuraEnabled public Decimal inProcessAmount = 0;
        // the payments of this review that wait for the Finance Manager
        @AuraEnabled public Decimal pendingAmount = 0;
        @AuraEnabled public Integer pendingCount = 0;
        // revised - paid - in process: what is still free to pay for the year
        @AuraEnabled public Decimal balanceAmount = 0;
    }

    public class Result {
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public List<Row> rows = new List<Row>();
        // one entry per yearly installment of the rows above (the section at the top of the popup)
        @AuraEnabled public List<YearSummary> years = new List<YearSummary>();
    }

    public class RowInput {
        @AuraEnabled public Id id;
        // 'Approved' or 'Re-Evaluate'
        @AuraEnabled public String decision;
    }

    @AuraEnabled
    public static List<ProposalRow> getPendingProposals() {
        List<ProposalRow> rows = new List<ProposalRow>();
        Map<Id, ProposalRow> rowById = new Map<Id, ProposalRow>();
        Map<Id, Integer> countByProposal = new Map<Id, Integer>();
        Map<Id, Decimal> amountByProposal = new Map<Id, Decimal>();
        for (AggregateResult grouped : [
            SELECT Yearly_Installment__r.Proposal__c pid, COUNT(Id) n, SUM(Amount__c) amount
            FROM Payments__c
            WHERE Approval_Status__c = :FO_REVIEWED AND Status__c = :STATUS_PENDING AND Yearly_Installment__r.Proposal__c != null
            GROUP BY Yearly_Installment__r.Proposal__c
        ]) {
            Id pid = (Id) grouped.get('pid');
            countByProposal.put(pid, (Integer) grouped.get('n'));
            amountByProposal.put(pid, grouped.get('amount') == null ? 0 : (Decimal) grouped.get('amount'));
        }
        if (countByProposal.isEmpty()) {
            return rows;
        }
        Set<Id> proposalIds = countByProposal.keySet();
        for (Proposal__c proposal : [
            SELECT Id, Proposal_Id__c, Application_Stages__c, Total_Approved_Amount__c, Grand_Total_Cost__c,
                   Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id IN :proposalIds
            ORDER BY Name DESC
            LIMIT :MAX_PROPOSALS
        ]) {
            ProposalRow row = new ProposalRow();
            row.proposalId = proposal.Id;
            row.proposalNumber = proposal.Proposal_Id__c;
            row.applicationStage = proposal.Application_Stages__c;
            row.requestedAmount = proposal.Grand_Total_Cost__c == null ? 0 : proposal.Grand_Total_Cost__c;
            row.totalApprovedAmount = proposal.Total_Approved_Amount__c == null ? 0 : proposal.Total_Approved_Amount__c;
            if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
                row.schemeName = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
            }
            row.pendingCount = countByProposal.get(proposal.Id);
            row.pendingAmount = amountByProposal.get(proposal.Id);
            rows.add(row);
            rowById.put(proposal.Id, row);
        }
        // the coordinator / Team Lead PI is "the" applicant
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__c, Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :rowById.keySet() AND (Is_Coordinator__c = true OR PI_Role__c = 'Team Lead PI') AND Contact__c != null
            ORDER BY CreatedDate
        ]) {
            ProposalRow row = rowById.get(apa.Proposal__c);
            if (row.applicantName == null) {
                row.applicantName = apa.Contact__r.Name;
                row.applicantContactId = apa.Contact__c;
            }
        }
        return rows;
    }

    // Only the payments waiting for the Finance Manager (Approval Status 'Reviewed by Financial Officer' + Status 'Pending').
    // Old: every payment of the proposal was listed, the ones not waiting shown locked.
    @AuraEnabled
    public static Result getPayments(Id proposalId) {
        Result result = new Result();
        if (proposalId == null) {
            return result;
        }
        for (Proposal__c proposal : [SELECT Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
            result.proposalNumber = proposal.Proposal_Id__c;
        }
        Map<Id, YearSummary> summaryById = new Map<Id, YearSummary>();
        for (Payments__c payment : [
            SELECT Id, Name, Amount__c, Status__c, Approval_Status__c,
                   Yearly_Installment__c, Yearly_Installment__r.Name, Yearly_Installment__r.Name__c,
                   Yearly_Installment__r.Yearly_Installment_Start_Date__c, Yearly_Installment__r.Yearly_Installment_End_Date__c,
                   Yearly_Installment__r.Revised_Amount__c, Yearly_Installment__r.Head_Wise_Yearly_Installment_Amount__c,
                   Yearly_Installment__r.Amount_Approved__c, Yearly_Installment__r.Amount_Released__c,
                   Yearly_Installment__r.Amount_In_Process__c
            FROM Payments__c
            WHERE Yearly_Installment__r.Proposal__c = :proposalId
              AND Approval_Status__c = :FO_REVIEWED AND Status__c = :STATUS_PENDING
            ORDER BY Yearly_Installment__r.Year_Number__c, Payment_Date__c, Name
        ]) {
            Row row = new Row();
            row.id = payment.Id;
            row.name = payment.Name;
            row.yearlyInstallmentName = String.isBlank(payment.Yearly_Installment__r.Name__c) ? payment.Yearly_Installment__r.Name : payment.Yearly_Installment__r.Name__c;
            row.startDate = payment.Yearly_Installment__r.Yearly_Installment_Start_Date__c;
            row.endDate = payment.Yearly_Installment__r.Yearly_Installment_End_Date__c;
            row.amount = payment.Amount__c;
            Yearly_Installments__c year = payment.Yearly_Installment__r;
            // Revised Amount, else the Head Wise amount, else the Amount Approved (the same order the review screens use)
            Decimal revised = year.Revised_Amount__c != null ? year.Revised_Amount__c
                : (year.Head_Wise_Yearly_Installment_Amount__c != null ? year.Head_Wise_Yearly_Installment_Amount__c
                : (year.Amount_Approved__c == null ? 0 : year.Amount_Approved__c));
            row.revisedAmount = revised;
            row.paymentStatus = payment.Status__c;
            row.approvalStatus = payment.Approval_Status__c;
            row.editable = isWaitingForFm(payment);
            result.rows.add(row);

            YearSummary summary = summaryById.get(payment.Yearly_Installment__c);
            if (summary == null) {
                summary = new YearSummary();
                summary.id = payment.Yearly_Installment__c;
                summary.yearlyInstallmentName = row.yearlyInstallmentName;
                summary.startDate = row.startDate;
                summary.endDate = row.endDate;
                summary.revisedAmount = revised;
                summary.paidAmount = year.Amount_Released__c == null ? 0 : year.Amount_Released__c;
                summary.inProcessAmount = year.Amount_In_Process__c == null ? 0 : year.Amount_In_Process__c;
                summaryById.put(summary.id, summary);
                result.years.add(summary);
            }
            summary.pendingCount++;
            summary.pendingAmount += payment.Amount__c == null ? 0 : payment.Amount__c;
        }
        for (YearSummary summary : result.years) {
            summary.balanceAmount = summary.revisedAmount - summary.paidAmount - summary.inProcessAmount;
        }
        return result;
    }

    // The rows arrive as a JSON string (JSON.stringify of [{id, decision}]), like the yearly installments review.
    @AuraEnabled
    public static void submitPayments(Id proposalId, String rowsJson) {
        if (proposalId == null) {
            throw fail('Proposal is missing.');
        }
        List<RowInput> rows;
        try {
            rows = String.isBlank(rowsJson) ? null : (List<RowInput>) JSON.deserialize(rowsJson, List<RowInput>.class);
        } catch (Exception e) {
            throw fail('Could not read the submitted rows.');
        }
        if (rows == null || rows.isEmpty()) {
            throw fail('Nothing to submit.');
        }
        Set<Id> rowIds = new Set<Id>();
        for (RowInput input : rows) {
            rowIds.add(input.id);
        }
        // Only the payments of this proposal that are waiting for the Finance Manager can be decided: locked here as well as on the screen.
        Map<Id, Payments__c> existing = new Map<Id, Payments__c>([
            SELECT Id, Name, Status__c, Approval_Status__c
            FROM Payments__c
            WHERE Id IN :rowIds AND Yearly_Installment__r.Proposal__c = :proposalId
        ]);
        List<Payments__c> updates = new List<Payments__c>();
        for (RowInput input : rows) {
            Payments__c payment = existing.get(input.id);
            if (payment == null) {
                throw fail('A payment does not belong to this proposal.');
            }
            if (!isWaitingForFm(payment)) {
                throw fail(payment.Name + ' is not waiting for the Finance Manager.');
            }
            if (input.decision == CHOICE_APPROVED) {
                updates.add(new Payments__c(Id = payment.Id, Approval_Status__c = FM_REVIEWED));
            } else if (input.decision == CHOICE_RE_EVALUATE) {
                updates.add(new Payments__c(Id = payment.Id, Approval_Status__c = RE_EVALUATE));
            } else {
                throw fail('Choose Approved or Re-Evaluate for every payment.');
            }
        }
        try {
            update updates;
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    private static Boolean isWaitingForFm(Payments__c payment) {
        return payment.Approval_Status__c == FO_REVIEWED && payment.Status__c == STATUS_PENDING;
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}