@IsTest
private class CreateTransferFundAPITest {

    private static Yearly_Installments__c createYear(Id proposalId, Integer yearNumber, Date startDate, Boolean active) {
        Yearly_Installments__c year = new Yearly_Installments__c(
            Proposal__c = proposalId, Year_Number__c = yearNumber, Amount_Approved__c = 100000,
            Yearly_Installment_Start_Date__c = startDate, Active_Status__c = active
        );
        insert year;
        return year;
    }

    private static CreateTransferFundAPI.TransferFundResponse call(Map<String, Object> body) {
        RestRequest request = new RestRequest();
        request.requestURI = '/services/apexrest/CreateTransferFund/';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return CreateTransferFundAPI.createTransferFund();
    }

    private static Map<String, Object> validBody(Id proposalId) {
        return new Map<String, Object>{
            'proposalId' => proposalId,
            'From_Budget_Head__c' => 'Staff',
            'To_Budget_Head__c' => 'Materials and Consumables',
            'Amount_INR__c' => 50000,
            'Justification__c' => 'Transfer required due to increased travel expenses.'
        };
    }

    @IsTest
    static void mapsTheActiveYearAndCreatesTheTransfer() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        createYear(proposal.Id, 1, Date.today().addYears(-1), false);
        Yearly_Installments__c active = createYear(proposal.Id, 2, Date.today(), true);

        Map<String, Object> body = validBody(proposal.Id);
        body.put('Yearly_Installment__c', 'a2EC3000009MaMIMA0'); // ignored
        CreateTransferFundAPI.TransferFundResponse response = call(body);

        System.assertEquals(true, response.success, response.message);
        System.assertEquals(201, RestContext.response.statusCode);
        Transfer_Funds__c transfer = [
            SELECT Yearly_Installment__c, From_Budget_Head__c, To_Budget_Head__c, Amount_INR__c
            FROM Transfer_Funds__c WHERE Id = :response.transferFundId
        ];
        System.assertEquals(active.Id, transfer.Yearly_Installment__c);
        System.assertEquals('Staff', transfer.From_Budget_Head__c);
        System.assertEquals(50000, transfer.Amount_INR__c);
    }

    @IsTest
    static void usesTheLatestStartDateWhenSeveralAreActive() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        createYear(proposal.Id, 1, Date.today().addYears(-1), true);
        Yearly_Installments__c latest = createYear(proposal.Id, 2, Date.today(), true);

        CreateTransferFundAPI.TransferFundResponse response = call(validBody(proposal.Id));
        System.assertEquals(latest.Id, response.yearlyInstallmentId);
    }

    @IsTest
    static void failsWithoutAnActiveYear() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        createYear(proposal.Id, 1, Date.today(), false);

        CreateTransferFundAPI.TransferFundResponse response = call(validBody(proposal.Id));
        System.assertEquals(false, response.success);
        System.assertEquals(400, response.statusCode);
        System.assert(response.message.contains('No active yearly installment'));
        System.assertEquals(0, [SELECT COUNT() FROM Transfer_Funds__c]);
    }

    @IsTest
    static void validatesTheBody() {
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award');
        insert proposal;
        createYear(proposal.Id, 1, Date.today(), true);

        Map<String, Object> noProposal = validBody(proposal.Id);
        noProposal.remove('proposalId');
        System.assert(call(noProposal).message.contains('proposalId is required'));

        Map<String, Object> badProposal = validBody(proposal.Id);
        badProposal.put('proposalId', 'not-an-id');
        System.assert(call(badProposal).message.contains('not a valid Id'));

        Map<String, Object> wrongObject = validBody(proposal.Id);
        wrongObject.put('proposalId', UserInfo.getUserId());
        System.assert(call(wrongObject).message.contains('not a Proposal__c Id'));

        Map<String, Object> sameHeads = validBody(proposal.Id);
        sameHeads.put('To_Budget_Head__c', 'Staff');
        System.assert(call(sameHeads).message.contains('must be different'));

        Map<String, Object> badHead = validBody(proposal.Id);
        badHead.put('From_Budget_Head__c', 'Nonsense');
        System.assert(call(badHead).message.contains('Invalid From_Budget_Head__c'));

        Map<String, Object> badTo = validBody(proposal.Id);
        badTo.put('To_Budget_Head__c', 'Nonsense');
        System.assert(call(badTo).message.contains('Invalid To_Budget_Head__c'));

        Map<String, Object> noAmount = validBody(proposal.Id);
        noAmount.put('Amount_INR__c', 0);
        System.assert(call(noAmount).message.contains('greater than zero'));

        Map<String, Object> noReason = validBody(proposal.Id);
        noReason.put('Justification__c', ' ');
        System.assert(call(noReason).message.contains('Justification__c is required'));

        System.assertEquals(0, [SELECT COUNT() FROM Transfer_Funds__c]);
    }

    @IsTest
    static void rejectsInvalidJson() {
        RestRequest request = new RestRequest();
        request.requestURI = '/services/apexrest/CreateTransferFund/';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf('{not json');
        RestContext.request = request;
        RestContext.response = new RestResponse();
        CreateTransferFundAPI.TransferFundResponse response = CreateTransferFundAPI.createTransferFund();
        System.assertEquals(400, response.statusCode);
    }
}