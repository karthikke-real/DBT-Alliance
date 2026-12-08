// getPatentsPublicationsGrantsDetails returns the proposal's Pre-Interview documentation status under preInterviewDocumentationVerified.
@IsTest
private class GetPatentsProposalStatusTest {

    @IsTest static void returnsTheProposalStatusAtTheTopAndOnEachApplicant() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Get status test');
        insert proposal;
        update new Proposal__c(Id = proposal.Id, Pre_Interview_Documentation_Verified__c = 'Re-Submitted');
        Contact applicant = new Contact(LastName = 'Status Applicant', Email = 'status.applicant@example.invalid');
        insert applicant;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);
        insert apa;

        RestRequest request = new RestRequest();
        request.httpMethod = 'GET';
        request.params.put('apaId', apa.Id);
        RestContext.request = request;
        RestContext.response = new RestResponse();
        getPatentsPublicationsGrantsDetails.ResponseWrapper result = getPatentsPublicationsGrantsDetails.getPatentsPublicationsGrantsDetails();

        System.assertEquals(true, result.success, result.message);
        System.assertEquals('Re-Submitted', result.preInterviewDocumentationVerified);
        System.assertEquals('Re-Submitted', result.applicants[0].preInterviewDocumentationVerified);
    }
}