@IsTest
private class FinancePaymentReviewControllerTest {

    private static Proposal__c proposal;
    private static Yearly_Installments__c year;
    private static List<Payments__c> payments;

    private static void setup() {
        proposal = new Proposal__c(Total_Approved_Amount__c = 5000);
        insert proposal;
        year = new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 3000,
            Revised_Amount__c = 2500, Active_Status__c = true, Yearly_Installment_Start_Date__c = Date.today());
        insert year;
        payments = new List<Payments__c>{
            new Payments__c(Yearly_Installment__c = year.Id, Amount__c = 400, Status__c = 'Success', Payment_Mode__c = 'NEFT/RTGS',
                Payment_Date__c = Datetime.now().addDays(-2)),
            new Payments__c(Yearly_Installment__c = year.Id, Amount__c = 300, Status__c = 'Pending',
                Approval_Status__c = 'Reviewed by Financial Officer', Payment_Date__c = Datetime.now()),
            new Payments__c(Yearly_Installment__c = year.Id, Amount__c = 200, Status__c = 'Pending',
                Approval_Status__c = 'Reviewed by Financial Officer', Payment_Date__c = Datetime.now())
        };
        insert payments;
    }

    @IsTest
    static void paymentsShowTheYearsRevisedAmountAndASummaryOfTheYear() {
        setup();
        FinancePaymentReviewController.Result result = FinancePaymentReviewController.getPayments(proposal.Id);
        System.assertEquals(2, result.rows.size(), 'Only the payments waiting for the Finance Manager');
        System.assertEquals(2500, result.rows[0].revisedAmount, 'The Revised Amount of the year');

        System.assertEquals(1, result.years.size(), 'One yearly installment');
        FinancePaymentReviewController.YearSummary summary = result.years[0];
        System.assertEquals(2500, summary.revisedAmount);
        System.assertEquals(2, summary.pendingCount);
        System.assertEquals(500, summary.pendingAmount, 'Both payments of this review');
        System.assertEquals(summary.revisedAmount - summary.paidAmount - summary.inProcessAmount, summary.balanceAmount);
    }

    @IsTest
    static void revisedAmountFallsBackToHeadWiseThenAmountApproved() {
        setup();
        update new Yearly_Installments__c(Id = year.Id, Revised_Amount__c = null, Head_Wise_Yearly_Installment_Amount__c = 2800);
        System.assertEquals(2800, FinancePaymentReviewController.getPayments(proposal.Id).years[0].revisedAmount, 'Head Wise');
        update new Yearly_Installments__c(Id = year.Id, Head_Wise_Yearly_Installment_Amount__c = null);
        System.assertEquals(3000, FinancePaymentReviewController.getPayments(proposal.Id).years[0].revisedAmount, 'Amount Approved');
    }

    @IsTest
    static void emptyProposalAndPendingProposalsList() {
        System.assert(FinancePaymentReviewController.getPayments(null).rows.isEmpty());
        System.assert(FinancePaymentReviewController.getPendingProposals().isEmpty());
        setup();
        List<FinancePaymentReviewController.ProposalRow> rows = FinancePaymentReviewController.getPendingProposals();
        System.assertEquals(1, rows.size());
        System.assertEquals(2, rows[0].pendingCount);
        System.assertEquals(500, rows[0].pendingAmount);
    }

    @IsTest
    static void submitApprovesOrSendsBack() {
        setup();
        String json = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{ 'id' => payments[1].Id, 'decision' => 'Approved' },
            new Map<String, Object>{ 'id' => payments[2].Id, 'decision' => 'Re-Evaluate' }
        });
        FinancePaymentReviewController.submitPayments(proposal.Id, json);
        System.assertEquals('Reviewed by Finance Manager', [SELECT Approval_Status__c FROM Payments__c WHERE Id = :payments[1].Id].Approval_Status__c);
        System.assertEquals('Re-Evaluate', [SELECT Approval_Status__c FROM Payments__c WHERE Id = :payments[2].Id].Approval_Status__c);
    }

    @IsTest
    static void submitRefusesBadInput() {
        setup();
        try {
            FinancePaymentReviewController.submitPayments(proposal.Id, '');
            System.assert(false, 'Nothing to submit');
        } catch (AuraHandledException e) {
            System.assertEquals('Nothing to submit.', e.getMessage());
        }
        String notWaiting = JSON.serialize(new List<Map<String, Object>>{ new Map<String, Object>{ 'id' => payments[0].Id, 'decision' => 'Approved' } });
        try {
            FinancePaymentReviewController.submitPayments(proposal.Id, notWaiting);
            System.assert(false, 'Not waiting for the Finance Manager');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('not waiting'), e.getMessage());
        }
        String noDecision = JSON.serialize(new List<Map<String, Object>>{ new Map<String, Object>{ 'id' => payments[1].Id, 'decision' => 'Maybe' } });
        try {
            FinancePaymentReviewController.submitPayments(proposal.Id, noDecision);
            System.assert(false, 'Bad decision');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Choose Approved or Re-Evaluate'), e.getMessage());
        }
    }
}