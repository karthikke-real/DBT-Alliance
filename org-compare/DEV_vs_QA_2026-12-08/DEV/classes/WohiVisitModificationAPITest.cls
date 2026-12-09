@IsTest
private class WohiVisitModificationAPITest {

    private static WohiVisitModificationAPI.ResponseWrapper call(Map<String, Object> body) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/wohiVisitModification';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return WohiVisitModificationAPI.handlePost();
    }

    @TestSetup
    static void setup() {
        Contact con = new Contact(LastName = 'Applicant');
        insert con;
        Proposal__c prop = new Proposal__c();
        insert prop;
        WOHI_Collaboration__c collab = new WOHI_Collaboration__c(Last_Name__c = 'Collab');
        insert collab;
        insert new WOHI_Collaborator_Visit__c(
            Name__c = 'Visit', WOHI_Collaboration__c = collab.Id);
    }

    @IsTest
    static void dropCreatesServiceRequestAndFlagsVisit() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Proposal__c prop = [SELECT Id FROM Proposal__c LIMIT 1];
        WOHI_Collaborator_Visit__c visit = [SELECT Id FROM WOHI_Collaborator_Visit__c LIMIT 1];

        Test.startTest();
        WohiVisitModificationAPI.ResponseWrapper res = call(new Map<String, Object>{
            'action' => 'Drop', 'proposalId' => prop.Id, 'contactId' => con.Id, 'visitId' => visit.Id,
            'justificationReason' => 'Visit no longer needed' });
        Test.stopTest();

        System.assert(res.success, res.message);
        Service_Request__c sr = [SELECT Active_Grant__c, Applicant__c, Request_Type__c, WOHI_Collaborator_Visit__c,
                                        Drop_Replace_Visit__c, Justification_Reason__c
                                 FROM Service_Request__c WHERE Id = :res.serviceRequestId];
        System.assertEquals('WOHI Visit Modification', sr.Request_Type__c);
        System.assertEquals(visit.Id, sr.WOHI_Collaborator_Visit__c);
        System.assertEquals(con.Id, sr.Applicant__c);
        System.assertEquals('Drop', sr.Drop_Replace_Visit__c);
        System.assertEquals('Visit no longer needed', sr.Justification_Reason__c);
        WOHI_Collaborator_Visit__c updated = [SELECT Service_Request_Status2__c, Change_Request__c
                                              FROM WOHI_Collaborator_Visit__c WHERE Id = :visit.Id];
        System.assertEquals('Change Request', updated.Service_Request_Status2__c);
        System.assertEquals('Dropped', updated.Change_Request__c);
    }

    @IsTest
    static void secondDropIsRejected() {
        Contact con = [SELECT Id FROM Contact LIMIT 1];
        Proposal__c prop = [SELECT Id FROM Proposal__c LIMIT 1];
        WOHI_Collaborator_Visit__c visit = [SELECT Id FROM WOHI_Collaborator_Visit__c LIMIT 1];
        Map<String, Object> body = new Map<String, Object>{
            'action' => 'Drop', 'proposalId' => prop.Id, 'contactId' => con.Id, 'visitId' => visit.Id,
            'justificationReason' => 'Reason' };
        call(body);
        WohiVisitModificationAPI.ResponseWrapper res = call(body);
        System.assert(!res.success);
        System.assertEquals(1, [SELECT COUNT() FROM Service_Request__c]);
    }

    private static Map<String, Object> replaceBody() {
        return new Map<String, Object>{
            'action' => 'Replace',
            'proposalId' => [SELECT Id FROM Proposal__c LIMIT 1].Id,
            'contactId' => [SELECT Id FROM Contact LIMIT 1].Id,
            'visitId' => [SELECT Id FROM WOHI_Collaborator_Visit__c LIMIT 1].Id,
            'justificationReason' => 'Replacing the collaborator',
            'name' => 'New Visit', 'position' => 'Prof', 'organisation' => 'Org', 'aim' => '1',
            'startDate' => '2027-01-01', 'endDate' => '2027-03-01' };
    }

    @IsTest
    static void replaceCreatesNewVisitAndServiceRequest() {
        Map<String, Object> body = replaceBody();
        Id oldId = (Id) body.get('visitId');

        Test.startTest();
        WohiVisitModificationAPI.ResponseWrapper res = call(body);
        Test.stopTest();

        System.assert(res.success, res.message);
        WOHI_Collaborator_Visit__c oldVisit = [SELECT Service_Request_Status2__c, Change_Request__c,
            WOHI_Collaborator_Visit_Replaced_With__c, WOHI_Collaboration__c
            FROM WOHI_Collaborator_Visit__c WHERE Id = :oldId];
        System.assertEquals('Replaced', oldVisit.Change_Request__c);
        System.assertEquals(null, oldVisit.WOHI_Collaborator_Visit_Replaced_With__c);
        WOHI_Collaborator_Visit__c newVisit = [SELECT Name__c, WOHI_Collaboration__c, Start_Date__c,
            WOHI_Collaborator_Visit_Replaced_With__c
            FROM WOHI_Collaborator_Visit__c WHERE Id = :res.newVisitId];
        System.assertEquals(oldId, newVisit.WOHI_Collaborator_Visit_Replaced_With__c);
        System.assertEquals('New Visit', newVisit.Name__c);
        System.assertEquals(oldVisit.WOHI_Collaboration__c, newVisit.WOHI_Collaboration__c);
        Service_Request__c sr = [SELECT WOHI_Collaborator_Visit__c, Drop_Replace_Visit__c, Justification_Reason__c
                                 FROM Service_Request__c WHERE Id = :res.serviceRequestId];
        System.assertEquals(res.newVisitId, sr.WOHI_Collaborator_Visit__c);
        System.assertEquals('Replace', sr.Drop_Replace_Visit__c);
        System.assertEquals('Replacing the collaborator', sr.Justification_Reason__c);
    }

    @IsTest
    static void replaceValidation() {
        Map<String, Object> body = replaceBody();
        body.put('endDate', '2026-12-01');
        System.assert(!call(body).success, 'end before start must fail');
        body = replaceBody();
        body.put('name', '');
        System.assert(!call(body).success, 'missing name must fail');
        body = replaceBody();
        body.put('justificationReason', '');
        System.assert(!call(body).success, 'missing reason must fail');
        body = replaceBody();
        body.put('startDate', 'bad');
        System.assert(!call(body).success, 'bad date must fail');
        System.assertEquals(1, [SELECT COUNT() FROM WOHI_Collaborator_Visit__c]);
    }

    @IsTest
    static void validationErrors() {
        System.assert(!call(new Map<String, Object>{ 'action' => 'Drop' }).success);
        System.assert(!call(new Map<String, Object>{ 'action' => 'Nope' }).success);
        System.assert(!call(new Map<String, Object>{ 'proposalId' => 'x' }).success);
    }
}