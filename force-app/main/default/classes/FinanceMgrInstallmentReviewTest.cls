@IsTest
private class FinanceMgrInstallmentReviewTest {

    private static Proposal__c proposal;
    private static List<Yearly_Installments__c> years;

    private static void setup() {
        proposal = new Proposal__c();
        insert proposal;
        years = new List<Yearly_Installments__c>{
            new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 1000, Status__c = 'Reviewed by Financial Officer'),
            new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 2, Amount_Approved__c = 1000, Status__c = 'Reviewed by Financial Officer')
        };
        insert years;
    }

    private static String rowsJson(String decisionOne, String decisionTwo) {
        return JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{ 'id' => years[0].Id, 'decision' => decisionOne, 'reason' => 'Check the amount' },
            new Map<String, Object>{ 'id' => years[1].Id, 'decision' => decisionTwo, 'reason' => 'Check the amount' }
        });
    }

    @IsTest
    static void amountApprovedShownIsTheHeadWiseAmountWithFallback() {
        setup();
        years[0].Head_Wise_Yearly_Installment_Amount__c = 1500;
        update years[0];
        List<FinanceMgrInstallmentReviewController.Row> rows = FinanceMgrInstallmentReviewController.getInstallments(proposal.Id).rows;
        System.assertEquals(1500, rows[0].amountApproved, 'Head Wise amount');
        System.assertEquals(1500, rows[0].revisedAmount, 'Revised starts at the shown amount');
        System.assertEquals(1000, rows[1].amountApproved, 'No Head Wise amount: falls back to Amount Approved');
    }

    @IsTest
    static void submit_allApprovedSetsGrantStatusAndInstallmentApprovalStatus() {
        setup();
        FinanceMgrInstallmentReviewController.submitInstallments(proposal.Id, rowsJson('Approved', 'Approved'));
        Proposal__c p = [SELECT Grant_Status__c, Installment_Approval_Status__c FROM Proposal__c WHERE Id = :proposal.Id];
        System.assertEquals('Finance Manager Approved', p.Grant_Status__c);
        System.assertEquals('Approved', p.Installment_Approval_Status__c);
        System.assertEquals(2, [SELECT COUNT() FROM Yearly_Installments__c WHERE Proposal__c = :proposal.Id AND Status__c = 'Reviewed by Finance Manager']);
    }

    @IsTest
    static void submit_reEvaluateLeavesInstallmentApprovalStatusAlone() {
        setup();
        FinanceMgrInstallmentReviewController.submitInstallments(proposal.Id, rowsJson('Approved', 'Re-Evaluate'));
        Proposal__c p = [SELECT Grant_Status__c, Installment_Approval_Status__c FROM Proposal__c WHERE Id = :proposal.Id];
        System.assertEquals('Re-Evaluate', p.Grant_Status__c);
        System.assertEquals(null, p.Installment_Approval_Status__c);
    }

    @IsTest
    static void submit_reEvaluateDoesNotClearAnExistingInstallmentApprovalStatus() {
        setup();
        update new Proposal__c(Id = proposal.Id, Installment_Approval_Status__c = 'Sent for Approval');
        FinanceMgrInstallmentReviewController.submitInstallments(proposal.Id, rowsJson('Re-Evaluate', 'Re-Evaluate'));
        System.assertEquals('Sent for Approval', [SELECT Installment_Approval_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Installment_Approval_Status__c);
    }

    @IsTest
    static void submit_reEvaluateNeedsAReason() {
        setup();
        String json = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{ 'id' => years[0].Id, 'decision' => 'Re-Evaluate', 'reason' => ' ' }
        });
        try {
            FinanceMgrInstallmentReviewController.submitInstallments(proposal.Id, json);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals(null, [SELECT Installment_Approval_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Installment_Approval_Status__c);
        }
    }

    @IsTest
    static void submit_onlyFinancialOfficerReviewedRecordsCanBeDecided() {
        setup();
        update new Yearly_Installments__c(Id = years[0].Id, Status__c = 'Reviewed by Finance Manager');
        try {
            FinanceMgrInstallmentReviewController.submitInstallments(proposal.Id, rowsJson('Approved', 'Approved'));
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals(null, [SELECT Installment_Approval_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Installment_Approval_Status__c);
        }
    }

    @IsTest
    static void getInstallments_returnsTheProposalsInstallments() {
        setup();
        System.assertEquals(2, FinanceMgrInstallmentReviewController.getInstallments(proposal.Id).rows.size());
    }
}