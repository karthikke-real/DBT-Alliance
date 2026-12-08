@IsTest
private class ProposalInstallmentsPaymentFlowTest {

    private static Yearly_Installments__c year;

    private static void setup() {
        Proposal__c proposal = new Proposal__c();
        insert proposal;
        year = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 100000, Status__c = 'Reviewed by Finance Manager', Active_Status__c = true
        );
        insert year;
        // Due_Amount__c = Revised Amount, else Amount Approved: make sure the year has 100000 to pay whatever the insert logic did to the approved amount
        update new Yearly_Installments__c(Id = year.Id, Revised_Amount__c = 100000);
    }

    private static Payments__c payment(Decimal amount, String status, String approvalStatus) {
        Payments__c p = new Payments__c(
            Yearly_Installment__c = year.Id, Amount__c = amount, Status__c = status, Approval_Status__c = approvalStatus,
            Payment_Mode__c = 'NEFT/RTGS', Payment_Date__c = Datetime.now()
        );
        insert p;
        return p;
    }

    private static Payments__c reload(Id paymentId) {
        return [SELECT Amount__c, Payment_Mode__c, UTR_Number__c, Status__c, Approval_Status__c FROM Payments__c WHERE Id = :paymentId];
    }

    private static void assertFails(String expected, Callable action) {
        try {
            action.call('run', null);
            System.assert(false, 'Expected the error: ' + expected);
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains(expected), e.getMessage());
        }
    }

    private class Run implements Callable {
        private String kind;
        private Id paymentId;
        private Decimal amount;
        private String mode;
        private String utr;
        private String status;
        Run(String kind, Id paymentId, Decimal amount, String mode, String utr, String status) {
            this.kind = kind; this.paymentId = paymentId; this.amount = amount; this.mode = mode; this.utr = utr; this.status = status;
        }
        public Object call(String action, Map<String, Object> args) {
            if (kind == 'resubmit') {
                return ProposalInstallmentsController.resubmitPayment(paymentId, amount, mode, utr, null);
            }
            return ProposalInstallmentsController.finalizePayment(paymentId, utr, status);
        }
    }

    @IsTest
    static void makePayment_underFoIsPendingAndReviewedByTheFinancialOfficer() {
        setup();
        Id foPayment = ProposalInstallmentsController.makePayment(year.Id, 100, 'NEFT/RTGS', null, null, 'Success', 'Reviewed by Financial Officer');
        Payments__c fo = reload(foPayment);
        System.assertEquals('Pending', fo.Status__c);
        System.assertEquals('Reviewed by Financial Officer', fo.Approval_Status__c);
        Id other = ProposalInstallmentsController.makePayment(year.Id, 100, 'NEFT/RTGS', 'UTR1', null, 'Success', null);
        Payments__c plain = reload(other);
        System.assertEquals('Success', plain.Status__c);
        System.assertEquals(null, plain.Approval_Status__c);
    }

    @IsTest
    static void getInstallments_returnsTheApprovalStatusOfEachPayment() {
        setup();
        payment(100, 'Pending', 'Re-Evaluate');
        ProposalInstallmentsController.Result result = ProposalInstallmentsController.getInstallments(year.Proposal__c);
        System.assertEquals('Re-Evaluate', result.years[0].payments[0].approvalStatus);
    }

    @IsTest
    static void resubmit_sendsTheSentBackPaymentToTheFinanceManagerAgain() {
        setup();
        Payments__c sentBack = payment(1000, 'Pending', 'Re-Evaluate');
        ProposalInstallmentsController.resubmitPayment(sentBack.Id, 2500, 'UPI', ' UTR9 ', null);
        Payments__c saved = reload(sentBack.Id);
        System.assertEquals(2500, saved.Amount__c);
        System.assertEquals('UPI', saved.Payment_Mode__c);
        System.assertEquals('UTR9', saved.UTR_Number__c);
        System.assertEquals('Pending', saved.Status__c);
        System.assertEquals('Reviewed by Financial Officer', saved.Approval_Status__c);
    }

    @IsTest
    static void resubmit_rejectsWrongApprovalStatusBadAmountAndOverpayment() {
        setup();
        Payments__c waiting = payment(1000, 'Pending', 'Reviewed by Financial Officer');
        Payments__c sentBack = payment(1000, 'Pending', 'Re-Evaluate');
        assertFails('sent back for Re-Evaluate', new Run('resubmit', waiting.Id, 1000, 'UPI', null, null));
        assertFails('greater than zero', new Run('resubmit', sentBack.Id, 0, 'UPI', null, null));
        assertFails('payment mode', new Run('resubmit', sentBack.Id, 1000, null, null, null));
        assertFails('more than what is left', new Run('resubmit', sentBack.Id, 999999, 'UPI', null, null));
        assertFails('Select a payment', new Run('resubmit', null, 1000, 'UPI', null, null));
        System.assertEquals('Re-Evaluate', reload(sentBack.Id).Approval_Status__c);
    }

    @IsTest
    static void finalize_setsStatusAndUtrOfAPaymentApprovedByTheFinanceManager() {
        setup();
        Payments__c approved = payment(1000, 'Pending', 'Reviewed by Finance Manager');
        ProposalInstallmentsController.finalizePayment(approved.Id, ' UTR77 ', 'Success');
        Payments__c saved = reload(approved.Id);
        System.assertEquals('Success', saved.Status__c);
        System.assertEquals('UTR77', saved.UTR_Number__c);
        System.assertEquals('Reviewed by Finance Manager', saved.Approval_Status__c, 'The Approval Status is not changed.');
        System.assertEquals(1000, saved.Amount__c);
    }

    @IsTest
    static void finalize_acceptsEveryStatusButSuccessNeedsAUtr() {
        setup();
        Payments__c approved = payment(1000, 'Pending', 'Reviewed by Finance Manager');
        assertFails('UTR number', new Run('finalize', approved.Id, null, null, null, 'Success'));
        ProposalInstallmentsController.finalizePayment(approved.Id, null, 'In Progress');
        System.assertEquals('In Progress', reload(approved.Id).Status__c);
        ProposalInstallmentsController.finalizePayment(approved.Id, null, 'Failed');
        System.assertEquals('Failed', reload(approved.Id).Status__c);
    }

    @IsTest
    static void finalize_rejectsOtherApprovalStatusesFinalPaymentsAndUnknownStatus() {
        setup();
        Payments__c waiting = payment(1000, 'Pending', 'Reviewed by Financial Officer');
        Payments__c done = payment(500, 'Success', 'Reviewed by Finance Manager');
        Payments__c approved = payment(700, 'Pending', 'Reviewed by Finance Manager');
        assertFails('reviewed by the Finance Manager', new Run('finalize', waiting.Id, null, null, 'U1', 'Success'));
        assertFails('already Success', new Run('finalize', done.Id, null, null, 'U1', 'Failed'));
        assertFails('payment status', new Run('finalize', approved.Id, null, null, 'U1', 'Bogus'));
        assertFails('payment status', new Run('finalize', approved.Id, null, null, 'U1', null));
        assertFails('Select a payment', new Run('finalize', null, null, null, 'U1', 'Success'));
        System.assertEquals('Pending', reload(approved.Id).Status__c);
    }
}