@IsTest
private class GrantApplicationSummaryAPITest {

    private static GrantApplicationSummaryAPI.ResponseWrapper call(String proposalId) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/GrantApplicationSummary/get';
        req.httpMethod = 'GET';
        if (proposalId != null) {
            req.addParameter('proposalId', proposalId);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return GrantApplicationSummaryAPI.getGrantApplicationSummary();
    }

    @IsTest
    static void missingProposalId_returnsError() {
        GrantApplicationSummaryAPI.ResponseWrapper res = call(null);
        System.assertEquals(false, res.success);
    }

    @IsTest
    static void unknownProposal_returnsNotFound() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        Id staleId = prop.Id;
        delete prop;

        GrantApplicationSummaryAPI.ResponseWrapper res = call(staleId);
        System.assertEquals(false, res.success);
        System.assertEquals('No Proposal found for the given proposalId.', res.message);
    }

    @IsTest
    static void submissionDate_fallsBackToApplicationDate() {
        Proposal__c prop = new Proposal__c(
            Application_Date__c = Date.newInstance(2024, 3, 1),
            Total_Approved_Amount__c = 4300000
        );
        insert prop;

        GrantApplicationSummaryAPI.ResponseWrapper res = call(prop.Id);
        System.assertEquals(true, res.success);
        System.assertEquals(prop.Id, res.proposalId);
        System.assertEquals(Date.newInstance(2024, 3, 1), res.submissionDate);
        System.assertEquals(4300000, res.grantValue);
    }

    @IsTest
    static void submissionDate_prefersFinalSubmissionDate() {
        Proposal__c prop = new Proposal__c(
            Application_Date__c = Date.newInstance(2024, 3, 1),
            Final_Submission_Date__c = Date.newInstance(2024, 3, 20)
        );
        insert prop;

        GrantApplicationSummaryAPI.ResponseWrapper res = call(prop.Id);
        System.assertEquals(Date.newInstance(2024, 3, 20), res.submissionDate);
    }
}