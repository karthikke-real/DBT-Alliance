/**
 * List behind the Finance "Installments" tab (proposalInstallmentsTab LWC): every proposal whose status is Award,
 * with its approved amount and a payment summary rolled up from its installments (the schedule created by
 * ProposalInstallmentHandler and the paid / in-process roll-ups on Installment__c).
 *
 * Runs without sharing on purpose: Finance is not part of the Grants team, so the list must not depend on the
 * proposal sharing the dashboard relies on (the Finance permissions are to be set up properly later).
 * Installments are children of a Quarter (Installment__c.Quarter__c is the master-detail parent), so the proposal is
 * reached through Proposal__c (it used to be Yearly_Installment__r.Proposal__c).
 * Read-only - payments themselves are recorded from the popup (ProposalInstallmentsController.makePayment).
 */
public without sharing class FinanceInstallmentsController {

    private static final String STATUS_AWARD = 'Award';
    private static final String NO_SCHEDULE = 'No schedule yet';
    private static final String GRANT_UNDER_FM = 'Under Finance Manager';
    private static final String GRANT_FM_APPROVED = 'Finance Manager Approved';
    private static final String GRANT_RE_EVALUATE = 'Re-Evaluate';
    private static final String STATUS_REVIEWED_BY_FM = 'Reviewed by Finance Manager';
    private static final String STATUS_REVIEWED_BY_FO = 'Reviewed by Financial Officer';
    private static final String STATUS_DRAFT = 'Draft';
    private static final String STATUS_RE_EVALUATE = 'Re-Evaluate';
    // safety cap for one list load
    private static final Integer MAX_PROPOSALS = 2000;

    public class ProposalRow {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public String applicantName;
        // the coordinator's Contact, opened in a new tab from the applicant name
        @AuraEnabled public Id applicantContactId;
        @AuraEnabled public String schemeName;
        @AuraEnabled public String applicationStage;
        // Proposal's Grand Total Cost, shown as "Requested Amount"
        @AuraEnabled public Decimal requestedAmount = 0;
        // Proposal.Grant_Status__c: 'Under Finance Manager' proposals belong on the Under FM tab, the rest on Under FO
        @AuraEnabled public String grantStatus;
        // Under FM tab: 'Pending' (waiting for the Finance Manager), 'Approved' or 'Sent back' (the Finance Manager has
        // submitted) - null when the proposal has never reached the Finance Manager
        @AuraEnabled public String fmState;
        // Under FO tab: 'Pending' (the Financial Officer still has to review / submit), 'Submitted' (sent to the Finance Manager, or
        // already decided by them) or 'Sent back' (the Finance Manager returned it with Re-Evaluate)
        @AuraEnabled public String foState;
        @AuraEnabled public Decimal totalApprovedAmount = 0;
        @AuraEnabled public Boolean hasSchedule = false;
        @AuraEnabled public Integer installmentCount = 0;
        // sum of the installment amounts of the schedule
        @AuraEnabled public Decimal scheduledAmount = 0;
        @AuraEnabled public Decimal paidAmount = 0;
        @AuraEnabled public Decimal inProcessAmount = 0;
        // scheduled - paid
        @AuraEnabled public Decimal balanceAmount = 0;
        // earliest installment date that is not fully paid
        @AuraEnabled public Date nextDueDate;
        // Overdue / Paid / Partially Paid / In Progress / Not Paid / No schedule yet
        @AuraEnabled public String paymentStatus = NO_SCHEDULE;
    }

    @AuraEnabled
    public static List<ProposalRow> getAwardProposals() {
        List<ProposalRow> rows = new List<ProposalRow>();
        Map<Id, ProposalRow> rowById = new Map<Id, ProposalRow>();

        for (Proposal__c proposal : [
            SELECT Id, Proposal_Id__c, Application_Stages__c, Total_Approved_Amount__c, Grand_Total_Cost__c, Grant_Status__c,
                   Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Proposal_Status__c = :STATUS_AWARD
            ORDER BY Name DESC
            LIMIT :MAX_PROPOSALS
        ]) {
            ProposalRow row = new ProposalRow();
            row.proposalId = proposal.Id;
            row.proposalNumber = proposal.Proposal_Id__c;
            row.applicationStage = proposal.Application_Stages__c;
            row.totalApprovedAmount = proposal.Total_Approved_Amount__c == null ? 0 : proposal.Total_Approved_Amount__c;
            row.requestedAmount = proposal.Grand_Total_Cost__c == null ? 0 : proposal.Grand_Total_Cost__c;
            // A proposal that never got a Grant Status is still waiting for the Finance Officer, i.e. Pending (otherwise no Review button)
            row.grantStatus = String.isBlank(proposal.Grant_Status__c) ? 'Pending' : proposal.Grant_Status__c;
            if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
                row.schemeName = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
            }
            rows.add(row);
            rowById.put(proposal.Id, row);
        }
        if (rows.isEmpty()) {
            return rows;
        }
        Set<Id> proposalIds = rowById.keySet();

        // Finance Manager state, from the proposal's Grant Status only: Pending while it is with the Finance Manager (Under Finance
        // Manager), Sent back (Re-Evaluate) or Approved (Finance Manager Approved).
        // Old: Approved also when any yearly installment was 'Reviewed by Finance Manager' (a reviewedByFm set built from a query on
        // Yearly_Installments__c Status__c = STATUS_REVIEWED_BY_FM).
        for (ProposalRow row : rows) {
            if (row.grantStatus == GRANT_UNDER_FM) {
                row.fmState = 'Pending';
            } else if (row.grantStatus == GRANT_RE_EVALUATE) {
                row.fmState = 'Sent back';
            } else if (row.grantStatus == GRANT_FM_APPROVED) {
                row.fmState = 'Approved';
            }
        }

        // Financial Officer state: Sent back when the Finance Manager returned it; Submitted once nothing is left to review (no Draft /
        // Re-Evaluate installment) and at least one installment was reviewed, or the proposal is with / past the Finance Manager;
        // otherwise Pending (this includes a proposal with no schedule yet).
        Set<Id> hasOpenYear = new Set<Id>();
        Set<Id> hasReviewedYear = new Set<Id>();
        for (AggregateResult grouped : [
            SELECT Proposal__c pid, Status__c st FROM Yearly_Installments__c
            WHERE Proposal__c IN :proposalIds
            GROUP BY Proposal__c, Status__c
        ]) {
            Id pid = (Id) grouped.get('pid');
            String st = (String) grouped.get('st');
            if (String.isBlank(st) || st == STATUS_DRAFT || st == STATUS_RE_EVALUATE) {
                hasOpenYear.add(pid);
            } else if (st == STATUS_REVIEWED_BY_FO || st == STATUS_REVIEWED_BY_FM) {
                hasReviewedYear.add(pid);
            }
        }
        for (ProposalRow row : rows) {
            if (row.grantStatus == GRANT_RE_EVALUATE) {
                row.foState = 'Sent back';
            } else if (row.grantStatus == GRANT_UNDER_FM || row.grantStatus == GRANT_FM_APPROVED
                || (!hasOpenYear.contains(row.proposalId) && hasReviewedYear.contains(row.proposalId))) {
                row.foState = 'Submitted';
            } else {
                row.foState = 'Pending';
            }
        }

        // the coordinator applicant is "the" applicant
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__c, Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds AND Is_Coordinator__c = true AND Contact__c != null
            ORDER BY CreatedDate
        ]) {
            ProposalRow row = rowById.get(apa.Proposal__c);
            if (row.applicantName == null) {
                row.applicantName = apa.Contact__r.Name;
                row.applicantContactId = apa.Contact__c;
            }
        }

        // schedule totals per proposal (aggregates - a 5-year monthly schedule is 60 rows per proposal)
        for (AggregateResult total : [
            SELECT Proposal__c pid, COUNT(Id) n, SUM(Due_Amount__c) amount,
                   SUM(Amount_Released__c) paid, SUM(Amount_In_Process__c) inProcess
            FROM Yearly_Installments__c
            WHERE Proposal__c IN :proposalIds AND Due_Amount__c > 0
            GROUP BY Proposal__c
        ]) {
            ProposalRow row = rowById.get((Id) total.get('pid'));
            row.installmentCount = (Integer) total.get('n');
            row.hasSchedule = row.installmentCount > 0;
            row.scheduledAmount = toDecimal(total.get('amount'));
            row.paidAmount = toDecimal(total.get('paid'));
            row.inProcessAmount = toDecimal(total.get('inProcess'));
            row.balanceAmount = row.scheduledAmount - row.paidAmount;
        }

        Map<Id, Integer> overdueByProposal = countByProposal(proposalIds, 'Overdue');
        Map<Id, Integer> paidByProposal = countByProposal(proposalIds, 'Paid');

        // earliest installment that is not fully paid
        for (AggregateResult next : [
            SELECT Proposal__c pid, MIN(Yearly_Installment_Start_Date__c) nextDue
            FROM Yearly_Installments__c
            WHERE Proposal__c IN :proposalIds AND Due_Amount__c > 0 AND Payment_Status__c != 'Paid'
            GROUP BY Proposal__c
        ]) {
            rowById.get((Id) next.get('pid')).nextDueDate = (Date) next.get('nextDue');
        }

        for (ProposalRow row : rows) {
            if (!row.hasSchedule) {
                continue;
            }
            Integer overdue = overdueByProposal.containsKey(row.proposalId) ? overdueByProposal.get(row.proposalId) : 0;
            Integer fullyPaid = paidByProposal.containsKey(row.proposalId) ? paidByProposal.get(row.proposalId) : 0;
            if (overdue > 0) {
                row.paymentStatus = 'Overdue';
            } else if (fullyPaid == row.installmentCount) {
                row.paymentStatus = 'Paid';
            } else if (row.paidAmount > 0) {
                row.paymentStatus = 'Partially Paid';
            } else if (row.inProcessAmount > 0) {
                row.paymentStatus = 'In Progress';
            } else {
                row.paymentStatus = 'Not Paid';
            }
        }
        return rows;
    }

    // Under FO > Payments sub-tab: one row per Award proposal that has at least one payment, with the payment counts / amounts by state.
    public class FoPaymentRow {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public String applicantName;
        @AuraEnabled public Id applicantContactId;
        @AuraEnabled public String schemeName;
        @AuraEnabled public String applicationStage;
        @AuraEnabled public Decimal requestedAmount = 0;
        @AuraEnabled public Decimal totalApprovedAmount = 0;
        @AuraEnabled public String grantStatus;
        @AuraEnabled public Integer paymentCount = 0;
        // payments with Status 'Pending' (not paid out yet) and their amount
        @AuraEnabled public Integer pendingCount = 0;
        @AuraEnabled public Decimal pendingAmount = 0;
        // payments the Finance Manager sent back (Approval Status 'Re-Evaluate'), waiting for the Financial Officer
        @AuraEnabled public Integer reEvaluateCount = 0;
        // payments with Status 'Success'
        @AuraEnabled public Decimal paidAmount = 0;
        // Status__c and Payment_Mode__c of the proposal's latest payment (by Payment Date)
        @AuraEnabled public String latestPaymentStatus;
        @AuraEnabled public String latestPaymentMode;
    }

    @AuraEnabled
    public static List<FoPaymentRow> getFoPaymentProposals() {
        List<FoPaymentRow> rows = new List<FoPaymentRow>();
        Map<Id, FoPaymentRow> rowById = new Map<Id, FoPaymentRow>();
        for (AggregateResult grouped : [
            SELECT Yearly_Installment__r.Proposal__c pid, Status__c st, Approval_Status__c ap, COUNT(Id) n, SUM(Amount__c) amount
            FROM Payments__c
            WHERE Yearly_Installment__r.Proposal__c != null AND Yearly_Installment__r.Proposal__r.Proposal_Status__c = :STATUS_AWARD
            GROUP BY Yearly_Installment__r.Proposal__c, Status__c, Approval_Status__c
        ]) {
            Id pid = (Id) grouped.get('pid');
            FoPaymentRow row = rowById.get(pid);
            if (row == null) {
                row = new FoPaymentRow();
                row.proposalId = pid;
                rowById.put(pid, row);
            }
            Integer n = (Integer) grouped.get('n');
            Decimal amount = toDecimal(grouped.get('amount'));
            String st = (String) grouped.get('st');
            String ap = (String) grouped.get('ap');
            row.paymentCount += n;
            if (st == 'Pending') {
                row.pendingCount += n;
                row.pendingAmount += amount;
            } else if (st == 'Success') {
                row.paidAmount += amount;
            }
            if (ap == STATUS_RE_EVALUATE) {
                row.reEvaluateCount += n;
            }
        }
        if (rowById.isEmpty()) {
            return rows;
        }
        for (Proposal__c proposal : [
            SELECT Id, Proposal_Id__c, Application_Stages__c, Total_Approved_Amount__c, Grand_Total_Cost__c, Grant_Status__c,
                   Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id IN :rowById.keySet()
            ORDER BY Name DESC
            LIMIT :MAX_PROPOSALS
        ]) {
            FoPaymentRow row = rowById.get(proposal.Id);
            row.proposalNumber = proposal.Proposal_Id__c;
            row.applicationStage = proposal.Application_Stages__c;
            row.requestedAmount = proposal.Grand_Total_Cost__c == null ? 0 : proposal.Grand_Total_Cost__c;
            row.totalApprovedAmount = proposal.Total_Approved_Amount__c == null ? 0 : proposal.Total_Approved_Amount__c;
            // A proposal that never got a Grant Status is still waiting for the Finance Officer, i.e. Pending (otherwise no Review button)
            row.grantStatus = String.isBlank(proposal.Grant_Status__c) ? 'Pending' : proposal.Grant_Status__c;
            if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
                row.schemeName = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
            }
            rows.add(row);
        }
        // the latest payment of each proposal gives its Payment Status and Payment Mode (newest first, the first one seen wins)
        Set<Id> latestSeen = new Set<Id>();
        for (Payments__c payment : [
            SELECT Yearly_Installment__r.Proposal__c, Status__c, Payment_Mode__c
            FROM Payments__c
            WHERE Yearly_Installment__r.Proposal__c IN :rowById.keySet()
            ORDER BY Payment_Date__c DESC NULLS LAST, CreatedDate DESC
        ]) {
            Id pid = payment.Yearly_Installment__r.Proposal__c;
            if (latestSeen.add(pid)) {
                rowById.get(pid).latestPaymentStatus = payment.Status__c;
                rowById.get(pid).latestPaymentMode = payment.Payment_Mode__c;
            }
        }
        // the coordinator / Team Lead PI is "the" applicant
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__c, Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :rowById.keySet() AND (Is_Coordinator__c = true OR PI_Role__c = 'Team Lead PI') AND Contact__c != null
            ORDER BY CreatedDate
        ]) {
            FoPaymentRow row = rowById.get(apa.Proposal__c);
            if (row.applicantName == null) {
                row.applicantName = apa.Contact__r.Name;
                row.applicantContactId = apa.Contact__c;
            }
        }
        return rows;
    }

    // number of installments of each proposal whose Payment Status (formula) equals the given value
    private static Map<Id, Integer> countByProposal(Set<Id> proposalIds, String paymentStatus) {
        Map<Id, Integer> counts = new Map<Id, Integer>();
        for (AggregateResult result : [
            SELECT Proposal__c pid, COUNT(Id) n
            FROM Yearly_Installments__c
            WHERE Proposal__c IN :proposalIds AND Due_Amount__c > 0 AND Payment_Status__c = :paymentStatus
            GROUP BY Proposal__c
        ]) {
            counts.put((Id) result.get('pid'), (Integer) result.get('n'));
        }
        return counts;
    }

    private static Decimal toDecimal(Object value) {
        return value == null ? 0 : (Decimal) value;
    }
}