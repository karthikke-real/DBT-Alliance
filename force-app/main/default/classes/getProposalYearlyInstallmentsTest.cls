@IsTest
private class getProposalYearlyInstallmentsTest {

    private static Proposal__c proposal;
    private static Yearly_Installments__c year;

    private static void setup() {
        proposal = new Proposal__c();
        insert proposal;
        year = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 100000, Status__c = 'Reviewed by Finance Manager', Active_Status__c = true
        );
        insert year;
        insert new Payments__c(
            Yearly_Installment__c = year.Id, Amount__c = 1000, Status__c = 'Pending', Approval_Status__c = 'Reviewed by Financial Officer',
            Payment_Mode__c = 'NEFT/RTGS', UTR_Number__c = 'UTR1', Payment_Date__c = Datetime.now()
        );
        // an Expense needs a Quarter: use the one created for the year, else create it
        List<Quarter__c> quarters = [SELECT Id FROM Quarter__c WHERE Yearly_Installment__c = :year.Id LIMIT 1];
        if (quarters.isEmpty()) {
            quarters.add(new Quarter__c(
                Yearly_Installment__c = year.Id, Proposal__c = proposal.Id, Quarter_Number__c = 1, FY_Quarter__c = 'Q1',
                Financial_Year__c = '2026-27', Period_Start_Date__c = Date.today().addDays(-30), Period_End_Date__c = Date.today().addDays(60)
            ));
            insert quarters;
        }
        // expenses can only be reported against an Active quarter
        update new Quarter__c(Id = quarters[0].Id, Status__c = 'Active');
        insert new Expense__c(
            Quarter__c = quarters[0].Id,
            Yearly_Installment__c = year.Id, Proposal__c = proposal.Id, Amount_INR__c = 250, Expense_Date__c = Date.today(),
            Budget_Head__c = 'Staff', Type__c = 'Applicant', Payment_Mode__c = 'UPI', Invoice_Number__c = 'INV-1'
        );
    }

    private static getProposalYearlyInstallments.ResponseWrapper call(String proposalId) {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/getProposalYearlyInstallments';
        request.httpMethod = 'GET';
        if (proposalId != null) {
            request.addParameter('proposalId', proposalId);
        }
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return getProposalYearlyInstallments.getProposalYearlyInstallments();
    }

    @IsTest
    static void returnsTheYearWithItsSectionsPaymentsAndExpenses() {
        setup();
        getProposalYearlyInstallments.ResponseWrapper result = call(proposal.Id);
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(proposal.Id, result.proposalId);
        System.assertEquals(1, result.yearlyInstallments.size());
        getProposalYearlyInstallments.YearlyInstallmentWrapper row = result.yearlyInstallments[0];
        System.assertEquals(year.Id, row.id);
        System.assertEquals(1, row.information.yearNumber);
        System.assertEquals(true, row.information.activeStatus);
        System.assertEquals(proposal.Id, row.information.proposalId);
        System.assertEquals(1, row.payments.size());
        System.assertEquals(1000, row.payments[0].amount);
        System.assertEquals('Pending', row.payments[0].status);
        System.assertEquals('Reviewed by Financial Officer', row.payments[0].approvalStatus);
        System.assertEquals('UTR1', row.payments[0].utrNumber);
        System.assertEquals(year.Id, row.payments[0].yearlyInstallmentId);
        System.assertEquals(1, row.expenses.size());
        System.assertEquals(250, row.expenses[0].amountInr);
        System.assertEquals('Staff', row.expenses[0].budgetHead);
        System.assertEquals('INV-1', row.expenses[0].invoiceNumber);
        System.assertEquals(year.Id, row.expenses[0].yearlyInstallmentId);
        System.assertNotEquals(null, row.distributionDetails);
        System.assertNotEquals(null, row.financialSummary);
    }

    @IsTest
    static void aProposalWithoutYearsReturnsAnEmptyList() {
        Proposal__c empty = new Proposal__c();
        insert empty;
        getProposalYearlyInstallments.ResponseWrapper result = call(empty.Id);
        System.assertEquals(true, result.success);
        System.assertEquals(0, result.yearlyInstallments.size());
    }

    @IsTest
    static void rejectsMissingInvalidAndUnknownProposalIds() {
        getProposalYearlyInstallments.ResponseWrapper missing = call(null);
        System.assertEquals(false, missing.success);
        System.assertEquals(400, RestContext.response.statusCode);

        getProposalYearlyInstallments.ResponseWrapper invalid = call('not-an-id');
        System.assertEquals(false, invalid.success);
        System.assertEquals(400, RestContext.response.statusCode);

        Contact other = new Contact(LastName = 'Not a proposal');
        insert other;
        getProposalYearlyInstallments.ResponseWrapper wrongType = call(other.Id);
        System.assertEquals(false, wrongType.success);
        System.assertEquals(400, RestContext.response.statusCode);

        Proposal__c gone = new Proposal__c();
        insert gone;
        Id goneId = gone.Id;
        delete gone;
        getProposalYearlyInstallments.ResponseWrapper unknown = call(goneId);
        System.assertEquals(false, unknown.success);
        System.assertEquals(404, RestContext.response.statusCode);
    }
}