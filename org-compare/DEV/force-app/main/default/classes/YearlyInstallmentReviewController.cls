/**
 * Data + save for the "yearlyInstallmentReview" LWC: ALL the Yearly_Installments__c records of a Proposal. The Draft ones (and the
 * ones the Finance Manager sent back as 'Re-Evaluate') are editable; every other status is shown disabled. Editable rows are in a table (Revised Amount and Status). The screen only
 * offers "Draft" and "Approved"; Submit is allowed once every record is Approved, and Apex saves that as
 * 'Reviewed by Financial Officer'.
 */
public with sharing class YearlyInstallmentReviewController {

    private static final String DRAFT = 'Draft';
    private static final String RE_EVALUATE = 'Re-Evaluate';
    private static final String REVIEWED = 'Reviewed by Financial Officer';
    // what the Financial Officer sees / sends in place of REVIEWED
    private static final String CHOICE_APPROVED = 'Approved';

    public class Row {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String nameFormula;
        @AuraEnabled public Decimal yearNumber;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Decimal amountApproved;
        // the saved Revised Amount, or the Approved Amount when no revision has been entered yet
        @AuraEnabled public Decimal revisedAmount;
        // 'Draft' on the screen (a Re-Evaluate record is shown as Draft again)
        @AuraEnabled public String status;
        // why the Finance Manager sent the record back, if it was
        @AuraEnabled public String reevaluateReason;
        // every yearly installment is listed; only Draft / Re-Evaluate ones can be changed, the rest are shown disabled
        @AuraEnabled public Boolean editable;
        // the real Status__c of the record (shown on a disabled row)
        @AuraEnabled public String savedStatus;
    }

    public class Result {
        // Proposal_Id__c, shown in the popup's header
        @AuraEnabled public String proposalNumber;
        // Proposal__c.Total_Approved_Amount__c, shown as the Total Approved in the table's totals row
        @AuraEnabled public Decimal totalApprovedAmount;
        @AuraEnabled public List<Row> rows = new List<Row>();
    }

    public class RowInput {
        @AuraEnabled public Id id;
        @AuraEnabled public Decimal revisedAmount;
        @AuraEnabled public String status;
    }

    @AuraEnabled
    public static Result getDraftInstallments(Id proposalId) {
        Result result = new Result();
        if (proposalId == null) {
            return result;
        }
        // Old filter (only the editable ones): WHERE Proposal__c = :proposalId AND Status__c IN (:DRAFT, :RE_EVALUATE)
        for (Proposal__c proposal : [SELECT Proposal_Id__c, Total_Approved_Amount__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
            result.proposalNumber = proposal.Proposal_Id__c;
            result.totalApprovedAmount = proposal.Total_Approved_Amount__c;
        }
        for (Yearly_Installments__c yearly : [
            SELECT Id, Name, Name__c, Year_Number__c, Amount_Approved__c, Revised_Amount__c, Status__c, Reason__c,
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
            row.amountApproved = yearly.Amount_Approved__c;
            row.revisedAmount = yearly.Revised_Amount__c != null ? yearly.Revised_Amount__c : yearly.Amount_Approved__c;
            row.editable = isEditable(yearly.Status__c);
            row.savedStatus = yearly.Status__c;
            row.status = row.editable ? DRAFT : yearly.Status__c;
            row.reevaluateReason = yearly.Status__c == RE_EVALUATE ? yearly.Reason__c : null;
            result.rows.add(row);
        }
        return result;
    }

    // The rows arrive as a JSON string (JSON.stringify of [{id, revisedAmount, status}]) and are parsed here, so the
    // values do not depend on how Aura maps an array of objects onto the RowInput class.
    // Old signature: saveInstallments(Id proposalId, List<RowInput> rows)
    @AuraEnabled
    public static void saveInstallments(Id proposalId, String rowsJson) {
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
        // Only Draft / Re-Evaluate records can be saved: a submitted or reviewed one is locked here as well as on the screen.
        Set<Id> rowIds = new Set<Id>();
        for (RowInput input : rows) {
            rowIds.add(input.id);
        }
        // Old query: SELECT Id, Name, Status__c FROM Yearly_Installments__c WHERE Id IN :rowIds AND Proposal__c = :proposalId
        Map<Id, Yearly_Installments__c> existingById = new Map<Id, Yearly_Installments__c>([
            SELECT Id, Name, Status__c, Amount_Approved__c FROM Yearly_Installments__c WHERE Id IN :rowIds AND Proposal__c = :proposalId
        ]);
        for (Yearly_Installments__c existing : existingById.values()) {
            if (!isEditable(existing.Status__c)) {
                throw fail(existing.Name + ' is "' + existing.Status__c + '" and can no longer be changed.');
            }
        }
        List<Yearly_Installments__c> updates = new List<Yearly_Installments__c>();
        for (RowInput input : rows) {
            if (input.revisedAmount != null && input.revisedAmount < 0) {
                throw fail('Revised Amount cannot be negative.');
            }
            // The Revised Amount of a year can not be more than its Amount Approved.
            Yearly_Installments__c current = existingById.get(input.id);
            if (current != null && input.revisedAmount != null && current.Amount_Approved__c != null
                && input.revisedAmount > current.Amount_Approved__c) {
                throw fail('Revised Amount of ' + current.Name + ' cannot be greater than its Amount Approved.');
            }
            if (input.status != CHOICE_APPROVED) {
                throw fail('Every yearly installment must be Approved before submitting.');
            }
            updates.add(new Yearly_Installments__c(
                Id = input.id,
                Revised_Amount__c = input.revisedAmount,
                Status__c = REVIEWED
            ));
        }
        // all-or-nothing: the yearly installments and the proposal's Grant Status are saved together
        Savepoint sp = Database.setSavepoint();
        try {
            update updates;
            update new Proposal__c(Id = proposalId, Grant_Status__c = 'Under Finance Manager');
        } catch (DmlException e) {
            Database.rollback(sp);
            throw fail(e.getDmlMessage(0));
        }
    }

    private static Boolean isEditable(String status) {
        return status == DRAFT || status == RE_EVALUATE || String.isBlank(status);
    }

    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}