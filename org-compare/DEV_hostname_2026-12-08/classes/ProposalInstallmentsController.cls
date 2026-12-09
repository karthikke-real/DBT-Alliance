/**
 * Data + payment entry for the Finance "Installments" popup (proposalInstallments LWC, opened from the Finance
 * Installments tab): every Yearly_Installments__c of a Proposal with what is due for the year (Revised Amount, else
 * Amount Approved), what has been paid / is in process / is left, and the year's Payments__c.
 * Payments are created directly under the Yearly Installment; the quarter they count in is tagged automatically
 * (the proposal's current quarter, see QuarterTotalsHandler.setPaymentParents).
 *
 * A year accepts payments only if it is the CURRENT year (its dates contain today, QuarterTotalsHandler.ENFORCE_CURRENT_YEAR_ONLY),
 * once it is approved by the Finance Manager (PAYABLE_YEAR_STATUSES), and payments can
 * not exceed what is left to pay (Success / Pending / In Progress payments count, a Failed payment reserves nothing).
 */
public with sharing class ProposalInstallmentsController {

    // Payment statuses that still reserve part of the year's amount (a Failed payment does not)
    private static final Set<String> COUNTED_STATUSES = new Set<String>{ 'Success', 'Pending', 'In Progress' };

    // Payments__c.Approval_Status__c set when the Financial Officer saves a payment (Under FO tab)
    private static final String FO_REVIEWED_APPROVAL = 'Reviewed by Financial Officer';
    private static final String FM_REVIEWED_APPROVAL = 'Reviewed by Finance Manager';
    private static final String RE_EVALUATE_APPROVAL = 'Re-Evaluate';

    // Yearly Installment statuses that may receive payments (the year has been approved by the Finance Manager)
    private static final Set<String> PAYABLE_YEAR_STATUSES = new Set<String>{ 'Reviewed by Finance Manager', 'Approved' };

    public class PaymentRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public Datetime paymentDate;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public String paymentMode;
        @AuraEnabled public String utrNumber;
        @AuraEnabled public String status;
        // Payments__c.Approval_Status__c (Under FO tab: Re-Evaluate / Reviewed by Finance Manager payments can be edited again)
        @AuraEnabled public String approvalStatus;
        // e.g. "Q3 2026-27": the quarter the payment was tagged to (the one it was received in)
        @AuraEnabled public String quarterLabel;
        // Payments__c.Host_Name__c: the Host (of the Active Applicant Host Association) the payment was tagged to
        @AuraEnabled public String hostName;
    }

    public class YearRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String periodName;
        @AuraEnabled public Decimal yearNumber;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String status;
        // Revised Amount, else Amount Approved
        @AuraEnabled public Decimal dueAmount = 0;
        @AuraEnabled public Decimal paidAmount = 0;
        @AuraEnabled public Decimal inProcessAmount = 0;
        @AuraEnabled public Decimal balanceAmount = 0;
        // Yearly_Installments__c.Unspent_Amount__c, shown at the end of the year row
        @AuraEnabled public Decimal unspentAmount = 0;
        // Yearly_Installments__c.Balance_Amount_2__c and Carried_Forward_Amount__c, shown as year-row columns
        @AuraEnabled public Decimal balanceAmount2 = 0;
        @AuraEnabled public Decimal carriedForwardAmount = 0;
        //what can still be paid: due - paid - in process
        @AuraEnabled public Decimal remainingToPay = 0;
        // Paid / Partially Paid / In Progress / Overdue / Not Paid / No payment due (formula on Yearly_Installments__c)
        @AuraEnabled public String paymentStatus;
        // true when today falls inside this year (the only year that accepts payments)
        @AuraEnabled public Boolean isCurrent = false;
        @AuraEnabled public Boolean canPay = false;
        @AuraEnabled public String payBlockedReason;
        @AuraEnabled public List<PaymentRow> payments = new List<PaymentRow>();
    }

    public class Result {
        @AuraEnabled public Boolean hasSchedule = false;
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public Decimal totalApprovedAmount;
        // sum of the years' due amounts
        @AuraEnabled public Decimal scheduledAmount = 0;
        @AuraEnabled public Decimal paidAmount = 0;
        @AuraEnabled public Decimal inProcessAmount = 0;
        @AuraEnabled public Decimal balanceAmount = 0;
        @AuraEnabled public Integer yearCount = 0;
        @AuraEnabled public Integer paymentCount = 0;
        // Host of the proposal's Active Applicant Host Association (null when there is none); new payments are tagged to it
        @AuraEnabled public String activeHostName;
        @AuraEnabled public List<YearRow> years = new List<YearRow>();
        // Year-row column headings and their hover text, read from the field labels / help text (key = field API name)
        @AuraEnabled public Map<String, String> columnLabels = new Map<String, String>();
        @AuraEnabled public Map<String, String> columnHelp = new Map<String, String>();
        // Payments__c.Payment_Mode__c / Status__c picklist values, for the add-payment row
        @AuraEnabled public List<String> paymentModes = new List<String>();
        @AuraEnabled public List<String> paymentStatuses = new List<String>();
    }

    @AuraEnabled
    public static Result getInstallments(Id proposalId) {
        Result result = new Result();
        result.paymentModes = picklistValues(Payments__c.Payment_Mode__c.getDescribe());
        result.paymentStatuses = picklistValues(Payments__c.Status__c.getDescribe());
        if (proposalId == null) {
            return result;
        }
        for (Proposal__c proposal : [SELECT Proposal_Id__c, Total_Approved_Amount__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1]) {
            result.proposalNumber = proposal.Proposal_Id__c;
            result.totalApprovedAmount = proposal.Total_Approved_Amount__c;
        }

        Applicant_Host_Association__c activeAha = activeAha(proposalId);
        if (activeAha != null) {
            result.activeHostName = activeAha.Host__r.Name;
        }

        // column headings + hover text come from the fields themselves, so a change to the help text shows up here
        Map<String, Schema.SObjectField> yearFields = Schema.SObjectType.Yearly_Installments__c.fields.getMap();
        for (String apiName : new List<String>{ 'Due_Amount__c', 'Unspent_Amount__c', 'Balance_Amount_2__c', 'Carried_Forward_Amount__c' }) {
            Schema.SObjectField yearField = yearFields.get(apiName);
            if (yearField != null) {
                Schema.DescribeFieldResult yearDescribe = yearField.getDescribe();
                result.columnLabels.put(apiName, yearDescribe.getLabel());
                result.columnHelp.put(apiName, yearDescribe.getInlineHelpText());
            }
        }

        Map<Id, YearRow> yearById = new Map<Id, YearRow>();
        for (Yearly_Installments__c yearly : [
            SELECT Id, Name, Name__c, Year_Number__c, Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c, Status__c,
                   Due_Amount__c, Amount_Released__c, Amount_In_Process__c, Balance_Amount__c, Payment_Status__c, Active_Status__c, Unspent_Amount__c,
                   Balance_Amount_2__c, Carried_Forward_Amount__c
            FROM Yearly_Installments__c
            WHERE Proposal__c = :proposalId
            ORDER BY Year_Number__c, Name
        ]) {
            YearRow year = new YearRow();
            year.id = yearly.Id;
            year.name = yearly.Name;
            year.periodName = yearly.Name__c;
            year.yearNumber = yearly.Year_Number__c;
            year.startDate = yearly.Yearly_Installment_Start_Date__c;
            year.endDate = yearly.Yearly_Installment_End_Date__c;
            year.status = yearly.Status__c;
            year.dueAmount = nz(yearly.Due_Amount__c);
            year.paidAmount = nz(yearly.Amount_Released__c);
            year.inProcessAmount = nz(yearly.Amount_In_Process__c);
            year.balanceAmount = yearly.Balance_Amount__c == null ? year.dueAmount - year.paidAmount : yearly.Balance_Amount__c;
            year.unspentAmount = nz(yearly.Unspent_Amount__c);
            year.balanceAmount2 = nz(yearly.Balance_Amount_2__c);
            year.carriedForwardAmount = nz(yearly.Carried_Forward_Amount__c);
            year.remainingToPay = Math.max(0, year.dueAmount - year.paidAmount - year.inProcessAmount);
            year.paymentStatus = yearly.Payment_Status__c;
            // Old rule: year.isCurrent = QuarterTotalsHandler.isCurrentYear(year.startDate, year.endDate);
            year.isCurrent = yearly.Active_Status__c == true;
            if (QuarterTotalsHandler.ENFORCE_CURRENT_YEAR_ONLY && !year.isCurrent) {
                year.payBlockedReason = 'Payments can be made only for the current (Active) year.';
            } else if (!PAYABLE_YEAR_STATUSES.contains(yearly.Status__c)) {
                year.payBlockedReason = 'Payments open once the Finance Manager has approved this year.';
            } else if (year.remainingToPay <= 0) {
                year.payBlockedReason = 'Nothing is left to pay for this year.';
            } else {
                year.canPay = true;
            }
            yearById.put(year.id, year);
            result.years.add(year);
            result.scheduledAmount += year.dueAmount;
            result.paidAmount += year.paidAmount;
            result.inProcessAmount += year.inProcessAmount;
        }
        result.balanceAmount = result.scheduledAmount - result.paidAmount;
        result.yearCount = result.years.size();
        result.hasSchedule = !result.years.isEmpty();

        if (!yearById.isEmpty()) {
            Set<Id> yearIds = yearById.keySet();
            // every payment of those years, newest first
            for (Payments__c payment : [
                SELECT Id, Name, Yearly_Installment__c, Payment_Date__c, Amount__c, Payment_Mode__c, UTR_Number__c, Status__c, Approval_Status__c,
                       Quarter__r.FY_Quarter__c, Quarter__r.Financial_Year__c, Host_Name__c
                FROM Payments__c
                WHERE Yearly_Installment__c IN :yearIds
                ORDER BY Payment_Date__c DESC NULLS LAST, CreatedDate DESC
            ]) {
                PaymentRow row = new PaymentRow();
                row.id = payment.Id;
                row.name = payment.Name;
                row.paymentDate = payment.Payment_Date__c;
                row.amount = nz(payment.Amount__c);
                row.paymentMode = payment.Payment_Mode__c;
                row.utrNumber = payment.UTR_Number__c;
                row.status = payment.Status__c;
                row.approvalStatus = payment.Approval_Status__c;
                row.quarterLabel = quarterLabel(payment.Quarter__r);
                row.hostName = payment.Host_Name__c;
                yearById.get(payment.Yearly_Installment__c).payments.add(row);
                result.paymentCount++;
            }
        }
        return result;
    }

    /**
     * "Add payment": creates ONE Payments__c under the Yearly Installment. The year's roll-ups (paid, in process,
     * balance, status) update by themselves and the quarter is tagged by the trigger. Rules:
     *  - amount > 0, payment mode required;
     *  - a Success payment needs a UTR number (the bank reference);
     *  - the year must be approved by the Finance Manager;
     *  - Success / Pending / In Progress payments may not push paid + in-process above the year's due amount
     *    (a Failed payment reserves nothing, so it is not checked).
     */
    // Under FO tab: a payment is saved as Pending and Approval_Status__c = 'Reviewed by Financial Officer' (approvalStatus, sent by the popup).
    // Old signature: makePayment(Id yearlyInstallmentId, Decimal amount, String paymentMode, String utrNumber, Datetime paymentDate, String status)
    @AuraEnabled
    public static Id makePayment(Id yearlyInstallmentId, Decimal amount, String paymentMode, String utrNumber, Datetime paymentDate, String status, String approvalStatus) {
        if (approvalStatus == FO_REVIEWED_APPROVAL) {
            status = 'Pending';
        }
        if (yearlyInstallmentId == null) {
            throw fail('Select a year to pay.');
        }
        if (amount == null || amount <= 0) {
            throw fail('Enter an amount greater than zero.');
        }
        if (String.isBlank(paymentMode)) {
            throw fail('Select the payment mode.');
        }
        String paymentStatus = String.isBlank(status) ? 'Success' : status;
        if (paymentStatus == 'Success' && String.isBlank(utrNumber)) {
            throw fail('Enter the UTR number for a successful payment.');
        }

        List<Yearly_Installments__c> years = [
            SELECT Id, Name, Status__c, Due_Amount__c, Amount_Released__c, Amount_In_Process__c,
                   Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c, Active_Status__c, Proposal__c
            FROM Yearly_Installments__c WHERE Id = :yearlyInstallmentId LIMIT 1
        ];
        if (years.isEmpty()) {
            throw fail('Yearly installment not found.');
        }
        Yearly_Installments__c year = years[0];
        // Old rule: !QuarterTotalsHandler.isCurrentYear(year.Yearly_Installment_Start_Date__c, year.Yearly_Installment_End_Date__c)
        if (QuarterTotalsHandler.ENFORCE_CURRENT_YEAR_ONLY && year.Active_Status__c != true) {
            throw fail('Payments can be made only for the current (Active) year. ' + year.Name + ' is not the Active year.');
        }
        if (!PAYABLE_YEAR_STATUSES.contains(year.Status__c)) {
            throw fail('Payments can be made only after the Finance Manager has approved ' + year.Name + '.');
        }
        if (COUNTED_STATUSES.contains(paymentStatus)) {
            Decimal remaining = nz(year.Due_Amount__c) - nz(year.Amount_Released__c) - nz(year.Amount_In_Process__c);
            if (amount.setScale(2) > remaining.setScale(2)) {
                throw fail('The amount is more than what is left to pay on ' + year.Name + ' (' + Math.max(0, remaining).setScale(2).format() + ').');
            }
        }

        // tag the payment to the proposal's Active Applicant Host Association (blank when the proposal has none)
        Applicant_Host_Association__c activeAha = activeAha(year.Proposal__c);
        try {
            Payments__c payment = new Payments__c(
                Yearly_Installment__c = yearlyInstallmentId,
                Applicant_Host_Association__c = activeAha == null ? null : activeAha.Id,
                Amount__c = amount,
                Payment_Mode__c = paymentMode,
                UTR_Number__c = String.isBlank(utrNumber) ? null : utrNumber.trim(),
                Payment_Date__c = paymentDate == null ? Datetime.now() : paymentDate,
                Status__c = paymentStatus,
                Approval_Status__c = String.isBlank(approvalStatus) ? null : approvalStatus
            );
            insert payment;
            return payment.Id;
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    /**
     * "Edit payment": updates an existing Payments__c that is still In Progress (a Success/Failed payment is
     * final and not editable from here). Same rules as makePayment, except the amount check excludes this
     * payment's OWN current amount from what is "already reserved" against the year, since it is being
     * replaced rather than added on top.
     */
    @AuraEnabled
    public static Id updatePayment(Id paymentId, Decimal amount, String paymentMode, String utrNumber, Datetime paymentDate, String status) {
        if (paymentId == null) {
            throw fail('Select a payment to edit.');
        }
        if (amount == null || amount <= 0) {
            throw fail('Enter an amount greater than zero.');
        }
        if (String.isBlank(paymentMode)) {
            throw fail('Select the payment mode.');
        }
        String paymentStatus = String.isBlank(status) ? 'Success' : status;
        if (paymentStatus == 'Success' && String.isBlank(utrNumber)) {
            throw fail('Enter the UTR number for a successful payment.');
        }

        List<Payments__c> existing = [
            SELECT Id, Amount__c, Status__c, Yearly_Installment__c FROM Payments__c WHERE Id = :paymentId LIMIT 1
        ];
        if (existing.isEmpty()) {
            throw fail('Payment not found.');
        }
        Payments__c payment = existing[0];
        if (payment.Status__c != 'In Progress') {
            throw fail('Only a payment that is In Progress can be edited.');
        }

        List<Yearly_Installments__c> years = [
            SELECT Id, Name, Status__c, Due_Amount__c, Amount_Released__c, Amount_In_Process__c,
                   Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c, Active_Status__c
            FROM Yearly_Installments__c WHERE Id = :payment.Yearly_Installment__c LIMIT 1
        ];
        if (years.isEmpty()) {
            throw fail('Yearly installment not found.');
        }
        Yearly_Installments__c year = years[0];
        if (QuarterTotalsHandler.ENFORCE_CURRENT_YEAR_ONLY && year.Active_Status__c != true) {
            throw fail('Payments can be edited only for the current (Active) year. ' + year.Name + ' is not the Active year.');
        }
        if (!PAYABLE_YEAR_STATUSES.contains(year.Status__c)) {
            throw fail('Payments can be edited only after the Finance Manager has approved ' + year.Name + '.');
        }
        if (COUNTED_STATUSES.contains(paymentStatus)) {
            // Add this payment's own current amount back in - it is being replaced, not added on top of itself.
            Decimal remaining = nz(year.Due_Amount__c) - nz(year.Amount_Released__c) - nz(year.Amount_In_Process__c) + nz(payment.Amount__c);
            if (amount.setScale(2) > remaining.setScale(2)) {
                throw fail('The amount is more than what is left to pay on ' + year.Name + ' (' + Math.max(0, remaining).setScale(2).format() + ').');
            }
        }

        try {
            payment.Amount__c = amount;
            payment.Payment_Mode__c = paymentMode;
            payment.UTR_Number__c = String.isBlank(utrNumber) ? null : utrNumber.trim();
            payment.Payment_Date__c = paymentDate == null ? Datetime.now() : paymentDate;
            payment.Status__c = paymentStatus;
            update payment;
            return payment.Id;
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    /**
     * Under FO tab: the Financial Officer corrects a payment the Finance Manager sent back (Approval Status 'Re-Evaluate').
     * Amount, mode, UTR and date can be changed; saving sends it to the Finance Manager again: Status 'Pending' and
     * Approval Status 'Reviewed by Financial Officer'. The amount may not push the year above what is due (the payment's own
     * current amount is added back, it is being replaced).
     */
    @AuraEnabled
    public static Id resubmitPayment(Id paymentId, Decimal amount, String paymentMode, String utrNumber, Datetime paymentDate) {
        if (paymentId == null) {
            throw fail('Select a payment to edit.');
        }
        if (amount == null || amount <= 0) {
            throw fail('Enter an amount greater than zero.');
        }
        if (String.isBlank(paymentMode)) {
            throw fail('Select the payment mode.');
        }
        List<Payments__c> existing = [
            SELECT Id, Amount__c, Status__c, Approval_Status__c, Yearly_Installment__c FROM Payments__c WHERE Id = :paymentId LIMIT 1
        ];
        if (existing.isEmpty()) {
            throw fail('Payment not found.');
        }
        Payments__c payment = existing[0];
        if (payment.Approval_Status__c != RE_EVALUATE_APPROVAL) {
            throw fail('Only a payment sent back for Re-Evaluate can be edited here.');
        }
        List<Yearly_Installments__c> years = [
            SELECT Id, Name, Status__c, Due_Amount__c, Amount_Released__c, Amount_In_Process__c
            FROM Yearly_Installments__c WHERE Id = :payment.Yearly_Installment__c LIMIT 1
        ];
        if (years.isEmpty()) {
            throw fail('Yearly installment not found.');
        }
        Yearly_Installments__c year = years[0];
        if (!PAYABLE_YEAR_STATUSES.contains(year.Status__c)) {
            throw fail('Payments can be edited only after the Finance Manager has approved ' + year.Name + '.');
        }
        Decimal remaining = nz(year.Due_Amount__c) - nz(year.Amount_Released__c) - nz(year.Amount_In_Process__c);
        if (COUNTED_STATUSES.contains(payment.Status__c)) {
            remaining += nz(payment.Amount__c);
        }
        if (amount.setScale(2) > remaining.setScale(2)) {
            throw fail('The amount is more than what is left to pay on ' + year.Name + ' (' + Math.max(0, remaining).setScale(2).format() + ').');
        }
        try {
            payment.Amount__c = amount;
            payment.Payment_Mode__c = paymentMode;
            payment.UTR_Number__c = String.isBlank(utrNumber) ? null : utrNumber.trim();
            payment.Payment_Date__c = paymentDate == null ? Datetime.now() : paymentDate;
            payment.Status__c = 'Pending';
            payment.Approval_Status__c = FO_REVIEWED_APPROVAL;
            update payment;
            return payment.Id;
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    /**
     * Under FO tab: once the Finance Manager has approved a payment (Approval Status 'Reviewed by Finance Manager') the Financial
     * Officer records the outcome: Status (any Status value) and the UTR number. Only a payment that is still Pending / In Progress
     * can be finalised; a Success payment needs a UTR number. The Approval Status is not changed.
     */
    @AuraEnabled
    public static Id finalizePayment(Id paymentId, String utrNumber, String status) {
        if (paymentId == null) {
            throw fail('Select a payment to edit.');
        }
        if (String.isBlank(status) || !picklistValues(Payments__c.Status__c.getDescribe()).contains(status)) {
            throw fail('Select the payment status.');
        }
        if (status == 'Success' && String.isBlank(utrNumber)) {
            throw fail('Enter the UTR number for a successful payment.');
        }
        List<Payments__c> existing = [SELECT Id, Status__c, Approval_Status__c FROM Payments__c WHERE Id = :paymentId LIMIT 1];
        if (existing.isEmpty()) {
            throw fail('Payment not found.');
        }
        Payments__c payment = existing[0];
        if (payment.Approval_Status__c != FM_REVIEWED_APPROVAL) {
            throw fail('Only a payment reviewed by the Finance Manager can be edited here.');
        }
        if (payment.Status__c != 'Pending' && payment.Status__c != 'In Progress') {
            throw fail('This payment is already ' + payment.Status__c + ' and cannot be changed.');
        }
        try {
            payment.UTR_Number__c = String.isBlank(utrNumber) ? null : utrNumber.trim();
            payment.Status__c = status;
            update payment;
            return payment.Id;
        } catch (DmlException e) {
            throw fail(e.getDmlMessage(0));
        }
    }

    // the proposal's Active Applicant Host Association that has a Host (the newest one if several are Active), else null
    private static Applicant_Host_Association__c activeAha(Id proposalId) {
        if (proposalId == null) {
            return null;
        }
        for (Applicant_Host_Association__c aha : [
            SELECT Id, Host__r.Name
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId AND Status__c = 'Active' AND Host__c != null
            ORDER BY CreatedDate DESC
            LIMIT 1
        ]) {
            return aha;
        }
        return null;
    }

    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }

    private static List<String> picklistValues(Schema.DescribeFieldResult field) {
        List<String> values = new List<String>();
        for (Schema.PicklistEntry entry : field.getPicklistValues()) {
            if (entry.isActive()) {
                values.add(entry.getValue());
            }
        }
        return values;
    }

    // "Q3 2026-27" from the quarter a payment was tagged to.
    private static String quarterLabel(Quarter__c quarter) {
        if (quarter == null || String.isBlank(quarter.FY_Quarter__c)) {
            return null;
        }
        return String.isBlank(quarter.Financial_Year__c) ? quarter.FY_Quarter__c : quarter.FY_Quarter__c + ' ' + quarter.Financial_Year__c;
    }

    // AuraHandledException only exposes its message to getMessage() (tests, logs) once setMessage is called.
    private static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}

// =====================================================================================================
// OLD CLASS (Quarter-based: one row per Quarter with a Make Payment button per row), kept for reference.
// =====================================================================================================
// /**
//  * Data + payment entry for the "Installments" popup (proposalInstallments LWC, opened from the Award tab of
//  * myEligibilityChecks): every Yearly_Installments__c of a Proposal with its Installment__c rows (the schedule
//  * ProposalInstallmentHandler creates when a proposal is awarded) and, under each installment, its Payments__c.
//  * The paid / in-process / balance / status values are the roll-up + formula fields on Installment__c.
//  * Read with two queries (Yearly Installments with their Installments as a sub-query, then all Payments of those
//  * installments in one go - Apex does not allow a sub-query nested two levels deep);
//  * makePayment is the only write: it creates one Payments__c record.
//  */
// public with sharing class ProposalInstallmentsController {
//
//     // Payment statuses that still reserve part of the installment (a Failed payment does not)
//     private static final Set<String> COUNTED_STATUSES = new Set<String>{ 'Success', 'Pending', 'In Progress' };
//
//     public class PaymentRow {
//         @AuraEnabled public Id id;
//         @AuraEnabled public String name;
//         @AuraEnabled public Datetime paymentDate;
//         @AuraEnabled public Decimal amount;
//         @AuraEnabled public String paymentMode;
//         @AuraEnabled public String utrNumber;
//         @AuraEnabled public String status;
//     }
//
//     public class InstallmentRow {
//         @AuraEnabled public Id id;
//         @AuraEnabled public String name;
//         @AuraEnabled public Date installmentDate;
//         @AuraEnabled public Date nextInstallmentDate;
//         @AuraEnabled public Decimal amount;
//         // e.g. "Q4 (Oct-Dec)", from the Quarterly Master the installment date falls in
//         @AuraEnabled public String quarterLabel;
//         @AuraEnabled public Decimal paidAmount = 0;
//         @AuraEnabled public Decimal inProcessAmount = 0;
//         @AuraEnabled public Decimal balanceAmount = 0;
//         // Paid / Partially Paid / In Progress / Overdue / Not Paid (formula on Installment__c)
//         @AuraEnabled public String paymentStatus;
//         @AuraEnabled public Datetime lastPaymentDate;
//         // what can still be paid: amount - paid - in process (Failed payments do not reserve anything)
//         @AuraEnabled public Decimal remainingToPay = 0;
//         @AuraEnabled public List<PaymentRow> payments = new List<PaymentRow>();
//     }
//
//     public class YearRow {
//         @AuraEnabled public Id id;
//         @AuraEnabled public String name;
//         @AuraEnabled public Decimal yearNumber;
//         @AuraEnabled public Date startDate;
//         @AuraEnabled public Decimal amount;
//         @AuraEnabled public Integer installmentCount = 0;
//         // sum of this year's installments (should equal amount)
//         @AuraEnabled public Decimal installmentsTotal = 0;
//         @AuraEnabled public Decimal paidAmount = 0;
//         @AuraEnabled public Boolean totalsMatch = true;
//         @AuraEnabled public List<InstallmentRow> installments = new List<InstallmentRow>();
//     }
//
//     public class Result {
//         @AuraEnabled public Boolean hasSchedule = false;
//         @AuraEnabled public String proposalNumber;
//         @AuraEnabled public Decimal totalApprovedAmount;
//         // sum of the yearly amounts
//         @AuraEnabled public Decimal scheduledAmount = 0;
//         @AuraEnabled public Decimal paidAmount = 0;
//         @AuraEnabled public Decimal inProcessAmount = 0;
//         @AuraEnabled public Integer yearCount = 0;
//         @AuraEnabled public Integer installmentCount = 0;
//         // true when the yearly amounts or any year's installments do not add up
//         @AuraEnabled public Boolean hasMismatch = false;
//         @AuraEnabled public List<YearRow> years = new List<YearRow>();
//         // Payments__c.Payment_Mode__c / Status__c picklist values, for the payment form
//         @AuraEnabled public List<String> paymentModes = new List<String>();
//         @AuraEnabled public List<String> paymentStatuses = new List<String>();
//     }
//
//     @AuraEnabled
//     public static Result getInstallments(Id proposalId) {
//         Result result = new Result();
//         result.paymentModes = picklistValues(Payments__c.Payment_Mode__c.getDescribe());
//         result.paymentStatuses = picklistValues(Payments__c.Status__c.getDescribe());
//         if (proposalId == null) {
//             return result;
//         }
//
//         List<Proposal__c> proposals = [
//             SELECT Proposal_Id__c, Total_Approved_Amount__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1
//         ];
//         if (proposals.isEmpty()) {
//             return result;
//         }
//         result.proposalNumber = proposals[0].Proposal_Id__c;
//         result.totalApprovedAmount = proposals[0].Total_Approved_Amount__c;
//
//         Map<Id, InstallmentRow> rowById = new Map<Id, InstallmentRow>();
//         Map<Id, YearRow> yearById = new Map<Id, YearRow>();
//         for (Yearly_Installments__c yearly : [
//             SELECT Id, Name, Year_Number__c, Amount_Approved__c, Scheduled_Amount__c, Yearly_Installment_Start_Date__c
//             FROM Yearly_Installments__c
//             WHERE Proposal__c = :proposalId
//             ORDER BY Year_Number__c, Name
//         ]) {
//             YearRow year = new YearRow();
//             year.id = yearly.Id;
//             year.name = yearly.Name;
//             year.yearNumber = yearly.Year_Number__c;
//             year.startDate = yearly.Yearly_Installment_Start_Date__c;
//             // What is scheduled to be released in the year (falls back to the approved amount for older records).
//             year.amount = yearly.Scheduled_Amount__c != null ? yearly.Scheduled_Amount__c : (yearly.Amount_Approved__c == null ? 0 : yearly.Amount_Approved__c);
//             yearById.put(year.id, year);
//             result.years.add(year);
//         }
//
//         // Each row of the screen is a Quarter with something scheduled to be released (Payments__c is a child of
//         // Quarter__c, which belongs to a Yearly Installment). Scheduled / paid / in process / balance / status are the
//         // Quarter's own fields and roll-ups.
//         for (Quarter__c quarter : [
//             SELECT Id, Name, Yearly_Installment__c, FY_Quarter__c, Financial_Year__c, Period_Start_Date__c, Period_End_Date__c,
//                    Scheduled_Release_Amount__c, Release_Due_Date__c, Released_Amount__c, Payments_In_Process_Amount__c,
//                    Balance_To_Release__c, Release_Status__c, Last_Payment_Date__c
//             FROM Quarter__c
//             WHERE Yearly_Installment__c IN :yearById.keySet() AND In_Grant_Period__c = true
//               AND (Scheduled_Release_Amount__c > 0 OR Released_Amount__c > 0)
//             ORDER BY Period_Start_Date__c, Name
//         ]) {
//             YearRow year = yearById.get(quarter.Yearly_Installment__c);
//             InstallmentRow row = new InstallmentRow();
//             row.id = quarter.Id;
//             row.name = quarter.Name;
//             row.installmentDate = quarter.Release_Due_Date__c != null ? quarter.Release_Due_Date__c : quarter.Period_Start_Date__c;
//             row.nextInstallmentDate = quarter.Period_End_Date__c == null ? null : quarter.Period_End_Date__c.addDays(1);
//             row.amount = quarter.Scheduled_Release_Amount__c == null ? 0 : quarter.Scheduled_Release_Amount__c;
//             row.quarterLabel = quarterLabel(quarter);
//             row.paidAmount = quarter.Released_Amount__c == null ? 0 : quarter.Released_Amount__c;
//             row.inProcessAmount = quarter.Payments_In_Process_Amount__c == null ? 0 : quarter.Payments_In_Process_Amount__c;
//             row.balanceAmount = quarter.Balance_To_Release__c == null ? row.amount - row.paidAmount : quarter.Balance_To_Release__c;
//             row.paymentStatus = quarter.Release_Status__c;
//             row.lastPaymentDate = quarter.Last_Payment_Date__c;
//             row.remainingToPay = Math.max(0, row.amount - row.paidAmount - row.inProcessAmount);
//             rowById.put(row.id, row);
//             year.installments.add(row);
//             year.installmentsTotal += row.amount;
//             year.paidAmount += row.paidAmount;
//             result.inProcessAmount += row.inProcessAmount;
//         }
//         for (YearRow year : result.years) {
//             year.installmentCount = year.installments.size();
//             year.totalsMatch = year.installmentsTotal.setScale(2) == year.amount.setScale(2);
//             result.yearCount++;
//             result.installmentCount += year.installmentCount;
//             result.scheduledAmount += year.amount;
//             result.paidAmount += year.paidAmount;
//             if (!year.totalsMatch) {
//                 result.hasMismatch = true;
//             }
//         }
//
//         /* ON HOLD (read Yearly > Installments directly; Installment__c is now a child of Quarter__c):
//         Map<Id, InstallmentRow> rowById = new Map<Id, InstallmentRow>();
//         for (Yearly_Installments__c yearly : [
//             SELECT Id, Name, Year_Number__c, Amount_Approved__c, Yearly_Installment_Start_Date__c,
//                    (SELECT Id, Name, Installment_Amount__c, Installment_Date__c, Next_Installment_Date__c,
//                            Quarterly_Master__r.QuarterNumber__c, Quarterly_Master__r.Quaterly_Month__c,
//                            Quarter__r.FY_Quarter__c, Quarter__r.Financial_Year__c,
//                            Total_Paid_Amount__c, Payment_In_Process_Amount__c, Balance_Amount__c,
//                            Payment_Status__c, Last_Payment_Date__c
//                     FROM Installments__r
//                     ORDER BY Installment_Date__c, Name)
//             FROM Yearly_Installments__c
//             WHERE Proposal__c = :proposalId
//             ORDER BY Year_Number__c, Name
//         ]) {
//             YearRow year = new YearRow();
//             year.id = yearly.Id;
//             year.name = yearly.Name;
//             year.yearNumber = yearly.Year_Number__c;
//             year.startDate = yearly.Yearly_Installment_Start_Date__c;
//             year.amount = yearly.Amount_Approved__c == null ? 0 : yearly.Amount_Approved__c;
//
//             for (Installment__c installment : yearly.Installments__r) {
//                 InstallmentRow row = new InstallmentRow();
//                 row.id = installment.Id;
//                 row.name = installment.Name;
//                 row.installmentDate = installment.Installment_Date__c;
//                 row.nextInstallmentDate = installment.Next_Installment_Date__c;
//                 row.amount = installment.Installment_Amount__c == null ? 0 : installment.Installment_Amount__c;
//                 // Old: row.quarterLabel = quarterLabel(installment.Quarterly_Master__r);
//                 // Quarter__c first; installments created before the Quarter model still fall back to the Quarterly Master.
//                 row.quarterLabel = installment.Quarter__r != null ? quarterLabel(installment.Quarter__r) : quarterLabel(installment.Quarterly_Master__r);
//                 row.paidAmount = installment.Total_Paid_Amount__c == null ? 0 : installment.Total_Paid_Amount__c;
//                 row.inProcessAmount = installment.Payment_In_Process_Amount__c == null ? 0 : installment.Payment_In_Process_Amount__c;
//                 row.balanceAmount = installment.Balance_Amount__c == null ? row.amount - row.paidAmount : installment.Balance_Amount__c;
//                 row.paymentStatus = installment.Payment_Status__c;
//                 row.lastPaymentDate = installment.Last_Payment_Date__c;
//                 row.remainingToPay = Math.max(0, row.amount - row.paidAmount - row.inProcessAmount);
//                 rowById.put(row.id, row);
//                 year.installments.add(row);
//                 year.installmentsTotal += row.amount;
//                 year.paidAmount += row.paidAmount;
//                 result.inProcessAmount += row.inProcessAmount;
//             }
//             year.installmentCount = year.installments.size();
//             year.totalsMatch = year.installmentsTotal.setScale(2) == year.amount.setScale(2);
//
//             result.years.add(year);
//             result.yearCount++;
//             result.installmentCount += year.installmentCount;
//             result.scheduledAmount += year.amount;
//             result.paidAmount += year.paidAmount;
//             if (!year.totalsMatch) {
//                 result.hasMismatch = true;
//             }
//         }
//         */
//
//         // every payment of those quarters, newest first
//         if (!rowById.isEmpty()) {
//             Set<Id> quarterIds = rowById.keySet();
//             for (Payments__c payment : [
//                 SELECT Id, Name, Quarter__c, Payment_Date__c, Amount__c, Payment_Mode__c, UTR_Number__c, Status__c
//                 FROM Payments__c
//                 WHERE Quarter__c IN :quarterIds
//                 ORDER BY Payment_Date__c DESC NULLS LAST, CreatedDate DESC
//             ]) {
//                 PaymentRow paymentRow = new PaymentRow();
//                 paymentRow.id = payment.Id;
//                 paymentRow.name = payment.Name;
//                 paymentRow.paymentDate = payment.Payment_Date__c;
//                 paymentRow.amount = payment.Amount__c == null ? 0 : payment.Amount__c;
//                 paymentRow.paymentMode = payment.Payment_Mode__c;
//                 paymentRow.utrNumber = payment.UTR_Number__c;
//                 paymentRow.status = payment.Status__c;
//                 rowById.get(payment.Quarter__c).payments.add(paymentRow);
//             }
//         }
//
//         result.hasSchedule = !result.years.isEmpty();
//         if (result.hasSchedule && result.totalApprovedAmount != null
//             && result.scheduledAmount.setScale(2) != result.totalApprovedAmount.setScale(2)) {
//             result.hasMismatch = true;
//         }
//         return result;
//     }
//
//     /**
//      * "Make Payment": creates ONE Payments__c under the quarter (the row of the screen). The Quarter's roll-ups
//      * (paid, in process, balance, status) update by themselves; the payment's Yearly Installment is set from the Quarter.
//      * Rules:
//      *  - amount > 0, payment mode required;
//      *  - a Success payment needs a UTR number (the bank reference);
//      *  - Success / Pending / In Progress payments may not push paid + in-process above the quarter's scheduled
//      *    release amount (a Failed payment reserves nothing, so it is not checked).
//      */
//     @AuraEnabled
//     public static Id makePayment(Id quarterId, Decimal amount, String paymentMode, String utrNumber, Datetime paymentDate, String status) {
//         if (quarterId == null) {
//             throw fail('Select a quarter to pay.');
//         }
//         if (amount == null || amount <= 0) {
//             throw fail('Enter an amount greater than zero.');
//         }
//         if (String.isBlank(paymentMode)) {
//             throw fail('Select the payment mode.');
//         }
//         String paymentStatus = String.isBlank(status) ? 'Success' : status;
//         if (paymentStatus == 'Success' && String.isBlank(utrNumber)) {
//             throw fail('Enter the UTR number for a successful payment.');
//         }
//
//         List<Quarter__c> quarters = [
//             SELECT Id, Name, Scheduled_Release_Amount__c, Released_Amount__c, Payments_In_Process_Amount__c
//             FROM Quarter__c WHERE Id = :quarterId LIMIT 1
//         ];
//         if (quarters.isEmpty()) {
//             throw fail('Quarter not found.');
//         }
//         Quarter__c quarter = quarters[0];
//
//         if (COUNTED_STATUSES.contains(paymentStatus)) {
//             Decimal scheduled = quarter.Scheduled_Release_Amount__c == null ? 0 : quarter.Scheduled_Release_Amount__c;
//             Decimal alreadyCounted = (quarter.Released_Amount__c == null ? 0 : quarter.Released_Amount__c)
//                 + (quarter.Payments_In_Process_Amount__c == null ? 0 : quarter.Payments_In_Process_Amount__c);
//             Decimal remaining = scheduled - alreadyCounted;
//             if (amount.setScale(2) > remaining.setScale(2)) {
//                 throw fail('The amount is more than what is left to pay on ' + quarter.Name + ' ('
//                     + remaining.setScale(2).format() + ').');
//             }
//         }
//
//         try {
//             Payments__c payment = new Payments__c(
//                 Quarter__c = quarterId,
//                 Amount__c = amount,
//                 Payment_Mode__c = paymentMode,
//                 UTR_Number__c = String.isBlank(utrNumber) ? null : utrNumber.trim(),
//                 Payment_Date__c = paymentDate == null ? Datetime.now() : paymentDate,
//                 Status__c = paymentStatus
//             );
//             insert payment;
//             return payment.Id;
//         } catch (DmlException e) {
//             throw fail(e.getDmlMessage(0));
//         }
//     }
//
//     // Old makePayment (Installment__c based), kept for reference:
//     // /**
//     // * "Make Payment": creates ONE Payments__c under the installment. The Installment's roll-ups (paid,
//     // * in process, balance, status) update by themselves. Rules:
//     // *  - amount > 0, payment mode required;
//     // *  - a Success payment needs a UTR number (the bank reference);
//     // *  - Success / Pending / In Progress payments may not push paid + in-process above the installment amount
//     // *    (a Failed payment reserves nothing, so it is not checked).
//     // */
//     // @AuraEnabled
//     // public static Id makePayment(Id installmentId, Decimal amount, String paymentMode, String utrNumber, Datetime paymentDate, String status) {
//     // if (installmentId == null) {
//     // throw fail('Select an installment to pay.');
//     // }
//     // if (amount == null || amount <= 0) {
//     // throw fail('Enter an amount greater than zero.');
//     // }
//     // if (String.isBlank(paymentMode)) {
//     // throw fail('Select the payment mode.');
//     // }
//     // String paymentStatus = String.isBlank(status) ? 'Success' : status;
//     // if (paymentStatus == 'Success' && String.isBlank(utrNumber)) {
//     // throw fail('Enter the UTR number for a successful payment.');
//     // }
//
//     // List<Installment__c> installments = [
//     // SELECT Id, Name, Installment_Amount__c, Total_Paid_Amount__c, Payment_In_Process_Amount__c
//     // FROM Installment__c WHERE Id = :installmentId LIMIT 1
//     // ];
//     // if (installments.isEmpty()) {
//     // throw fail('Installment not found.');
//     // }
//     // Installment__c installment = installments[0];
//
//     // if (COUNTED_STATUSES.contains(paymentStatus)) {
//     // Decimal installmentAmount = installment.Installment_Amount__c == null ? 0 : installment.Installment_Amount__c;
//     // Decimal alreadyCounted = (installment.Total_Paid_Amount__c == null ? 0 : installment.Total_Paid_Amount__c)
//     // + (installment.Payment_In_Process_Amount__c == null ? 0 : installment.Payment_In_Process_Amount__c);
//     // Decimal remaining = installmentAmount - alreadyCounted;
//     // if (amount.setScale(2) > remaining.setScale(2)) {
//     // throw fail('The amount is more than what is left to pay on ' + installment.Name + ' ('
//     // + remaining.setScale(2).format() + ').');
//     // }
//     // }
//
//     // try {
//     // Payments__c payment = new Payments__c(
//     // Installment__c = installmentId,
//     // Amount__c = amount,
//     // Payment_Mode__c = paymentMode,
//     // UTR_Number__c = String.isBlank(utrNumber) ? null : utrNumber.trim(),
//     // Payment_Date__c = paymentDate == null ? Datetime.now() : paymentDate,
//     // Status__c = paymentStatus
//     // );
//     // insert payment;
//     // return payment.Id;
//     // } catch (DmlException e) {
//     // throw fail(e.getDmlMessage(0));
//     // }
//     // }
//
//     private static List<String> picklistValues(Schema.DescribeFieldResult field) {
//         List<String> values = new List<String>();
//         for (Schema.PicklistEntry entry : field.getPicklistValues()) {
//             if (entry.isActive()) {
//                 values.add(entry.getValue());
//             }
//         }
//         return values;
//     }
//
//     // "Q4 (Oct-Dec)" from the Quarterly Master's number and its multi-select months.
//     private static String quarterLabel(Quarterly_Master__c quarter) {
//         if (quarter == null || quarter.QuarterNumber__c == null) {
//             return null;
//         }
//         String label = 'Q' + String.valueOf(quarter.QuarterNumber__c.intValue());
//         if (String.isNotBlank(quarter.Quaterly_Month__c)) {
//             List<String> months = quarter.Quaterly_Month__c.split(';');
//             String first = months[0].trim();
//             String last = months[months.size() - 1].trim();
//             if (first.length() >= 3 && last.length() >= 3) {
//                 label += ' (' + first.substring(0, 3) + '-' + last.substring(0, 3) + ')';
//             }
//         }
//         return label;
//     }
//
//     // e.g. "Q3 2026-27" from the Quarter__c an installment pays.
//     private static String quarterLabel(Quarter__c quarter) {
//         if (quarter == null || String.isBlank(quarter.FY_Quarter__c)) {
//             return null;
//         }
//         return String.isBlank(quarter.Financial_Year__c) ? quarter.FY_Quarter__c : quarter.FY_Quarter__c + ' ' + quarter.Financial_Year__c;
//     }
//
//     // AuraHandledException only exposes its message to getMessage() (tests, logs) once setMessage is called.
//     private static AuraHandledException fail(String message) {
//         AuraHandledException e = new AuraHandledException(message);
//         e.setMessage(message);
//         return e;
//     }
// }