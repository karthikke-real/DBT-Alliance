// preAwardFormalitiesAndDeclarationAPI returns the APA's Existing_Grants__c records under existingGrants.
@IsTest
private class PreAwardExistingGrantsApiTest {

    @IsTest static void returnsTheExistingGrantsOfTheApa() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Existing grants API');
        insert proposal;
        Contact applicant = new Contact(LastName = 'Grant Applicant', Email = 'grant.applicant@example.invalid');
        insert applicant;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);
        insert apa;
        insert new Existing_Grants__c(Applicant_Proposal_Association__c = apa.Id, Title__c = 'Ongoing grant', Funding_Agency__c = 'DBT', Role_in_the_Project__c = 'Lead',
            Start_Date__c = Date.today());

        RestRequest request = new RestRequest();
        request.httpMethod = 'GET';
        request.params.put('apaId', apa.Id);
        RestContext.request = request;
        RestContext.response = new RestResponse();
        preAwardFormalitiesAndDeclarationAPI.ResponseWrapper result = preAwardFormalitiesAndDeclarationAPI.getPreAwardFormalitiesAndDeclaration();

        System.assertEquals(true, result.success, result.message);
        System.assertEquals(1, result.existingGrants.size());
        System.assertEquals('Ongoing grant', result.existingGrants[0].title);
        System.assertEquals('DBT', result.existingGrants[0].fundingAgency);
        System.assertEquals('Lead', result.existingGrants[0].roleInTheProject);
        System.assertEquals(Date.today(), result.existingGrants[0].startDate);
    }
}