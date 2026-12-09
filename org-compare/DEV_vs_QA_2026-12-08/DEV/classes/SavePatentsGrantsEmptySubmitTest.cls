// savePatentsPublicationsGrantsDetails: a submit may carry no records; a draft may not.
@IsTest
private class SavePatentsGrantsEmptySubmitTest {

    private static Id createApa() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Empty submit test');
        insert proposal;
        Contact applicant = new Contact(LastName = 'Submitter', Email = 'submitter@example.invalid');
        insert applicant;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);
        insert apa;
        return apa.Id;
    }

    private static savePatentsPublicationsGrantsDetails.ResponseWrapper call(Map<String, Object> body) {
        RestRequest request = new RestRequest();
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return savePatentsPublicationsGrantsDetails.save();
    }

    private static Boolean isSubmitted(Id apaId) {
        return [SELECT Pre_Interview_Documentation_Submitted__c FROM Applicant_Proposal_Association__c WHERE Id = :apaId]
            .Pre_Interview_Documentation_Submitted__c;
    }

    @IsTest static void submitWithoutAnyListMarksTheApaSubmitted() {
        Id apaId = createApa();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'submit' });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(true, isSubmitted(apaId));
    }

    @IsTest static void submitWithEmptyListsMarksTheApaSubmitted() {
        Id apaId = createApa();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'submit', 'patents' => new List<Object>(), 'publications' => new List<Object>(),
            'hostNotForProfitDocument' => new List<Object>() });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(true, isSubmitted(apaId));
    }

    @IsTest static void submitWithOnlyANewRecordStillSavesIt() {
        Id apaId = createApa();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'submit',
            'patents' => new List<Object>{ new Map<String, Object>{ 'title' => 'A patent' } } });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(1, result.patents.size());
        System.assertEquals(true, result.patents[0].created);
        System.assertEquals(true, isSubmitted(apaId));
    }

    @IsTest static void submitWithNothingAndNoApaIdFails() {
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{ 'saveType' => 'submit' });
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('apaId is required'), result.message);
    }

    @IsTest static void draftWithNothingStillFails() {
        Id apaId = createApa();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'draft' });
        System.assertEquals(false, result.success);
        System.assertEquals('Provide at least one record to save.', result.message);
        System.assertEquals(false, isSubmitted(apaId));
    }

    // A submit after the Grants Team returned the Pre-Interview documents marks the proposal 'Re-Submitted'
    private static String preInterviewStatus(Id apaId) {
        return [SELECT Proposal__r.Pre_Interview_Documentation_Verified__c FROM Applicant_Proposal_Association__c WHERE Id = :apaId]
            .Proposal__r.Pre_Interview_Documentation_Verified__c;
    }

    private static void setPreInterviewStatus(Id apaId, String status) {
        Id proposalId = [SELECT Proposal__c FROM Applicant_Proposal_Association__c WHERE Id = :apaId].Proposal__c;
        update new Proposal__c(Id = proposalId, Pre_Interview_Documentation_Verified__c = status);
    }

    @IsTest static void submitAfterAReturnMarksTheProposalReSubmitted() {
        Id apaId = createApa();
        setPreInterviewStatus(apaId, 'Returned');
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'submit',
            'patents' => new List<Object>{ new Map<String, Object>{ 'title' => 'Corrected patent' } } });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals('Re-Submitted', preInterviewStatus(apaId));
    }

    @IsTest static void aDraftOrAnotherStatusIsNotChanged() {
        Id apaId = createApa();
        setPreInterviewStatus(apaId, 'Returned');
        call(new Map<String, Object>{ 'apaId' => apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ new Map<String, Object>{ 'title' => 'Draft patent' } } });
        System.assertEquals('Returned', preInterviewStatus(apaId), 'A draft keeps the Returned status.');

        setPreInterviewStatus(apaId, 'Verified');
        call(new Map<String, Object>{ 'apaId' => apaId, 'saveType' => 'submit' });
        System.assertEquals('Verified', preInterviewStatus(apaId), 'Only Returned moves to Re-Submitted.');
    }

    // The preInterviewDocumentationVerified key (same name getPatentsPublicationsGrantsDetails returns)
    @IsTest static void theKeyMarksAReturnedProposalReSubmittedEvenOnADraft() {
        Id apaId = createApa();
        setPreInterviewStatus(apaId, 'Returned');
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'draft', 'preInterviewDocumentationVerified' => 'Re-Submitted',
            'patents' => new List<Object>{ new Map<String, Object>{ 'title' => 'Draft patent' } } });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals('Re-Submitted', preInterviewStatus(apaId));
        System.assertEquals('Re-Submitted', result.preInterviewDocumentationVerified);
    }

    @IsTest static void theKeyDoesNotChangeAVerifiedProposalAndOnlyAcceptsReSubmitted() {
        Id apaId = createApa();
        setPreInterviewStatus(apaId, 'Verified');
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'submit', 'preInterviewDocumentationVerified' => 'Re-Submitted' });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals('Verified', preInterviewStatus(apaId));
        System.assertEquals('Verified', result.preInterviewDocumentationVerified);

        // an applicant cannot set any other value
        savePatentsPublicationsGrantsDetails.ResponseWrapper bad = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'submit', 'preInterviewDocumentationVerified' => 'Verified' });
        System.assertEquals(false, bad.success);
        System.assert(bad.message.contains('can only be set to'), bad.message);
    }

    @IsTest static void theKeyNeedsAnApaId() {
        Id apaId = createApa();
        Id contactId = [SELECT Contact__c FROM Applicant_Proposal_Association__c WHERE Id = :apaId].Contact__c;
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'contactId' => contactId, 'saveType' => 'draft', 'preInterviewDocumentationVerified' => 'Re-Submitted',
            'patents' => new List<Object>{ new Map<String, Object>{ 'title' => 'x' } } });
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('apaId is required'), result.message);
    }

    // saveType "Resubmitted" (what the portal sends after a Return) behaves like a submit and moves Returned -> Re-Submitted
    @IsTest static void resubmittedIsAcceptedAndMarksTheProposalReSubmitted() {
        Id apaId = createApa();
        setPreInterviewStatus(apaId, 'Returned');
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => apaId, 'saveType' => 'Resubmitted',
            'patents' => new List<Object>{ new Map<String, Object>{ 'title' => 'Corrected patent' } } });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals('resubmitted', result.saveType);
        System.assertEquals('Re-Submitted', preInterviewStatus(apaId));
        System.assertEquals(true, isSubmitted(apaId));
        System.assertEquals(true, [SELECT Submitted_in_Preinterview__c FROM Patents__c WHERE Applicant_Proposal_Association__c = :apaId].Submitted_in_Preinterview__c);
    }

    @IsTest static void anUnknownSaveTypeIsStillRejected() {
        Id apaId = createApa();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{ 'apaId' => apaId, 'saveType' => 'finish' });
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('"resubmitted"'), result.message);
    }
}