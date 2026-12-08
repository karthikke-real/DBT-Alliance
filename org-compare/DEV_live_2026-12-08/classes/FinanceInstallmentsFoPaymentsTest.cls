@IsTest
private class FinanceInstallmentsFoPaymentsTest {

    @IsTest
    static void awardProposalsWithPaymentsAreListedWithTheirCounts() {
        Proposal__c award = new Proposal__c(Proposal_Status__c = 'Award');
        Proposal__c notAward = new Proposal__c();
        insert new List<Proposal__c>{ award, notAward };
        Yearly_Installments__c awardYear = new Yearly_Installments__c(Proposal__c = award.Id, Year_Number__c = 1, Amount_Approved__c = 1000, Active_Status__c = true,
            Yearly_Installment_Start_Date__c = Date.today());
        Yearly_Installments__c otherYear = new Yearly_Installments__c(Proposal__c = notAward.Id, Year_Number__c = 1, Amount_Approved__c = 1000, Active_Status__c = true,
            Yearly_Installment_Start_Date__c = Date.today());
        insert new List<Yearly_Installments__c>{ awardYear, otherYear };
        insert new List<Payments__c>{
            new Payments__c(Yearly_Installment__c = awardYear.Id, Amount__c = 100, Status__c = 'Success', Payment_Mode__c = 'NEFT/RTGS', Payment_Date__c = Datetime.now().addDays(1)),
            new Payments__c(Yearly_Installment__c = awardYear.Id, Amount__c = 40, Status__c = 'Pending',
                Approval_Status__c = 'Reviewed by Financial Officer', Payment_Date__c = Datetime.now()),
            new Payments__c(Yearly_Installment__c = awardYear.Id, Amount__c = 10, Status__c = 'Pending',
                Approval_Status__c = 'Re-Evaluate', Payment_Date__c = Datetime.now()),
            new Payments__c(Yearly_Installment__c = otherYear.Id, Amount__c = 5, Status__c = 'Success', Payment_Date__c = Datetime.now())
        };

        List<FinanceInstallmentsController.FoPaymentRow> rows = FinanceInstallmentsController.getFoPaymentProposals();

        System.assertEquals(1, rows.size(), 'Only the Award proposal with payments is listed');
        FinanceInstallmentsController.FoPaymentRow row = rows[0];
        System.assertEquals(award.Id, row.proposalId);
        System.assertEquals(3, row.paymentCount);
        System.assertEquals(2, row.pendingCount);
        System.assertEquals(50, row.pendingAmount);
        System.assertEquals(1, row.reEvaluateCount);
        System.assertEquals(100, row.paidAmount);
        System.assertEquals('Success', row.latestPaymentStatus, 'Latest payment by Payment Date');
        System.assertEquals('NEFT/RTGS', row.latestPaymentMode);
    }

    @IsTest
    static void noPaymentsGivesAnEmptyList() {
        System.assert(FinanceInstallmentsController.getFoPaymentProposals().isEmpty());
    }

    @IsTest
    static void awardProposalWithoutGrantStatusIsPendingSoItCanBeReviewed() {
        Proposal__c blank = new Proposal__c(Proposal_Status__c = 'Award');
        Proposal__c withFm = new Proposal__c(Proposal_Status__c = 'Award', Grant_Status__c = 'Under Finance Manager');
        insert new List<Proposal__c>{ blank, withFm };
        Contact coordinator = new Contact(LastName = 'Coordinator');
        insert coordinator;
        insert new Applicant_Proposal_Association__c(Proposal__c = blank.Id, Contact__c = coordinator.Id, Is_Coordinator__c = true);
        insert new Yearly_Installments__c(Proposal__c = blank.Id, Year_Number__c = 1, Amount_Approved__c = 1000, Active_Status__c = true,
            Yearly_Installment_Start_Date__c = Date.today());

        Map<Id, FinanceInstallmentsController.ProposalRow> byId = new Map<Id, FinanceInstallmentsController.ProposalRow>();
        for (FinanceInstallmentsController.ProposalRow row : FinanceInstallmentsController.getAwardProposals()) {
            byId.put(row.proposalId, row);
        }
        System.assertEquals('Pending', byId.get(blank.Id).grantStatus, 'Blank Grant Status is treated as Pending');
        System.assertEquals('Pending', byId.get(blank.Id).foState);
        System.assertEquals('Coordinator', byId.get(blank.Id).applicantName);
        System.assertEquals('Under Finance Manager', byId.get(withFm.Id).grantStatus, 'A set status is kept');
    }
}