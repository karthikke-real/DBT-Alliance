@IsTest
private class ProposalQuarterScheduleTest {

    private static Yearly_Installments__c yearly(Decimal amount, Date start) {
        return new Yearly_Installments__c(
            Year_Number__c = 1,
            Amount_Approved__c = amount,
            Yearly_Installment_Start_Date__c = start
        );
    }

    @IsTest
    static void financialYearStartPicksTheYearContainingTheDate() {
        System.assertEquals(Date.newInstance(2026, 4, 1), ProposalInstallmentHandler.financialYearStart(Date.newInstance(2026, 11, 10), 4));
        System.assertEquals(Date.newInstance(2026, 4, 1), ProposalInstallmentHandler.financialYearStart(Date.newInstance(2027, 2, 20), 4));
        System.assertEquals(Date.newInstance(2026, 4, 1), ProposalInstallmentHandler.financialYearStart(Date.newInstance(2026, 4, 1), 4));
        System.assertEquals(Date.newInstance(2025, 4, 1), ProposalInstallmentHandler.financialYearStart(Date.newInstance(2026, 3, 31), 4));
    }

    @IsTest
    static void financialYearLabelFormats() {
        System.assertEquals('2026-27', ProposalInstallmentHandler.financialYearLabel(Date.newInstance(2026, 4, 1), 4));
        System.assertEquals('2099-00', ProposalInstallmentHandler.financialYearLabel(Date.newInstance(2099, 4, 1), 4));
        System.assertEquals('2026', ProposalInstallmentHandler.financialYearLabel(Date.newInstance(2026, 1, 1), 1));
    }

    @IsTest
    static void cyclicYearGetsFourQuartersThatAddUp() {
        List<Quarter__c> qs = ProposalInstallmentHandler.buildQuarters(yearly(1000000.01, Date.newInstance(2026, 4, 1)), false, 4);
        System.assertEquals(4, qs.size());
        Decimal total = 0;
        for (Quarter__c q : qs) {
            total += q.Approved_Amount__c;
        }
        System.assertEquals(1000000.01, total);
        System.assertEquals('Q1', qs[0].FY_Quarter__c);
        System.assertEquals('Q4', qs[3].FY_Quarter__c);
        System.assertEquals('2026-27', qs[0].Financial_Year__c);
        System.assertEquals(Date.newInstance(2026, 4, 1), qs[0].Period_Start_Date__c);
        System.assertEquals(Date.newInstance(2026, 6, 30), qs[0].Period_End_Date__c);
        System.assertEquals(Date.newInstance(2027, 1, 1), qs[3].Period_Start_Date__c);
        System.assertEquals(Date.newInstance(2027, 3, 31), qs[3].Period_End_Date__c);
    }

    @IsTest
    static void nonCyclicYearGetsOneAnnualRecord() {
        List<Quarter__c> qs = ProposalInstallmentHandler.buildQuarters(yearly(500000, Date.newInstance(2026, 4, 1)), true, 4);
        System.assertEquals(1, qs.size());
        System.assertEquals('Annual', qs[0].FY_Quarter__c);
        System.assertEquals(500000, qs[0].Approved_Amount__c);
        System.assertEquals(Date.newInstance(2027, 3, 31), qs[0].Period_End_Date__c);
    }

