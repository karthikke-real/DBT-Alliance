/**
 * GET /services/apexrest/getProposalYearlyInstallments?proposalId=<Proposal__c Id>
 *
 * Returns every Yearly_Installments__c of the proposal (ordered by year number). For each one:
 *  - information:         the fields of the "Information" section of the Yearly Installment record page;
 *  - distributionDetails: the "Yearly Installment Distribution Details" section;
 *  - financialSummary:    the "Financial Summary" section;
 *  - payments:            its Payments__c child records;
 *  - expenses:            its Expense__c child records (Expense__c.Yearly_Installment__c).
 * Lookups come back as the Id plus, where useful, a readable value (proposalNumber, quarter name / period).
 *
 * Runs without sharing like the other custom APIs; the caller is authenticated by the Salesforce session / OAuth token.
 */
@RestResource(urlMapping='/getProposalYearlyInstallments')
global without sharing class getProposalYearlyInstallments {

    @HttpGet
    global static ResponseWrapper getProposalYearlyInstallments() {
        ResponseWrapper response = new ResponseWrapper();
        response.yearlyInstallments = new List<YearlyInstallmentWrapper>();
        try {
            String proposalIdParam = RestContext.request.params.get('proposalId');
            if (String.isBlank(proposalIdParam)) {
                return fail(response, 400, 'Missing required parameter: proposalId');
            }
            Id proposalId;
            try {
                proposalId = (Id) proposalIdParam;
            } catch (Exception e) {
                return fail(response, 400, 'proposalId is not a valid Salesforce Id');
            }
            if (proposalId.getSobjectType() != Proposal__c.SObjectType) {
                return fail(response, 400, 'proposalId is not a Proposal record Id');
            }
            List<Proposal__c> proposals = [SELECT Id, Name, Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
            if (proposals.isEmpty()) {
                return fail(response, 404, 'No proposal found for the given proposalId');
            }
            response.proposalId = proposals[0].Id;
            response.proposalName = proposals[0].Name;
            response.proposalNumber = proposals[0].Proposal_Id__c;

            Map<Id, YearlyInstallmentWrapper> yearById = new Map<Id, YearlyInstallmentWrapper>();
            for (Yearly_Installments__c yearly : [
                SELECT Id, Name, Name__c, Year_Number__c, Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c,
                       Proposal__c, Proposal__r.Proposal_Id__c, Active_Status__c, Yearly_Installment_Status__c, Status__c, Reason__c,
                       Base_Installment_Amount__c, Additional_Amount_Total__c, Equipment_Amount__c, Travel_to_Meeting_Amount__c,
                       WOHI_Allowance_Amount__c,
                       Amount_Approved__c, Revised_Amount__c, Amount_Released__c, Spent_Amount__c, Unspent_Amount__c,
                       Quarters_Approved_Amount__c, Scheduled_Amount__c, Payment_Status__c, Full_Payment_Paid__c,
                       Carried_Forward_Amount__c, Previous_Year_s_Interest_Amount__c, Head_Wise_Yearly_Installment_Amount__c
                FROM Yearly_Installments__c
                WHERE Proposal__c = :proposalId
                ORDER BY Year_Number__c, Name
            ]) {
                YearlyInstallmentWrapper wrapper = new YearlyInstallmentWrapper();
                wrapper.id = yearly.Id;
                wrapper.information = new InformationWrapper(yearly);
                wrapper.distributionDetails = new DistributionWrapper(yearly);
                wrapper.financialSummary = new FinancialSummaryWrapper(yearly);
                wrapper.payments = new List<PaymentWrapper>();
                wrapper.expenses = new List<ExpenseWrapper>();
                yearById.put(yearly.Id, wrapper);
                response.yearlyInstallments.add(wrapper);
            }
            if (yearById.isEmpty()) {
                response.success = true;
                response.message = 'No yearly installments found for this proposal';
                return response;
            }
            Set<Id> yearIds = yearById.keySet();

            for (Payments__c payment : [
                SELECT Id, Name, Quarter__c, Quarter__r.Name, Quarter__r.FY_Quarter__c, Quarter__r.Financial_Year__c,
                       Quarter__r.Period_Start_Date__c, Quarter__r.Period_End_Date__c,
                       Amount__c, Yearly_Installment__c, Payment_Date__c, Status__c, UTR_Number__c, Payment_Mode__c, Approval_Status__c
                FROM Payments__c
                WHERE Yearly_Installment__c IN :yearIds
                ORDER BY Payment_Date__c ASC NULLS LAST, Name
            ]) {
                yearById.get(payment.Yearly_Installment__c).payments.add(new PaymentWrapper(payment));
            }

            for (Expense__c expense : [
                SELECT Id, Name, Quarter__c, Quarter__r.Name, Proposal__c, Proposal__r.Proposal_Id__c, Yearly_Installment__c,
                       Expense_Category__c, Type__c, Budget_Head__c, Payment_Mode__c, Paid_By__c,
                       Amount_INR__c, GST_Tax__c, Expense_Date__c, Invoice_Date__c, Invoice_Number__c, Invoice_Link__c,
                       Vendor_Name__c, Voucher_Number__c, Description__c, Document_Uploaded__c,
                       Bank_Account_Instrument_Details__c, Source_of_Interest__c, Interest_Amount__c,
                       Transaction_Type__c, Commitment_Status__c, Commitment_Amount__c, Commitment_Date__c, Commitment_Description__c,
                       Leave_Encashment__c, Rent_Free_Accommodation_Value__c, Employer_Contribution_NPS_PF__c, LTC__c,
                       Other_Irregular_Benefits__c, IA_Cap__c
                FROM Expense__c
                WHERE Yearly_Installment__c IN :yearIds
                ORDER BY Expense_Date__c ASC NULLS LAST, Name
            ]) {
                yearById.get(expense.Yearly_Installment__c).expenses.add(new ExpenseWrapper(expense));
            }

            response.success = true;
            response.message = 'Yearly installments retrieved successfully';
        } catch (Exception e) {
            return fail(response, 500, 'Error: ' + e.getMessage());
        }
        return response;
    }

    private static ResponseWrapper fail(ResponseWrapper response, Integer statusCode, String message) {
        RestContext.response.statusCode = statusCode;
        response.success = false;
        response.message = message;
        return response;
    }

    // ---------------------------------------------------------------- response shape

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public String proposalName;
        public String proposalNumber;
        public List<YearlyInstallmentWrapper> yearlyInstallments;
    }

    global class YearlyInstallmentWrapper {
        public Id id;
        public InformationWrapper information;
        public DistributionWrapper distributionDetails;
        public FinancialSummaryWrapper financialSummary;
        public List<PaymentWrapper> payments;
        public List<ExpenseWrapper> expenses;
    }

    // "Information" section of the record page
    global class InformationWrapper {
        public String name;
        public String periodName;
        public Decimal yearNumber;
        public Date startDate;
        public Date endDate;
        public Id proposalId;
        public String proposalNumber;
        public Boolean activeStatus;
        public String yearlyInstallmentStatus;
        public String status;
        public String reason;
        InformationWrapper(Yearly_Installments__c y) {
            name = y.Name;
            periodName = y.Name__c;
            yearNumber = y.Year_Number__c;
            startDate = y.Yearly_Installment_Start_Date__c;
            endDate = y.Yearly_Installment_End_Date__c;
            proposalId = y.Proposal__c;
            proposalNumber = y.Proposal__r == null ? null : y.Proposal__r.Proposal_Id__c;
            activeStatus = y.Active_Status__c;
            yearlyInstallmentStatus = y.Yearly_Installment_Status__c;
            status = y.Status__c;
            reason = y.Reason__c;
        }
    }

    // "Yearly Installment Distribution Details" section
    global class DistributionWrapper {
        public Decimal baseInstallmentAmount;
        public Decimal additionalAmountTotal;
        public Decimal equipmentAmount;
        public Decimal travelToMeetingAmount;
        public Decimal wohiAllowanceAmount;
        DistributionWrapper(Yearly_Installments__c y) {
            baseInstallmentAmount = y.Base_Installment_Amount__c;
            additionalAmountTotal = y.Additional_Amount_Total__c;
            equipmentAmount = y.Equipment_Amount__c;
            travelToMeetingAmount = y.Travel_to_Meeting_Amount__c;
            wohiAllowanceAmount = y.WOHI_Allowance_Amount__c;
        }
    }

    // "Financial Summary" section
    global class FinancialSummaryWrapper {
        public Decimal amountApproved;
        public Decimal revisedAmount;
        public Decimal amountReleased;
        public Decimal spentAmount;
        public Decimal unspentAmount;
        public Decimal quartersApprovedAmount;
        public Decimal scheduledAmount;
        public String paymentStatus;
        public Boolean fullPaymentPaid;
        public Decimal carriedForwardAmount;
        public Decimal previousYearInterestAmount;
        FinancialSummaryWrapper(Yearly_Installments__c y) {
            amountApproved = y.Head_Wise_Yearly_Installment_Amount__c;
            revisedAmount = y.Revised_Amount__c;
            amountReleased = y.Amount_Released__c;
            spentAmount = y.Spent_Amount__c;
            unspentAmount = y.Unspent_Amount__c;
            quartersApprovedAmount = y.Quarters_Approved_Amount__c;
            scheduledAmount = y.Scheduled_Amount__c;
            paymentStatus = y.Payment_Status__c;
            fullPaymentPaid = y.Full_Payment_Paid__c;
            carriedForwardAmount = y.Carried_Forward_Amount__c;
            previousYearInterestAmount = y.Previous_Year_s_Interest_Amount__c;
        }
    }

    global class PaymentWrapper {
        public Id id;
        public String name;
        public Id quarterId;
        public String quarterName;
        public String quarter;
        public String financialYear;
        public Date quarterStartDate;
        public Date quarterEndDate;
        public Decimal amount;
        public Id yearlyInstallmentId;
        public Datetime paymentDate;
        public String status;
        public String utrNumber;
        public String paymentMode;
        public String approvalStatus;
        PaymentWrapper(Payments__c p) {
            id = p.Id;
            name = p.Name;
            quarterId = p.Quarter__c;
            if (p.Quarter__r != null) {
                quarterName = p.Quarter__r.Name;
                quarter = p.Quarter__r.FY_Quarter__c;
                financialYear = p.Quarter__r.Financial_Year__c;
                quarterStartDate = p.Quarter__r.Period_Start_Date__c;
                quarterEndDate = p.Quarter__r.Period_End_Date__c;
            }
            amount = p.Amount__c;
            yearlyInstallmentId = p.Yearly_Installment__c;
            paymentDate = p.Payment_Date__c;
            status = p.Status__c;
            utrNumber = p.UTR_Number__c;
            paymentMode = p.Payment_Mode__c;
            approvalStatus = p.Approval_Status__c;
        }
    }

    global class ExpenseWrapper {
        public Id id;
        public String name;
        public Id quarterId;
        public String quarterName;
        public Id proposalId;
        public String proposalNumber;
        public Id yearlyInstallmentId;
        public String expenseCategory;
        public String type;
        public String budgetHead;
        public String paymentMode;
        public String paidBy;
        public Decimal amountInr;
        public Decimal gstTax;
        public Date expenseDate;
        public Date invoiceDate;
        public String invoiceNumber;
        public String invoiceLink;
        public String vendorName;
        public String voucherNumber;
        public String description;
        public Boolean documentUploaded;
        public String bankAccountInstrumentDetails;
        public String sourceOfInterest;
        public Decimal interestAmount;
        public String transactionType;
        public String commitmentStatus;
        public Decimal commitmentAmount;
        public Date commitmentDate;
        public String commitmentDescription;
        public Decimal leaveEncashment;
        public Decimal rentFreeAccommodationValue;
        public Decimal employerContributionNpsPf;
        public Decimal ltc;
        public Decimal otherIrregularBenefits;
        public Decimal iaCap;
        ExpenseWrapper(Expense__c e) {
            id = e.Id;
            name = e.Name;
            quarterId = e.Quarter__c;
            quarterName = e.Quarter__r == null ? null : e.Quarter__r.Name;
            proposalId = e.Proposal__c;
            proposalNumber = e.Proposal__r == null ? null : e.Proposal__r.Proposal_Id__c;
            yearlyInstallmentId = e.Yearly_Installment__c;
            expenseCategory = e.Expense_Category__c;
            type = e.Type__c;
            budgetHead = e.Budget_Head__c;
            paymentMode = e.Payment_Mode__c;
            paidBy = e.Paid_By__c;
            amountInr = e.Amount_INR__c;
            gstTax = e.GST_Tax__c;
            expenseDate = e.Expense_Date__c;
            invoiceDate = e.Invoice_Date__c;
            invoiceNumber = e.Invoice_Number__c;
            invoiceLink = e.Invoice_Link__c;
            vendorName = e.Vendor_Name__c;
            voucherNumber = e.Voucher_Number__c;
            description = e.Description__c;
            documentUploaded = e.Document_Uploaded__c;
            bankAccountInstrumentDetails = e.Bank_Account_Instrument_Details__c;
            sourceOfInterest = e.Source_of_Interest__c;
            interestAmount = e.Interest_Amount__c;
            transactionType = e.Transaction_Type__c;
            commitmentStatus = e.Commitment_Status__c;
            commitmentAmount = e.Commitment_Amount__c;
            commitmentDate = e.Commitment_Date__c;
            commitmentDescription = e.Commitment_Description__c;
            leaveEncashment = e.Leave_Encashment__c;
            rentFreeAccommodationValue = e.Rent_Free_Accommodation_Value__c;
            employerContributionNpsPf = e.Employer_Contribution_NPS_PF__c;
            ltc = e.LTC__c;
            otherIrregularBenefits = e.Other_Irregular_Benefits__c;
            iaCap = e.IA_Cap__c;
        }
    }
}