@IsTest
private class GrantFundsSummaryAPITest {

    private static GrantFundsSummaryAPI.ResponseWrapper call(String proposalId) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/GrantFundsSummary/get';
        req.httpMethod = 'GET';
        if (proposalId != null) {
            req.addParameter('proposalId', proposalId);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return GrantFundsSummaryAPI.getGrantFundsSummary();
    }

    @IsTest
    static void missingProposalId_returnsError() {
        System.assertEquals(false, call(null).success);
    }

    @IsTest
    static void unknownProposal_returnsNotFound() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        Id staleId = prop.Id;
        delete prop;

        GrantFundsSummaryAPI.ResponseWrapper res = call(staleId);
        System.assertEquals(false, res.success);
        System.assertEquals('No Proposal found for the given proposalId.', res.message);
    }

    @IsTest
    static void splitsRowsByTypeAndUsesProposalTotals() {
        Proposal__c prop = new Proposal__c(
            Total_Transfer_Approved_Amount__c = 3800000,
            Total_Ring_Fenced_Approved_Amount__c = 5500000
        );
        insert prop;
        insert new List<Expense_Detail__c>{
            new Expense_Detail__c(Proposal__c = prop.Id, Type__c = 'Transferable', Budget_Head__c = 'Staff', Requested_Amount__c = 600, Approved_Amount__c = 500),
            new Expense_Detail__c(Proposal__c = prop.Id, Type__c = 'Transferable', Budget_Head__c = 'Equipment', Requested_Amount__c = 300, Approved_Amount__c = 300),
            new Expense_Detail__c(Proposal__c = prop.Id, Type__c = 'Ring Fenced', Budget_Head__c = 'WOHI Allowance', Requested_Amount__c = 80, Approved_Amount__c = 80),
            new Expense_Detail__c(Proposal__c = prop.Id, Budget_Head__c = 'Legacy untyped', Requested_Amount__c = 1, Approved_Amount__c = 1)
        };

        GrantFundsSummaryAPI.ResponseWrapper res = call(prop.Id);

        System.assertEquals(true, res.success);
        System.assertEquals('Transferable', res.transferableFunds.category);
        System.assertEquals(3800000, res.transferableFunds.totalApprovedAmount);
        System.assertEquals(2, res.transferableFunds.rows.size());
        System.assertEquals('Staff', res.transferableFunds.rows[0].budgetHead);
        System.assertEquals('Transferable', res.transferableFunds.rows[0].category);
        System.assertEquals(500, res.transferableFunds.rows[0].approvedAmount);

        System.assertEquals('Ring Fenced', res.ringFencedFunds.category);
        System.assertEquals(5500000, res.ringFencedFunds.totalApprovedAmount);
        System.assertEquals(1, res.ringFencedFunds.rows.size());
        System.assertEquals('WOHI Allowance', res.ringFencedFunds.rows[0].budgetHead);
    }
}