    private static Proposal__c proposalWithScheme(String installmentType, Decimal duration, Integer firstInstallmentAfter) {
        Scheme__c scheme = new Scheme__c();
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id, Duration__c = duration);
        insert item;
        Yearly_Schemes__c ys = new Yearly_Schemes__c(
            Installment_Type__c = installmentType,
            Is_Active__c = true,
            First_Installment_After__c = firstInstallmentAfter,
            Scheme_Items__c = item.Id
        );
        insert ys;
        Proposal__c prop = new Proposal__c(Yearly_Scheme__c = ys.Id);
        insert prop;
        return prop;
    }

    // Award always stamps today as the Award Date, so a grant start on 1 April (the first day of a financial year,
    // which keeps the number of Yearly Installments the same on any run date) is reached through the scheme's days.
    private static Integer daysToNextAprilFirst() {
        Date aprilFirst = Date.newInstance(Date.today().year(), 4, 1);
        if (aprilFirst < Date.today()) {
            aprilFirst = aprilFirst.addYears(1);
        }
        return Date.today().daysBetween(aprilFirst);
    }

    private static void award(Proposal__c prop, Decimal amount) {
        prop.Proposal_Status__c = 'Award';
        prop.Total_Approved_Amount__c = amount;
        update prop;
    }

    @IsTest
    static void awardCreatesYearlyAndQuarterRecordsForCyclicScheme() {
        Proposal__c prop = proposalWithScheme('Cyclic', 2, daysToNextAprilFirst());
        // The quarters' Approved Amount comes from the Expense Detail Approved Year amounts.
        insert new Expense_Detail__c(Proposal__c = prop.Id, Budget_Head__c = 'Staff', Type__c = 'Transferable',
            Approved_Year1_Amount__c = 1200000, Approved_Year2_Amount__c = 1200000);
        Test.startTest();
        award(prop, 2400000);
        Test.stopTest();

        List<Yearly_Installments__c> years = [
            SELECT Year_Number__c, Amount_Approved__c, Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c,
                   (SELECT Quarter_Number__c, Approved_Amount__c, Proposal__c FROM Quarters__r ORDER BY Quarter_Number__c)
            FROM Yearly_Installments__c WHERE Proposal__c = :prop.Id ORDER BY Year_Number__c
        ];
        System.assertEquals(2, years.size());
        System.assertEquals(1200000, years[0].Amount_Approved__c);
        System.assertEquals(4, years[0].Quarters__r.size());
        System.assertEquals(300000, years[0].Quarters__r[0].Approved_Amount__c);
        System.assertEquals(prop.Id, years[0].Quarters__r[0].Proposal__c);
        System.assertEquals(4, years[0].Yearly_Installment_Start_Date__c.month());
        System.assertEquals(1, years[0].Yearly_Installment_Start_Date__c.day());
        System.assertEquals(years[0].Yearly_Installment_Start_Date__c.addYears(1), years[1].Yearly_Installment_Start_Date__c);
        System.assertEquals(years[1].Yearly_Installment_Start_Date__c.addDays(-1), years[0].Yearly_Installment_End_Date__c);
        System.assertEquals(8, [SELECT COUNT() FROM Quarter__c WHERE Proposal__c = :prop.Id]);
        // 8 grant quarters, each with its scheduled release (Quarterly cycle by default); no Installment records any more.
        System.assertEquals(8, [SELECT COUNT() FROM Quarter__c WHERE Proposal__c = :prop.Id AND Scheduled_Release_Amount__c > 0]);
    }

    @IsTest
    static void awardCreatesOneAnnualRecordPerYearForNonCyclicScheme() {
        Proposal__c prop = proposalWithScheme('Non Cyclic', 3, 0);
        Test.startTest();
        award(prop, 3000000);
        Test.stopTest();

        System.assertEquals(3, [SELECT COUNT() FROM Yearly_Installments__c WHERE Proposal__c = :prop.Id]);
        List<Quarter__c> qs = [SELECT FY_Quarter__c, Approved_Amount__c FROM Quarter__c WHERE Proposal__c = :prop.Id];
        System.assertEquals(3, qs.size());
        System.assertEquals('Annual', qs[0].FY_Quarter__c);
        System.assertEquals(1000000, qs[0].Approved_Amount__c);
    }

    /* ON HOLD: these tested the old createInstallmentsOnAward, which is now commented out.
    // The pre-existing Installment__c schedule is still in the class; ProposalTrigger now runs the
    // Quarter schedule first, so exercise the old method directly (as an already-awarded proposal).
    private static Proposal__c awardedProposal(String installmentType, String cycleType, Decimal duration, Decimal amount) {
        Scheme__c scheme = new Scheme__c();
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id, Duration__c = duration);
        insert item;
        Yearly_Schemes__c ys = new Yearly_Schemes__c(
            Installment_Type__c = installmentType,
            Cycle_Type__c = cycleType,
            Is_Active__c = true,
            First_Installment_After__c = 10,
            Scheme_Items__c = item.Id
        );
        insert ys;
        Proposal__c prop = new Proposal__c(
            Yearly_Scheme__c = ys.Id, Proposal_Status__c = 'Award', Total_Approved_Amount__c = amount
        );
        insert prop;
        return prop;
    }

    private static void runLegacySchedule(Proposal__c prop) {
        Proposal__c before = new Proposal__c(Id = prop.Id, Proposal_Status__c = 'Draft', Total_Approved_Amount__c = null);
        ProposalInstallmentHandler.createInstallmentsOnAward(
            new List<Proposal__c>{ prop }, new Map<Id, Proposal__c>{ prop.Id => before }
        );
    }

    @IsTest
    static void legacyScheduleBuildsQuarterlyInstallments() {
        Proposal__c prop = awardedProposal('Cyclic', 'Quarterly', 2, 2400000);
        runLegacySchedule(prop);
        System.assertEquals(2, [SELECT COUNT() FROM Yearly_Installments__c WHERE Proposal__c = :prop.Id]);
        System.assertEquals(8, [SELECT COUNT() FROM Installment__c WHERE Yearly_Installment__r.Proposal__c = :prop.Id]);
    }

    @IsTest
    static void legacyScheduleBuildsOneInstallmentPerYearForNonCyclic() {
        Proposal__c prop = awardedProposal('Non Cyclic', null, 3, 3000000);
        runLegacySchedule(prop);
        System.assertEquals(3, [SELECT COUNT() FROM Installment__c WHERE Yearly_Installment__r.Proposal__c = :prop.Id]);
    }

    @IsTest
    static void legacyScheduleSkipsProposalThatAlreadyHasASchedule() {
        Proposal__c prop = awardedProposal('Cyclic', 'Monthly', 1, 1200000);
        runLegacySchedule(prop);
        runLegacySchedule(prop);
        System.assertEquals(1, [SELECT COUNT() FROM Yearly_Installments__c WHERE Proposal__c = :prop.Id]);
        System.assertEquals(12, [SELECT COUNT() FROM Installment__c WHERE Yearly_Installment__r.Proposal__c = :prop.Id]);
    }
    */
}