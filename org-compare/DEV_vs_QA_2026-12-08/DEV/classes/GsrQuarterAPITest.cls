@IsTest
private class GsrQuarterAPITest {

    private static Proposal__c proposal;
    private static List<Quarter__c> quarters;

    // Three quarters: one finished, one running, one in the future.
    private static void setup() {
        proposal = new Proposal__c();
        insert proposal;
        Yearly_Installments__c yi = new Yearly_Installments__c(Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 1200);
        insert yi;
        Date today = Date.today();
        quarters = new List<Quarter__c>{
            new Quarter__c(Yearly_Installment__c = yi.Id, Proposal__c = proposal.Id, Quarter_Number__c = 1, FY_Quarter__c = 'Q1', Financial_Year__c = '2026-27',
                Period_Start_Date__c = today.addMonths(-4), Period_End_Date__c = today.addMonths(-1)),
            new Quarter__c(Yearly_Installment__c = yi.Id, Proposal__c = proposal.Id, Quarter_Number__c = 2, FY_Quarter__c = 'Q2', Financial_Year__c = '2026-27',
                Period_Start_Date__c = today.addMonths(-1), Period_End_Date__c = today.addMonths(2)),
            new Quarter__c(Yearly_Installment__c = yi.Id, Proposal__c = proposal.Id, Quarter_Number__c = 3, FY_Quarter__c = 'Q3', Financial_Year__c = '2026-27',
                Period_Start_Date__c = today.addMonths(2), Period_End_Date__c = today.addMonths(5))
        };
        insert quarters;
    }

    private static GsrQuarterAPI.QuarterListResponse get(String proposalId) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/GsrQuarter/';
        req.httpMethod = 'GET';
        if (proposalId != null) {
            req.addParameter('proposalId', proposalId);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return GsrQuarterAPI.getQuarters();
    }

    private static GsrQuarterAPI.SaveResponse post(Map<String, Object> body) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/GsrQuarter/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return GsrQuarterAPI.saveExpense();
    }

    private static Map<String, Object> body(Id quarterId) {
        return new Map<String, Object>{
            'proposalId' => proposal.Id,
            'quarterId' => quarterId,
            'expense' => new Map<String, Object>{ 'Amount_INR__c' => 250, 'Expense_Date__c' => String.valueOf(Date.today()), 'Vendor_Name__c' => 'ABC' }
        };
    }

    @IsTest
    static void getRequiresProposalId() {
        System.assertEquals(false, get(null).success);
    }

    @IsTest
    static void getReturnsStartedQuartersOldestFirstAndDefaultsToCurrent() {
        setup();
        GsrQuarterAPI.QuarterListResponse res = get(proposal.Id);
        System.assertEquals(true, res.success);
        System.assertEquals(2, res.quarters.size());
        System.assertEquals(quarters[0].Id, res.quarters[0].id);
        System.assertEquals(quarters[1].Id, res.quarters[1].id);
        System.assertEquals(false, res.quarters[0].isCurrent);
        System.assertEquals(true, res.quarters[1].isCurrent);
        System.assertEquals(quarters[1].Id, res.defaultQuarterId);
        System.assert(res.quarters[0].label.startsWith('Q1 2026-27 ('), res.quarters[0].label);
    }

    @IsTest
    static void getDefaultsToLatestStartedWhenNoneIsCurrent() {
        setup();
        quarters[1].Period_End_Date__c = Date.today().addDays(-1);
        update quarters[1];
        System.assertEquals(quarters[1].Id, get(proposal.Id).defaultQuarterId);
    }

    @IsTest
    static void getReportsWhenThereAreNoStartedQuarters() {
        setup();
        delete [SELECT Id FROM Quarter__c WHERE Id IN :new List<Id>{ quarters[0].Id, quarters[1].Id }];
        GsrQuarterAPI.QuarterListResponse res = get(proposal.Id);
        System.assertEquals(true, res.success);
        System.assertEquals(0, res.quarters.size());
        System.assertEquals(null, res.defaultQuarterId);
    }

    @IsTest
    static void saveTagsTheChosenQuarterAndAllowsSeveralExpensesPerQuarter() {
        setup();
        GsrQuarterAPI.SaveResponse first = post(body(quarters[0].Id));
        GsrQuarterAPI.SaveResponse second = post(body(quarters[0].Id));
        System.assertEquals(true, first.success, first.message);
        System.assertEquals(true, second.success, second.message);
        System.assertEquals(2, [SELECT COUNT() FROM Expense__c WHERE Quarter__c = :quarters[0].Id AND Proposal__c = :proposal.Id]);
        // Spent_Amount__c is a roll-up of the expenses.
        System.assertEquals(500, [SELECT Spent_Amount__c FROM Quarter__c WHERE Id = :quarters[0].Id].Spent_Amount__c);
    }

    @IsTest
    static void saveRejectsAFutureQuarter() {
        setup();
        GsrQuarterAPI.SaveResponse res = post(body(quarters[2].Id));
        System.assertEquals(false, res.success);
        System.assert(res.message.contains('not started'), res.message);
        System.assertEquals(0, [SELECT COUNT() FROM Expense__c]);
    }

    @IsTest
    static void saveRejectsAQuarterOfAnotherProposal() {
        setup();
        Proposal__c other = new Proposal__c();
        insert other;
        Map<String, Object> req = body(quarters[0].Id);
        req.put('proposalId', other.Id);
        GsrQuarterAPI.SaveResponse res = post(req);
        System.assertEquals(false, res.success);
        System.assert(res.message.contains('does not belong'), res.message);
    }

    @IsTest
    static void saveValidatesInputs() {
        setup();
        Map<String, Object> noQuarter = body(null);
        System.assertEquals(false, post(noQuarter).success);

        Map<String, Object> noProposal = body(quarters[0].Id);
        noProposal.remove('proposalId');
        System.assertEquals(false, post(noProposal).success);

        Map<String, Object> badField = body(quarters[0].Id);
        ((Map<String, Object>) badField.get('expense')).put('Not_A_Field__c', 1);
        GsrQuarterAPI.SaveResponse res = post(badField);
        System.assertEquals(false, res.success);
        System.assert(res.message.contains('Unknown Expense__c field'), res.message);
    }

    @IsTest
    static void validatorOnlyChecksRowsWhoseQuarterChanged() {
        setup();
        Expense__c exp = new Expense__c(Proposal__c = proposal.Id, Quarter__c = quarters[0].Id, Amount_INR__c = 10);
        insert exp;
        exp.Amount_INR__c = 20;
        update exp;
        exp.Quarter__c = quarters[2].Id;
        Database.SaveResult sr = Database.update(exp, false);
        System.assertEquals(false, sr.isSuccess());
    }
}