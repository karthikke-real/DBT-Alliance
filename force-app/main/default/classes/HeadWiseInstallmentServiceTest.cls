@IsTest
private class HeadWiseInstallmentServiceTest {

    private static Proposal__c proposal;

    private static void setup() {
        proposal = new Proposal__c();
        insert proposal;
        insert new List<Expense_Detail__c>{
            new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'Staff', Type__c = 'Transferable',
                Approved_Year1_Amount__c = 100, Approved_Year2_Amount__c = 200, Approved_Year3_Amount__c = 300,
                Requested_Year1_Amount__c = 120, Requested_Year2_Amount__c = 220),
            new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'Equipment', Type__c = 'Transferable',
                Approved_Year1_Amount__c = 10.5, Approved_Year3_Amount__c = 1000),
            new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'WOHI Allowance', Type__c = 'Ring Fenced',
                Approved_Year1_Amount__c = 5, Approved_Year5_Amount__c = 50)
        };
    }

    private static Map<Decimal, Decimal> headWiseByYear() {
        Map<Decimal, Decimal> result = new Map<Decimal, Decimal>();
        for (Yearly_Installments__c year : [
            SELECT Year_Number__c, Head_Wise_Yearly_Installment_Amount__c FROM Yearly_Installments__c WHERE Proposal__c = :proposal.Id
        ]) {
            result.put(year.Year_Number__c, year.Head_Wise_Yearly_Installment_Amount__c);
        }
        return result;
    }

    @IsTest
    static void applyToSumsApprovedYearOverAllHeads() {
        setup();
        List<Yearly_Installments__c> years = new List<Yearly_Installments__c>();
        for (Integer n = 1; n <= 6; n++) {
            years.add(new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = n, Amount_Approved__c = 1,
                Yearly_Installment_Start_Date__c = Date.today().addYears(n - 1)));
        }
        HeadWiseInstallmentService.applyTo(years);
        insert years;
        Map<Decimal, Decimal> byYear = headWiseByYear();
        System.assertEquals(115.5, byYear.get(1), 'Year 1 = Staff + Equipment + WOHI');
        System.assertEquals(200, byYear.get(2));
        System.assertEquals(1300, byYear.get(3));
        System.assertEquals(0, byYear.get(4));
        System.assertEquals(50, byYear.get(5));
        System.assertEquals(0, byYear.get(6), 'A year beyond 5 has no Approved Year column');
    }

    @IsTest
    static void changingAnExpenseDetailRefreshesExistingYears() {
        setup();
        insert new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 1,
            Yearly_Installment_Start_Date__c = Date.today());
        HeadWiseInstallmentService.recalculate(new Set<Id>{ proposal.Id });
        System.assertEquals(115.5, headWiseByYear().get(1));

        Expense_Detail__c staff = [SELECT Id FROM Expense_Detail__c WHERE Proposal__c = :proposal.Id AND Budget_Head__c = 'Staff'];
        update new Expense_Detail__c(Id = staff.Id, Approved_Year1_Amount__c = 400);
        System.assertEquals(415.5, headWiseByYear().get(1), 'Trigger refreshes the year when approved amounts change');

        delete staff;
        System.assertEquals(15.5, headWiseByYear().get(1));
    }

    @IsTest
    static void equipmentTravelWohiComeFromApprovedExpenseDetailYears() {
        setup();
        insert new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'Travel to Meeting', Type__c = 'Transferable',
            Approved_Year1_Amount__c = 7, Approved_Year2_Amount__c = 8);
        Map<String, List<Decimal>> heads = HeadWiseInstallmentService.extraHeadsByProposal(new Set<Id>{ proposal.Id }).get(proposal.Id);
        System.assertEquals(10.5, HeadWiseInstallmentService.headYearAmount(heads, HeadWiseInstallmentService.HEAD_EQUIPMENT, 1));
        System.assertEquals(1000, HeadWiseInstallmentService.headYearAmount(heads, HeadWiseInstallmentService.HEAD_EQUIPMENT, 3));
        System.assertEquals(8, HeadWiseInstallmentService.headYearAmount(heads, HeadWiseInstallmentService.HEAD_TRAVEL, 2));
        System.assertEquals(55, HeadWiseInstallmentService.headTotal(heads, HeadWiseInstallmentService.HEAD_WOHI), 'WOHI Year 1 + Year 5');
        System.assertEquals(0, HeadWiseInstallmentService.headYearAmount(heads, HeadWiseInstallmentService.HEAD_EQUIPMENT, 6), 'Year beyond 5');
        System.assertEquals(0, HeadWiseInstallmentService.headTotal(null, HeadWiseInstallmentService.HEAD_EQUIPMENT), 'No Expense Details');
        System.assertEquals(0, HeadWiseInstallmentService.headYearAmount(heads, 'Staff', 1), 'Other heads are not extras');
    }

    @IsTest
    static void yearAmountIsTheApprovedYearTotalAndZeroBeyondFive() {
        List<Decimal> perYear = new List<Decimal>{ 100, 200, 300, 0, 50 };
        System.assertEquals(100, HeadWiseInstallmentService.yearAmount(perYear, 1));
        System.assertEquals(50, HeadWiseInstallmentService.yearAmount(perYear, 5));
        System.assertEquals(0, HeadWiseInstallmentService.yearAmount(perYear, 6), 'Year 6 has no Approved Year column');
        System.assertEquals(0, HeadWiseInstallmentService.yearAmount(null, 1));
    }

    @IsTest
    static void proposalWithoutExpenseDetailsGetsZero() {
        proposal = new Proposal__c();
        insert proposal;
        List<Yearly_Installments__c> years = new List<Yearly_Installments__c>{
            new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 1,
                Yearly_Installment_Start_Date__c = Date.today())
        };
        HeadWiseInstallmentService.applyTo(years);
        System.assertEquals(0, years[0].Head_Wise_Yearly_Installment_Amount__c);
    }

    @IsTest
    static void requestedAmountsAreTotalledLikeTheApprovedOnes() {
        setup();
        insert new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 1,
            Yearly_Installment_Start_Date__c = Date.today());
        insert new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 6, Amount_Approved__c = 1,
            Yearly_Installment_Start_Date__c = Date.today().addYears(5));
        HeadWiseInstallmentService.recalculate(new Set<Id>{ proposal.Id });
        Map<Decimal, Decimal> requested = new Map<Decimal, Decimal>();
        for (Yearly_Installments__c year : [SELECT Year_Number__c, Head_Wise_Yearly_Installment_Requested__c FROM Yearly_Installments__c WHERE Proposal__c = :proposal.Id]) {
            requested.put(year.Year_Number__c, year.Head_Wise_Yearly_Installment_Requested__c);
        }
        System.assertEquals(120, requested.get(1), 'Requested Year 1 over all heads');
        System.assertEquals(0, requested.get(6), 'Year 6 has no Requested column');

        Expense_Detail__c staff = [SELECT Id FROM Expense_Detail__c WHERE Proposal__c = :proposal.Id AND Budget_Head__c = 'Staff'];
        update new Expense_Detail__c(Id = staff.Id, Requested_Year1_Amount__c = 500);
        for (Yearly_Installments__c year : [SELECT Head_Wise_Yearly_Installment_Requested__c FROM Yearly_Installments__c WHERE Proposal__c = :proposal.Id AND Year_Number__c = 1]) {
            System.assertEquals(500, year.Head_Wise_Yearly_Installment_Requested__c, 'Trigger refreshes when requested amounts change');
        }
    }
}