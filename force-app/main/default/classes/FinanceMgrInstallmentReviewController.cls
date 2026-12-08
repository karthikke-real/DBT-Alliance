/**
 * Data + submit for the "financeManagerInstallmentReview" LWC: ALL the Yearly_Installments__c records of a Proposal; the ones the
 * Financial Officer has reviewed are decided here, every other status is shown disabled. For each reviewed record the Finance Manager picks, on the screen:
 *  - "Approved"    -> saved as Status__c 'Reviewed by Finance Manager';
 *  - "Re-Evaluate" -> saved as Status__c 'Re-Evaluate', with the reason in Reason__c (required).
 * When every record is Approved, the Proposal's Grant Status becomes 'Finance Manager Approved' and its Installment Approval
 * Status 'Approved'; when any record is Re-Evaluate the Grant Status becomes 'Re-Evaluate' and the Installment Approval Status
 * is left as it is.
 */
public with sharing class FinanceMgrInstallmentReviewController {

    private static final String PENDING = 'Reviewed by Financial Officer';
    private static final String REVIEWED = 'Reviewed by Finance Manager';
    private static final String RE_EVALUATE = 'Re-Evaluate';
    // what the Finance Manager sees / sends
    private static final String CHOICE_APPROVED = 'Approved';
    private static final String CHOICE_RE_EVALUATE = 'Re-Evaluate';
    private static final String GRANT_APPROVED = 'Finance Manager Approved';
    private static final String GRANT_RE_EVALUATE = 'Re-Evaluate';
    private static final String INSTALLMENT_APPROVED = 'Approved';

    public class Row {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String nameFormula;
        @AuraEnabled public Decimal yearNumber;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Decimal amountApproved;
        @AuraEnabled public Decimal revisedAmount;
        // every yearly installment is listed; only the ones the Financial Officer reviewed can be decided, the rest are disabled
        @AuraEnabled public Boolean editable;
        @AuraEnabled public String savedStatus;
        @AuraEnabled public String reason;
    }

    public class Result {
        // Proposal_Id__c, shown in the popup's header
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public List<Row> rows = new List<Row>();
    }

    public class RowInput {
        @AuraEnabled public Id id;
        // 'Approved' or 'Re-Evaluate'
        @AuraEnabled public String decision;
        @AuraEnabled public String reason;
    }

    @AuraEnabled
    public static Result getInstallments(Id proposalId) {
        Result result = new Result();
        if (proposalId == null) {
            return result;
        }
        // Old filter (only the pending ones): WHERE Proposal__c = :proposalId AND Status__c = :PENDING
        for (Proposal__c proposal : [SELECT Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
            result.proposalNumber = proposal.Proposal_Id__c;
        }
        for (Yearly_Installments__c yearly : [
            SELECT Id, Name, Name__c, Year_Number__c, Amount_Approved__c, Head_Wise_Yearly_Installment_Amount__c, Revised_Amount__c, Status__c, Reason__c,
                   Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c
            FROM Yearly_Installments__c
            WHERE Proposal__c = :proposalId
            ORDER BY Year_Number__c, Name
        ]) {
            Row row = new Row();
            row.id = yearly.Id;
            row.name = yearly.Name;
            row.nameFormula = yearly.Name__c;
            row.yearNumber = yearly.Year_Number__c;
            row.startDate = yearly.Yearly_Installment_Start_Date__c;
            row.endDate = yearly.Yearly_Installment_End_Date__c;
            // Old: row.amountApproved = yearly.Amount_Approved__c;
            // The "Amount Approved" shown is the Head Wise Yearly Installment Amount; a year without one (older records) falls back to
            // its Amount Approved.
            row.amountApproved = yearly.Head_Wise_Yearly_Installment_Amount__c != null
                ? yearly.Head_Wise_Yearly_Installment_Amount__c : yearly.Amount_Approved__c;
            row.revisedAmount = yearly.Revised_Amount__c != null ? yearly.Revised_Amount__c : row.amountApproved;
            row.editable = yearly.Status__c == PENDING;
            row.savedStatus = yearly.Status__c;
            row.reason = yearly.Status__c == RE_EVALUATE ? yearly.Reason__c : null;
            result.rows.add(row);
        }
        return result;
    }

    // The rows arrive as a JSON string (JSON.stringify of [{id, decision, reason}]) and are parsed here, so the values do
    // not depend on how Aura maps an array of objects onto the RowInput class.
    @AuraEnabled
    public static void submitInstallments(Id proposalId, String rowsJson) {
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
        // Only the records the Financial Officer reviewed can be decided: the others are locked here as well as on the screen.
        Set<Id> rowIds = new Set<Id>();
        for (RowInput input : rows) {
            rowIds.add(input.id);
        }
        for (Yearly_Installments__c existing : [SELECT Id, Name, Status__c FROM Yearly_Installments__c WHERE Id IN :rowIds AND Proposal__c = :proposalId]) {
            if (existing.Status__c != PENDING) {
                throw fail(existing.Name + ' is "' + existing.Status__c + '" and is not waiting for the Finance Manager.');
            }
        }
        List<Yearly_Installments__c> updates = new List<Yearly_Installments__c>();
        Boolean allApproved = true;
        for (RowInput input : rows) {
            Yearly_Installments__c yearly = new Yearly_Installments__c(Id = input.id);
            if (input.decision == CHOICE_APPROVED) {
                yearly.Status__c = REVIEWED;
            } else if (input.decision == CHOICE_RE_EVALUATE) {
                String reason = String.isBlank(input.reason) ? null : input.reason.trim();
                if (reason == null) {
                    throw fail('Enter the reason for Re-Evaluate.');
                }
                if (reason.length() > 255) {
                    throw fail('The reason can be at most 255 characters.');
                }
                yearly.Status__c = RE_EVALUATE;
                yearly.Reason__c = reason;
                allApproved = false;
            } else {
                throw fail('Choose Approved or Re-Evaluate for every yearly installment.');
            }
            updates.add(yearly);
        }
        // all-or-nothing: the yearly installments and the proposal's Grant Status are saved together. When every record is Approved the
        // Proposal's Installment Approval Status becomes Approved too; a Re-Evaluate leaves it as it is.
        Proposal__c proposal = new Proposal__c(Id = proposalId, Grant_Status__c = allApproved ? GRANT_APPROVED : GRANT_RE_EVALUATE);
        if (allApproved) {
            proposal.Installment_Approval_Status__c = INSTALLMENT_APPROVED;
        }
        Savepoint sp = Database.setSavepoint();
        try {
            update updates;
            update proposal;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw fail(e.getDmlMessage(0));
        }
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}