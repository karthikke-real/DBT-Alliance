@IsTest
private class HostInstitutionSalaryExpensesAPITest {

    private static HostInstitutionSalaryExpensesAPI.ExpensesResponse call(String proposalId) {
        RestRequest request = new RestRequest();
        request.requestURI = '/services/apexrest/HostInstitutionSalaryExpenses/';
        request.httpMethod = 'GET';
        if (proposalId != null) {
            request.params.put('proposalId', proposalId);
        }
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return HostInstitutionSalaryExpensesAPI.getExpenses();
    }

    private static Expense__c expense(Id proposalId, Id yearId, Id quarterId, Decimal amount, String head, String type) {
        return new Expense__c(
            Proposal__c = proposalId, Yearly_Installment__c = yearId, Quarter__c = quarterId,
            Expense_Date__c = Date.today(), Amount_INR__c = amount, Budget_Head__c = head, Type__c = type
        );
    }

    @IsTest
    static void groupsHostSalaryExpensesByYearAndQuarter() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        Yearly_Installments__c year1 = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 100000, Yearly_Installment_Start_Date__c = Date.today().addYears(-1)
        );
        Yearly_Installments__c year2 = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 2, Amount_Approved__c = 100000, Yearly_Installment_Start_Date__c = Date.today()
        );
        insert new List<Yearly_Installments__c>{ year2, year1 };

        Date today = Date.today();
        Quarter__c y1q1 = new Quarter__c(Yearly_Installment__c = year1.Id, Proposal__c = proposal.Id, Quarter_Number__c = 1,
            Status__c = 'Active', FY_Quarter__c = 'Q1', Financial_Year__c = '2025-26', Period_Start_Date__c = today.addMonths(-14), Period_End_Date__c = today.addMonths(-11));
        Quarter__c y1q2 = new Quarter__c(Yearly_Installment__c = year1.Id, Proposal__c = proposal.Id, Quarter_Number__c = 2,
            Status__c = 'Active', FY_Quarter__c = 'Q2', Financial_Year__c = '2025-26', Period_Start_Date__c = today.addMonths(-11), Period_End_Date__c = today.addMonths(-8));
        Quarter__c y2q1 = new Quarter__c(Yearly_Installment__c = year2.Id, Proposal__c = proposal.Id, Quarter_Number__c = 1,
            Status__c = 'Active', FY_Quarter__c = 'Q1', Financial_Year__c = '2026-27', Period_Start_Date__c = today.addMonths(-2), Period_End_Date__c = today.addMonths(1));
        insert new List<Quarter__c>{ y2q1, y1q2, y1q1 };

        List<Expense__c> expenses = new List<Expense__c>{
            expense(proposal.Id, year2.Id, y2q1.Id, 300, 'Host Institution Salary', 'Host'),
            expense(proposal.Id, year1.Id, y1q2.Id, 100, 'Host Institution Salary', 'Host'),
            expense(proposal.Id, year1.Id, y1q1.Id, 50, 'Host Institution Salary', 'Host'),
            expense(proposal.Id, year1.Id, y1q1.Id, 25, 'Host Institution Salary', 'Host'),
            expense(proposal.Id, year1.Id, y1q1.Id, 999, 'Staff', 'Host'),
            expense(proposal.Id, year1.Id, y1q1.Id, 888, 'Host Institution Salary', 'Applicant'),
            // year left blank -> taken from the quarter
            expense(proposal.Id, null, y2q1.Id, 7, 'Host Institution Salary', 'Host')
        };
        insert expenses;

        HostInstitutionSalaryExpensesAPI.ExpensesResponse response = call(proposal.Id);

        System.assertEquals(true, response.success, response.message);
        System.assertEquals(5, response.expenseCount);
        System.assertEquals(482, response.totalAmount);
        System.assertEquals(2, response.years.size());
        System.assertEquals(1, response.years[0].yearNumber);
        System.assertEquals(175, response.years[0].totalAmount);
        System.assertEquals(2, response.years[1].yearNumber);
        System.assertEquals(307, response.years[1].totalAmount);
        // quarters in quarter-number order, expenses inside them
        System.assertEquals(2, response.years[0].quarters.size());
        System.assertEquals(1, response.years[0].quarters[0].quarterNumber);
        System.assertEquals(75, response.years[0].quarters[0].totalAmount);
        System.assertEquals(2, response.years[0].quarters[0].expenses.size());
        System.assertEquals(2, response.years[0].quarters[1].quarterNumber);
        System.assertEquals(2, response.years[1].quarters[0].expenses.size());
    }

    @IsTest
    static void emptyWhenNoMatchingExpenses() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        HostInstitutionSalaryExpensesAPI.ExpensesResponse response = call(proposal.Id);
        System.assertEquals(true, response.success);
        System.assertEquals(0, response.expenseCount);
        System.assert(response.years.isEmpty());
    }

    @IsTest
    static void validatesProposalId() {
        System.assertEquals(400, call(null).statusCode);
        System.assertEquals(400, call('not-an-id').statusCode);
        System.assertEquals(400, call(UserInfo.getUserId()).statusCode);
    }
}