// GrantStatementAPI and the Internship custom roll-up it reads.
@IsTest
private class GrantStatementAPITest {

    private static final String MCG = 'Multi_institutional_Collaborative_Grants_MCG';
    private static final String ECF = 'Early_Career_Fellowship_Basic_ECF';

    private static Proposal__c createProposal(String recordType) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Project_Title__c = 'Grant statement test', Total_Approved_Amount__c = 5000);
        insert proposal;
        return proposal;
    }

    private static void addApplicants(Id proposalId) {
        Account institute = new Account(Name = 'Lead Institute');
        insert institute;
        Contact lead = new Contact(FirstName = 'Leo', LastName = 'Lead', AccountId = institute.Id, Email = 'lead@example.invalid');
        Contact coordinator = new Contact(FirstName = 'Cora', LastName = 'Coord', Email = 'coord@example.invalid');
        insert new List<Contact>{ lead, coordinator };
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposalId, Contact__c = coordinator.Id, Type__c = 'Applicant',
                Is_Coordinator__c = true, Notify_through_Email__c = false),
            new Applicant_Proposal_Association__c(Proposal__c = proposalId, Contact__c = lead.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false)
        };
    }

    private static void addBudget(Id proposalId) {
        List<Expense_Detail__c> rows = new List<Expense_Detail__c>();
        for (String head : new List<String>{ 'Staff', 'Internship Training', 'Faculty Training', 'IA Salary', 'WOHI Allowance', 'WOHI Period Salary' }) {
            rows.add(new Expense_Detail__c(Proposal__c = proposalId, Budget_Head__c = head, Approved_Amount__c = 1000,
                Type__c = head.startsWith('WOHI') || head == 'IA Salary' ? 'Ring Fenced' : 'Transferable'));
        }
        insert rows;
    }

    private static Quarter__c createQuarter(Yearly_Installments__c installment) {
        Quarter__c quarter = new Quarter__c(Yearly_Installment__c = installment.Id, Proposal__c = installment.Proposal__c, Status__c = 'Active');
        insert quarter;
        return quarter;
    }

    private static Expense__c expense(Quarter__c quarter, String head, Decimal amount) {
        return new Expense__c(Quarter__c = quarter.Id, Proposal__c = quarter.Proposal__c, Type__c = 'Applicant',
            Budget_Head__c = head, Amount_INR__c = amount);
    }

    private static GrantStatementAPI.ResponseWrapper call(String proposalId) {
        RestRequest request = new RestRequest();
        if (proposalId != null) {
            request.params.put('proposalId', proposalId);
        }
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return GrantStatementAPI.getGrantStatement();
    }

    private static Set<String> heads(GrantStatementAPI.ResponseWrapper result) {
        Set<String> names = new Set<String>();
        for (GrantStatementAPI.FundRowWrapper row : result.transferableFunds.rows) {
            names.add(row.budgetHead);
        }
        for (GrantStatementAPI.FundRowWrapper row : result.ringFencedFunds.rows) {
            names.add(row.budgetHead);
        }
        return names;
    }

    private static Decimal internshipOf(Id installmentId) {
        return [SELECT Spent_Internship__c FROM Yearly_Installments__c WHERE Id = :installmentId].Spent_Internship__c;
    }

    @IsTest static void collaborativeStatement() {
        Proposal__c proposal = createProposal(MCG);
        addApplicants(proposal.Id);
        addBudget(proposal.Id);
        Yearly_Installments__c first = new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1,
            Revised_Amount__c = 1000, Carried_Forward_Amount__c = 200, Previous_Year_s_Interest_Amount__c = 30,
            Yearly_Installment_Start_Date__c = Date.newInstance(2026, 4, 1), Yearly_Installment_End_Date__c = Date.newInstance(2027, 3, 31));
        Yearly_Installments__c second = new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 2, Revised_Amount__c = 500);
        insert new List<Yearly_Installments__c>{ first, second };
        Quarter__c quarter = createQuarter(first);
        insert new List<Expense__c>{ expense(quarter, 'Internship', 150), expense(quarter, 'Faculty Training', 40) };

        GrantStatementAPI.ResponseWrapper result = call(proposal.Id);

        System.assertEquals(true, result.success, result.message);
        System.assertEquals(true, result.isCollaborative);
        System.assertEquals('Leo Lead', result.fellowName);
        System.assertEquals('Lead Institute', result.instituteName);
        System.assertEquals(5000, result.totalApprovedAmount);
        System.assertEquals(1500, result.totalGrantReceived);
        System.assertEquals(190, result.totalExpenditure);
        System.assertEquals(2, result.yearlyInstallments.size());
        GrantStatementAPI.YearlyInstallmentWrapper year = result.yearlyInstallments[0];
        System.assertEquals('01 Apr 2026 - 31 Mar 2027', year.period);
        System.assertEquals(1230, year.openingBalance);
        System.assertEquals(200, year.totalReceipts);
        System.assertEquals(190, year.totalSpend);
        System.assertEquals(10, year.balance);
        System.assertEquals(new Set<String>{ 'Staff', 'Internship Training', 'Faculty Training' }, heads(result));
        for (GrantStatementAPI.FundRowWrapper row : result.transferableFunds.rows) {
            if (row.budgetHead == 'Internship Training') {
                System.assertEquals(150, row.spentAmount);
                System.assertEquals(850, row.balanceAmount);
            } else if (row.budgetHead == 'Faculty Training') {
                System.assertEquals(40, row.spentAmount);
            }
        }
        System.assertEquals(150, result.headwiseOverallSpent.get('InternshipTraining'));
        System.assertEquals(40, result.headwiseOverallSpent.get('FacultyTraining'));
        System.assert(!result.headwiseOverallSpent.containsKey('IASalary'));
    }

    @IsTest static void fellowshipHidesTrainingHeadsAndShowsTheCoordinator() {
        Proposal__c proposal = createProposal(ECF);
        addApplicants(proposal.Id);
        addBudget(proposal.Id);

        GrantStatementAPI.ResponseWrapper result = call(proposal.Id);

        System.assertEquals(true, result.success, result.message);
        System.assertEquals(false, result.isCollaborative);
        System.assertEquals('Cora Coord', result.fellowName);
        System.assertEquals(new Set<String>{ 'Staff', 'IA Salary', 'WOHI Allowance', 'WOHI Period Salary' }, heads(result));
        System.assert(result.headwiseOverallSpent.containsKey('WOHIAllowance'));
        System.assert(!result.headwiseOverallSpent.containsKey('InternshipTraining'));
        System.assertEquals(0, result.yearlyInstallments.size());
        System.assertEquals(0, result.totalGrantReceived);
    }

    // Every key the response returns must have a help text, so a newly added key cannot be forgotten.
    private static void assertHelpFor(Map<String, Object> values, Map<String, Object> help, Set<String> without) {
        for (String key : values.keySet()) {
            if (!without.contains(key)) {
                System.assert(String.isNotBlank((String) help.get(key)), 'No help text for ' + key);
            }
        }
    }

    private static Map<String, Object> asMap(Object value) {
        return (Map<String, Object>) JSON.deserializeUntyped(JSON.serialize(value));
    }

    @IsTest static void everyKeyHasHelpText() {
        for (String recordType : new List<String>{ MCG, ECF }) {
            Proposal__c proposal = createProposal(recordType);
            addApplicants(proposal.Id);
            addBudget(proposal.Id);
            insert new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1, Revised_Amount__c = 10,
                Yearly_Installment_Start_Date__c = Date.newInstance(2026, 4, 1), Yearly_Installment_End_Date__c = Date.newInstance(2027, 3, 31));

            GrantStatementAPI.ResponseWrapper result = call(proposal.Id);

            System.assertEquals(true, result.success, result.message);
            Map<String, Object> help = asMap(result.helpText);
            assertHelpFor(asMap(result), help, new Set<String>{ 'success', 'message', 'helpText', 'yearlyInstallments',
                'ringFencedFunds', 'transferableFunds', 'headwiseOverallSpent' });
            assertHelpFor(asMap(result.yearlyInstallments[0]), (Map<String, Object>) help.get('yearlyInstallments'), new Set<String>());
            assertHelpFor(asMap(result.transferableFunds), (Map<String, Object>) help.get('transferableFunds'), new Set<String>{ 'rows' });
            assertHelpFor(asMap(result.ringFencedFunds), (Map<String, Object>) help.get('ringFencedFunds'), new Set<String>{ 'rows' });
            assertHelpFor(asMap(result.headwiseOverallSpent), (Map<String, Object>) help.get('headwiseOverallSpent'), new Set<String>());
            for (GrantStatementAPI.FundRowWrapper row : result.transferableFunds.rows) {
                assertHelpFor(asMap(row), (Map<String, Object>) help.get('fundRows'), new Set<String>{ 'spentAmountHelpText' });
                System.assert(String.isNotBlank(row.spentAmountHelpText), row.budgetHead);
            }
        }
    }

    // Remaining Balance = total approved - this year's spend - all earlier years' spend, per budget head
    @IsTest static void eachYearShowsExpenditureAndRemainingBalance() {
        Proposal__c proposal = createProposal(MCG);
        insert new List<Expense_Detail__c>{
            new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'Staff', Type__c = 'Transferable', Approved_Amount__c = 600),
            new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'Internship Training', Type__c = 'Transferable', Approved_Amount__c = 100),
            new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'Host Institution Salary', Type__c = 'Ring Fenced', Approved_Amount__c = 500),
            new Expense_Detail__c(Proposal__c = proposal.Id, Budget_Head__c = 'IA Salary', Type__c = 'Ring Fenced', Approved_Amount__c = 500)
        };
        List<Yearly_Installments__c> years = new List<Yearly_Installments__c>();
        for (Integer i = 1; i <= 4; i++) {
            years.add(new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = i));
        }
        insert years;
        List<Quarter__c> quarters = new List<Quarter__c>();
        for (Yearly_Installments__c year : years) {
            quarters.add(createQuarter(year));
        }
        insert new List<Expense__c>{
            expense(quarters[0], 'Staff', 100), expense(quarters[1], 'Staff', 150), expense(quarters[2], 'Staff', 50),
            expense(quarters[1], 'Internship', 40), expense(quarters[1], 'Host Institution Salary', 70)
        };

        GrantStatementAPI.ResponseWrapper result = call(proposal.Id);

        System.assertEquals(true, result.success, result.message);
        assertYears(result, 'Staff', new List<Decimal>{ 100, 150, 50, 0 }, new List<Decimal>{ 500, 350, 300, 300 });
        assertYears(result, 'Internship Training', new List<Decimal>{ 0, 40, 0, 0 }, new List<Decimal>{ 100, 60, 60, 60 });
        assertYears(result, 'Host Institution Salary', new List<Decimal>{ 0, 70, 0, 0 }, new List<Decimal>{ 500, 430, 430, 430 });
        // hidden for a Collaborative scheme in every year
        System.assertEquals(1, result.yearlyInstallments[0].ringFencedFunds.size());
        System.assertEquals(250, result.yearlyInstallments[2].transferableFunds.size() == 2
            ? yearRow(result.yearlyInstallments[2], 'Staff').previousYearsExpenditure : null);
        Map<String, Object> help = asMap(result.helpText);
        assertHelpFor(asMap(yearRow(result.yearlyInstallments[1], 'Staff')), (Map<String, Object>) help.get('yearlyFundRows'),
            new Set<String>{ 'expenditureHelpText' });
    }

    private static GrantStatementAPI.YearFundRowWrapper yearRow(GrantStatementAPI.YearlyInstallmentWrapper year, String head) {
        List<GrantStatementAPI.YearFundRowWrapper> rows = new List<GrantStatementAPI.YearFundRowWrapper>(year.transferableFunds);
        rows.addAll(year.ringFencedFunds);
        for (GrantStatementAPI.YearFundRowWrapper row : rows) {
            if (row.budgetHead == head) {
                return row;
            }
        }
        return null;
    }

    private static void assertYears(GrantStatementAPI.ResponseWrapper result, String head, List<Decimal> spent, List<Decimal> remaining) {
        for (Integer i = 0; i < spent.size(); i++) {
            GrantStatementAPI.YearFundRowWrapper row = yearRow(result.yearlyInstallments[i], head);
            System.assertEquals(spent[i], row.expenditure, head + ' year ' + (i + 1));
            System.assertEquals(remaining[i], row.remainingBalance, head + ' year ' + (i + 1));
        }
    }

    @IsTest static void badRequests() {
        System.assertEquals('proposalId is required.', call(null).message);
        Proposal__c proposal = createProposal(ECF);
        delete proposal;
        System.assertEquals('No Proposal found for the given proposalId.', call(proposal.Id).message);
        System.assertEquals(false, call('not-an-id').success);
    }

    @IsTest static void internshipRollupFollowsExpensesAndQuarters() {
        Proposal__c proposal = createProposal(MCG);
        Yearly_Installments__c installment = new Yearly_Installments__c(Proposal__c = proposal.Id);
        insert installment;
        Quarter__c first = createQuarter(installment);
        Quarter__c second = createQuarter(installment);
        Expense__c one = expense(first, 'Internship', 100);
        Expense__c two = expense(second, 'Internship', 60);
        insert new List<Expense__c>{ one, two, expense(first, 'Faculty Training', 999) };
        System.assertEquals(160, internshipOf(installment.Id));

        update new Expense__c(Id = one.Id, Amount_INR__c = 300);
        System.assertEquals(360, internshipOf(installment.Id));

        delete one;
        System.assertEquals(60, internshipOf(installment.Id));

        undelete one;
        System.assertEquals(360, internshipOf(installment.Id));

        delete second;
        System.assertEquals(300, internshipOf(installment.Id));
    }
}