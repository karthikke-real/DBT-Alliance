// savePatentsPublicationsGrantsDetails saves otherCommentApplicant to Proposal__c.Other_Comment_Applicant__c; the GET returns it.
@IsTest
private class OtherCommentApplicantTest {

    private static Applicant_Proposal_Association__c apa;

    private static void setup() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Other comment test');
        insert proposal;
        Contact applicant = new Contact(LastName = 'Comment Applicant', Email = 'comment.applicant@example.invalid');
        insert applicant;
        apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);
        insert apa;
    }

    private static savePatentsPublicationsGrantsDetails.ResponseWrapper save(Map<String, Object> body) {
        RestRequest request = new RestRequest();
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return savePatentsPublicationsGrantsDetails.save();
    }

    private static String comment() {
        return [SELECT Other_Comment_Applicant__c FROM Proposal__c WHERE Id = :apa.Proposal__c].Other_Comment_Applicant__c;
    }

    @IsTest static void savesAndReturnsTheComment() {
        setup();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = save(new Map<String, Object>{
            'apaId' => apa.Id, 'saveType' => 'submit', 'otherCommentApplicant' => ' Nothing else to add '
        });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals('Nothing else to add', comment());
        System.assertEquals('Nothing else to add', result.otherCommentApplicant);

        RestRequest request = new RestRequest();
        request.httpMethod = 'GET';
        request.params.put('apaId', apa.Id);
        RestContext.request = request;
        RestContext.response = new RestResponse();
        getPatentsPublicationsGrantsDetails.ResponseWrapper got = getPatentsPublicationsGrantsDetails.getPatentsPublicationsGrantsDetails();
        System.assertEquals('Nothing else to add', got.otherCommentApplicant);
        System.assertEquals('Nothing else to add', got.applicants[0].otherCommentApplicant);
    }

    @IsTest static void leavingTheKeyOutKeepsItAndBlankClearsIt() {
        setup();
        save(new Map<String, Object>{ 'apaId' => apa.Id, 'saveType' => 'submit', 'otherCommentApplicant' => 'First' });
        save(new Map<String, Object>{ 'apaId' => apa.Id, 'saveType' => 'submit' });
        System.assertEquals('First', comment());
        save(new Map<String, Object>{ 'apaId' => apa.Id, 'saveType' => 'submit', 'otherCommentApplicant' => '' });
        System.assertEquals(null, comment());
    }

    @IsTest static void tooLongOrNoApaIsRejected() {
        setup();
        savePatentsPublicationsGrantsDetails.ResponseWrapper tooLong = save(new Map<String, Object>{
            'apaId' => apa.Id, 'saveType' => 'submit', 'otherCommentApplicant' => 'x'.repeat(256)
        });
        System.assertEquals(false, tooLong.success);
        savePatentsPublicationsGrantsDetails.ResponseWrapper noApa = save(new Map<String, Object>{
            'saveType' => 'draft', 'otherCommentApplicant' => 'hello'
        });
        System.assertEquals(false, noApa.success);
        System.assertEquals(null, comment());
    }
}