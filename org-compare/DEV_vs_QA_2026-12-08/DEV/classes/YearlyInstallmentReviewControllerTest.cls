@IsTest
private class YearlyInstallmentReviewControllerTest {

    private static Proposal__c proposal;
    private static List<Yearly_Installments__c> years;

    private static void setup() {
        proposal = new Proposal__c(Total_Approved_Amount__c = 1000);
        insert proposal;
        years = new List<Yearly_Installments__c>();
        for (Integer n = 1; n <= 2; n++) {
            years.add(new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = n, Amount_Approved__c = 500, Status__c = 'Draft',
                Yearly_Installment_Start_Date__c = Date.today().addYears(n - 1)));
        }
        insert years;
    }

    private static String rowsJson(Decimal first, Decimal second) {
        return JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{ 'id' => years[0].Id, 'revisedAmount' => first, 'status' => 'Approved' },
            new Map<String, Object>{ 'id' => years[1].Id, 'revisedAmount' => second, 'status' => 'Approved' }
        });
    }

    @IsTest
    static void loadsEveryYearWithTheProposalTotal() {
        setup();
        YearlyInstallmentReviewController.Result result = YearlyInstallmentReviewController.getDraftInstallments(proposal.Id);
        System.assertEquals(1000, result.totalApprovedAmount);
        System.assertEquals(2, result.rows.size());
        System.assertEquals(500, result.rows[0].revisedAmount, 'Revised starts at the approved amount');
        System.assert(YearlyInstallmentReviewController.getDraftInstallments(null).rows.isEmpty());
    }

    @IsTest
    static void amountApprovedShownIsTheHeadWiseAmountWhenThereIsOne() {
        setup();
        years[0].Head_Wise_Yearly_Installment_Amount__c = 600;
        years[1].Head_Wise_Yearly_Installment_Amount__c = 0;
        update years;
        YearlyInstallmentReviewController.Result result = YearlyInstallmentReviewController.getDraftInstallments(proposal.Id);
        System.assertEquals(600, result.rows[0].amountApproved, 'Head Wise amount, not the 500 Amount Approved');
        System.assertEquals(600, result.rows[0].revisedAmount, 'Revised starts at the shown amount');
        System.assertEquals(0, result.rows[1].amountApproved, 'A year with Head Wise 0 (year beyond 5) shows 0');
    }

    @IsTest
    static void yearsMayDifferAsLongAsTheTotalEqualsTotalApproved() {
        setup();
        // 700 is more than that year's 500 approved - allowed now, the total (1000) is what counts
        YearlyInstallmentReviewController.saveInstallments(proposal.Id, rowsJson(700, 300));
        System.assertEquals(700, [SELECT Revised_Amount__c FROM Yearly_Installments__c WHERE Id = :years[0].Id].Revised_Amount__c);
        System.assertEquals('Under Finance Manager', [SELECT Grant_Status__c FROM Proposal__c WHERE Id = :proposal.Id].Grant_Status__c);
    }

    @IsTest
    static void aTotalThatDiffersFromTotalApprovedIsRefused() {
        setup();
        try {
            YearlyInstallmentReviewController.saveInstallments(proposal.Id, rowsJson(500, 400));
            System.assert(false, 'Total 900 against 1000 must be refused');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('must equal the Total Approved Amount'), e.getMessage());
        }
        System.assertEquals(null, [SELECT Revised_Amount__c FROM Yearly_Installments__c WHERE Id = :years[0].Id].Revised_Amount__c, 'Nothing saved');
    }

    @IsTest
    static void aLockedYearCountsWithItsRevisedAmount() {
        setup();
        years[1].Status__c = 'Reviewed by Financial Officer';
        years[1].Revised_Amount__c = 200;
        update years[1];
        String onlyFirst = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{ 'id' => years[0].Id, 'revisedAmount' => 800, 'status' => 'Approved' }
        });
        YearlyInstallmentReviewController.saveInstallments(proposal.Id, onlyFirst);
        System.assertEquals(800, [SELECT Revised_Amount__c FROM Yearly_Installments__c WHERE Id = :years[0].Id].Revised_Amount__c);
    }

    @IsTest
    static void negativeAndUnapprovedRowsAreRefused() {
        setup();
        try {
            YearlyInstallmentReviewController.saveInstallments(proposal.Id, rowsJson(-1, 1001));
            System.assert(false, 'Negative revised amount');
        } catch (AuraHandledException e) {
            System.assertEquals('Revised Amount cannot be negative.', e.getMessage());
        }
        String draft = JSON.serialize(new List<Map<String, Object>>{
            new Map<String, Object>{ 'id' => years[0].Id, 'revisedAmount' => 500, 'status' => 'Draft' }
        });
        try {
            YearlyInstallmentReviewController.saveInstallments(proposal.Id, draft);
            System.assert(false, 'Draft row');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('must be Approved'), e.getMessage());
        }
        try {
            YearlyInstallmentReviewController.saveInstallments(proposal.Id, '');
            System.assert(false, 'Nothing to submit');
        } catch (AuraHandledException e) {
            System.assertEquals('Nothing to submit.', e.getMessage());
        }
    }
}