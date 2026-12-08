@isTest
private class ProposalDatesAPITest {

    private static ProposalDatesAPI.ResponseWrapper callGet(String proposalId) {
        RestRequest req = new RestRequest();
        if (proposalId != null) {
            req.params.put('proposalId', proposalId);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return ProposalDatesAPI.getDates();
    }

    @isTest
    static void returnsTheProposalDates() {
        Proposal__c proposal = new Proposal__c(
            Requested_Start_Date__c = Date.newInstance(2026, 10, 1),
            Proposed_Start_Date__c = Date.newInstance(2026, 11, 1),
            Reason_for_Proposed_Date_Change_Remarks__c = 'Visa delay'
        );
        insert proposal;

        ProposalDatesAPI.ResponseWrapper res = callGet(proposal.Id);
        System.assertEquals(true, res.success, res.message);
        System.assertEquals(proposal.Id, res.proposalId);
        System.assertEquals(Date.newInstance(2026, 11, 1), res.proposedStartDate);
        System.assertEquals(Date.newInstance(2026, 10, 1), res.requestedStartDate);
        System.assertEquals('Visa delay', res.reasonForProposedDateChange);
        System.assertEquals(null, res.requestedDateApprovalStatus);
    }

    @isTest
    static void returnsTheApplicantHostAssociationPreferringActive() {
        Proposal__c proposal = new Proposal__c();
        insert proposal;
        System.assertEquals(null, callGet(proposal.Id).applicantHostAssociation, 'no AHA yet');

        Account host = new Account(Name = 'Test Host');
        insert host;
        Applicant_Host_Association__c active = new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = host.Id, Status__c = 'Active');
        insert active;
        Applicant_Host_Association__c inactive = new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = host.Id, Status__c = 'Inactive');
        insert inactive;

        ProposalDatesAPI.ResponseWrapper res = callGet(proposal.Id);
        System.assertEquals(true, res.success, res.message);
        System.assertEquals(active.Id, res.applicantHostAssociation.ahaId);
        System.assertEquals('Active', res.applicantHostAssociation.status);
        System.assertEquals(host.Id, res.applicantHostAssociation.hostAccountId);
        System.assertEquals('Test Host', res.applicantHostAssociation.hostName);
        System.assertEquals(active.Id, res.applicantHostAssociation.aha.Id);
    }

    @isTest
    static void rejectsBadInput() {
        System.assertEquals(false, callGet(null).success);                 // nothing sent
        System.assertEquals(false, callGet('not-an-id').success);          // not an Id
        Account acc = new Account(Name = 'Not a proposal');
        insert acc;
        System.assertEquals(false, callGet(acc.Id).success);               // wrong object

        Proposal__c proposal = new Proposal__c();
        insert proposal;
        Id gone = proposal.Id;
        delete proposal;
        System.assertEquals(false, callGet(gone).success);                 // no such Proposal
    }
}