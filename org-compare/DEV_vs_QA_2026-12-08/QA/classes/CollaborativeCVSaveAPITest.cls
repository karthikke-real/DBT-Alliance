@IsTest
private class CollaborativeCVSaveAPITest {
    @TestSetup static void fixtures() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture'); insert year;
        Contact investigator = new Contact(LastName = 'CollaborativeCVFixture', Email = 'cv@example.invalid'); insert investigator;
        List<Proposal__c> proposals = new List<Proposal__c>();
        for (String scheme : new List<String>{'Multi_institutional_Collaborative_Grants_MCG','Catalytic_Collaborative_Grants_CCG','Career_Development_Grants_CDG'})
            proposals.add(new Proposal__c(RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId(), Yearly_Scheme__c = year.Id, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full'));
        insert proposals;
        List<Applicant_Proposal_Association__c> rows = new List<Applicant_Proposal_Association__c>();
        for (Proposal__c proposal : proposals) rows.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = investigator.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'));
        insert rows;
    }
    private static CollaborativeCVSaveAPI.Request requestFor(String scheme) {
        Applicant_Proposal_Association__c row = [SELECT Id, Contact__c, Proposal__c, LastModifiedDate FROM Applicant_Proposal_Association__c WHERE Contact__r.LastName = 'CollaborativeCVFixture' AND Proposal__r.RecordType.DeveloperName = :scheme LIMIT 1];
        CollaborativeCVSaveAPI.Request req = new CollaborativeCVSaveAPI.Request();
        req.proposalId = row.Proposal__c; req.associationId = row.Id; req.contactId = row.Contact__c; req.expectedAssociationModified = row.LastModifiedDate.getTime();
        req.operations = new List<CollaborativeCVSaveAPI.Operation>();
        req.mirrorObjects = new List<String>{'Employment_Details__c','Publications__c','Patents__c','Existing_Grants__c'};
        req.expectedRows = new List<CollaborativeCVSaveAPI.ExpectedRows>();
        Id associationId = row.Id, contactId = row.Contact__c;
        for (String objectName : new List<String>{'Employment_Details__c','Publications__c','Patents__c','Existing_Grants__c'}) {
            for (String scope : new List<String>{'application','contact'}) {
                CollaborativeCVSaveAPI.ExpectedRows check = new CollaborativeCVSaveAPI.ExpectedRows();
                check.objectName = objectName; check.scope = scope; check.versions = new Map<Id,Long>();
                String filter = scope == 'application' ? 'Applicant_Proposal_Association__c = :associationId' : 'Contact__c = :contactId AND Applicant_Proposal_Association__c = null';
                for (SObject record : Database.query('SELECT Id, LastModifiedDate FROM ' + objectName + ' WHERE ' + filter)) check.versions.put((Id)record.get('Id'), ((Datetime)record.get('LastModifiedDate')).getTime());
                req.expectedRows.add(check);
            }
        }
        req.operations.add(operation('PATCH','Applicant_Proposal_Association__c',row.Id,new Map<String,Object>{'Research_Experience__c'=>'Test experience','CV_Completed__c'=>false}));
        req.operations.add(operation('POST','Employment_Details__c',null,new Map<String,Object>{'Organisation__c'=>'Test Institute','Position__c'=>'Researcher','Start_Date__c'=>'2024-01-01','End_Date__c'=>'2025-01-01','I_am_currently_working_here__c'=>false}));
        req.operations.add(operation('POST','Existing_Grants__c',null,new Map<String,Object>{'Title__c'=>'Test grant','Funding_Agency__c'=>'Test Foundation','Start_Date__c'=>'2024-01-01','End_Date__c'=>'2027-01-01','Total_Award_Amount__c'=>1000}));
        return req;
    }
    private static CollaborativeCVSaveAPI.Operation operation(String action, String objectName, Id recordId, Map<String,Object> fields) {
        CollaborativeCVSaveAPI.Operation op = new CollaborativeCVSaveAPI.Operation(); op.action = action; op.objectName = objectName; op.recordId = recordId; op.fields = fields; return op;
    }
    private static CollaborativeCVSaveAPI.Response execute(CollaborativeCVSaveAPI.Request req) {
        RestRequest request = new RestRequest(); request.requestUri = '/services/apexrest/saveCollaborativeCV'; request.httpMethod = 'POST'; request.requestBody = Blob.valueOf(JSON.serialize(req));
        RestContext.request = request; RestContext.response = new RestResponse();
        return CollaborativeCVSaveAPI.save();
    }
    private static void assertMirrors(String scheme) {
        CollaborativeCVSaveAPI.Request req = requestFor(scheme);
        Test.startTest();
        CollaborativeCVSaveAPI.Response result = execute(req);
        Test.stopTest();
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(1, [SELECT count() FROM Employment_Details__c WHERE Applicant_Proposal_Association__c = :req.associationId AND Contact__c = null]);
        System.assertEquals(1, [SELECT count() FROM Employment_Details__c WHERE Contact__c = :req.contactId AND Applicant_Proposal_Association__c = null]);
        System.assertEquals(2, [SELECT count() FROM Employment_Details__c], 'Trigger synchronization must not add copies to the other proposals.');
        System.assertEquals(1, [SELECT count() FROM Existing_Grants__c WHERE Applicant_Proposal_Association__c = :req.associationId AND Contact__c = null AND Title__c = 'Test grant']);
        System.assertEquals(1, [SELECT count() FROM Existing_Grants__c WHERE Contact__c = :req.contactId AND Applicant_Proposal_Association__c = null AND Title__c = 'Test grant']);
        System.assertEquals(2, [SELECT count() FROM Existing_Grants__c], 'Grant synchronization must not add copies to the other proposals.');
    }
    @IsTest static void mcgMirrorsWork() { assertMirrors('Multi_institutional_Collaborative_Grants_MCG'); }
    @IsTest static void ccgMirrorsWork() { assertMirrors('Catalytic_Collaborative_Grants_CCG'); }
    @IsTest static void cdgMirrorsWork() { assertMirrors('Career_Development_Grants_CDG'); }
    @IsTest static void publicationAndPatentCopiesUseECFFields() {
        CollaborativeCVSaveAPI.Request req = requestFor('Catalytic_Collaborative_Grants_CCG');
        req.operations.add(operation('POST','Publications__c',null,new Map<String,Object>{'Title__c'=>'Test paper','Author_Names__c'=>'Test Investigator','Journal_Name__c'=>'Test Journal','Number_of_citations_at_present__c'=>0,'PMID_DOI_URL__c'=>'https://doi.org/10.1234/example'}));
        req.operations.add(operation('POST','Patents__c',null,new Map<String,Object>{'Title__c'=>'Test patent','Inventors__c'=>'Test Investigator','Patent_Number__c'=>'TEST-123','Filing_Granted_Date__c'=>'2024-01-01'}));
        Test.startTest(); CollaborativeCVSaveAPI.Response result = execute(req); Test.stopTest();
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(1, [SELECT count() FROM Publications__c WHERE Applicant_Proposal_Association__c = :req.associationId AND Contact__c = null AND Title__c = 'Test paper']);
        System.assertEquals(1, [SELECT count() FROM Publications__c WHERE Contact__c = :req.contactId AND Applicant_Proposal_Association__c = null AND Title__c = 'Test paper']);
        System.assertEquals(1, [SELECT count() FROM Patents__c WHERE Applicant_Proposal_Association__c = :req.associationId AND Contact__c = null AND Patent_Number__c = 'TEST-123']);
        System.assertEquals(1, [SELECT count() FROM Patents__c WHERE Contact__c = :req.contactId AND Applicant_Proposal_Association__c = null AND Patent_Number__c = 'TEST-123']);
    }
    @IsTest static void noGrantsSavesWithoutMirroringGrants() {
        CollaborativeCVSaveAPI.Request req = requestFor('Catalytic_Collaborative_Grants_CCG');
        req.mirrorObjects = new List<String>{'Employment_Details__c','Publications__c','Patents__c'};
        req.operations.remove(2);
        req.operations[0].fields.put('No_Grants__c', true);
        Test.startTest(); CollaborativeCVSaveAPI.Response result = execute(req); Test.stopTest();
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(1, [SELECT count() FROM Employment_Details__c WHERE Contact__c = :req.contactId AND Applicant_Proposal_Association__c = null]);
    }
    @IsTest static void missingGrantsMirrorStillRejectedWhenGrantsPresent() {
        CollaborativeCVSaveAPI.Request req = requestFor('Catalytic_Collaborative_Grants_CCG');
        req.mirrorObjects = new List<String>{'Employment_Details__c','Publications__c','Patents__c'};
        Test.startTest(); CollaborativeCVSaveAPI.Response result = execute(req); Test.stopTest();
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('must also save to Contact'), result.message);
    }
    @IsTest static void anotherInvestigatorsContactIsRejected() {
        CollaborativeCVSaveAPI.Request req = requestFor('Multi_institutional_Collaborative_Grants_MCG');
        Contact other = new Contact(LastName = 'OtherCVFixture'); insert other; req.contactId = other.Id;
        Test.startTest(); CollaborativeCVSaveAPI.Response result = execute(req); Test.stopTest();
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('does not belong'), result.message);
        System.assertEquals(0, [SELECT count() FROM Employment_Details__c]);
    }
    @IsTest static void unsupportedFieldRollsBackAllChanges() {
        CollaborativeCVSaveAPI.Request req = requestFor('Catalytic_Collaborative_Grants_CCG');
        req.operations.add(operation('POST','Publications__c',null,new Map<String,Object>{'Unsupported_Field__c'=>'Invalid'}));
        Test.startTest(); CollaborativeCVSaveAPI.Response result = execute(req); Test.stopTest();
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('Unsupported CV field'), result.message);
        System.assertEquals(0, [SELECT count() FROM Employment_Details__c]);
        System.assertEquals(null, [SELECT Research_Experience__c FROM Applicant_Proposal_Association__c WHERE Id = :req.associationId].Research_Experience__c);
        System.assertEquals(0, [SELECT count() FROM Existing_Grants__c]);
        System.assertEquals(false, GenericApplicantAssociationHandler.bypassAssociationSync);
    }
    @IsTest static void concurrentProfileInsertBlocksStaleSave() {
        CollaborativeCVSaveAPI.Request req = requestFor('Multi_institutional_Collaborative_Grants_MCG');
        GenericApplicantAssociationHandler.bypassAssociationSync = true;
        try { insert new Employment_Details__c(Contact__c = req.contactId, Organisation__c = 'New profile employer'); }
        finally { GenericApplicantAssociationHandler.bypassAssociationSync = false; }
        Test.startTest(); CollaborativeCVSaveAPI.Response result = execute(req); Test.stopTest();
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('changed in Salesforce'), result.message);
        System.assertEquals(1, [SELECT count() FROM Employment_Details__c]);
    }
    private static void assertGrantChange(Boolean removing) {
        String scheme = 'Catalytic_Collaborative_Grants_CCG';
        CollaborativeCVSaveAPI.Request req = requestFor(scheme);
        Applicant_Proposal_Association__c other = [SELECT Id FROM Applicant_Proposal_Association__c WHERE Contact__c = :req.contactId AND Id != :req.associationId LIMIT 1];
        Existing_Grants__c grant = new Existing_Grants__c(Applicant_Proposal_Association__c = req.associationId, Title__c = 'Original grant', Total_Award_Amount__c = 1000);
        GenericApplicantAssociationHandler.bypassAssociationSync = true;
        try {
            insert new List<Existing_Grants__c>{grant,
                new Existing_Grants__c(Contact__c = req.contactId, Title__c = 'Original grant', Total_Award_Amount__c = 1000),
                new Existing_Grants__c(Applicant_Proposal_Association__c = other.Id, Title__c = 'Other proposal grant')};
        } finally { GenericApplicantAssociationHandler.bypassAssociationSync = false; }
        req = requestFor(scheme);
        req.operations = new List<CollaborativeCVSaveAPI.Operation>{removing
            ? operation('DELETE','Existing_Grants__c',grant.Id,new Map<String,Object>())
            : operation('PATCH','Existing_Grants__c',grant.Id,new Map<String,Object>{'Title__c'=>'Updated grant','Total_Award_Amount__c'=>2000})};
        // Each portal save is a separate REST transaction with its own limits.
        Test.startTest();
        CollaborativeCVSaveAPI.Response result = execute(req);
        Test.stopTest();
        System.assertEquals(true, result.success, result.message);
        if (removing) {
            System.assertEquals(0, [SELECT count() FROM Existing_Grants__c WHERE Contact__c = :req.contactId AND Applicant_Proposal_Association__c = null]);
            System.assertEquals(0, [SELECT count() FROM Existing_Grants__c WHERE Applicant_Proposal_Association__c = :req.associationId]);
        } else {
            System.assertEquals(1, [SELECT count() FROM Existing_Grants__c WHERE Contact__c = :req.contactId AND Applicant_Proposal_Association__c = null AND Title__c = 'Updated grant' AND Total_Award_Amount__c = 2000]);
            System.assertEquals(1, [SELECT count() FROM Existing_Grants__c WHERE Applicant_Proposal_Association__c = :req.associationId AND Contact__c = null AND Title__c = 'Updated grant' AND Total_Award_Amount__c = 2000]);
        }
        System.assertEquals(1, [SELECT count() FROM Existing_Grants__c WHERE Applicant_Proposal_Association__c = :other.Id AND Title__c = 'Other proposal grant']);
    }
    @IsTest static void grantEditsPreserveOtherApplications() { assertGrantChange(false); }
    @IsTest static void grantRemovalsPreserveOtherApplications() { assertGrantChange(true); }
    @IsTest static void concurrentContactGrantBlocksStaleSave() {
        CollaborativeCVSaveAPI.Request req = requestFor('Career_Development_Grants_CDG');
        GenericApplicantAssociationHandler.bypassAssociationSync = true;
        try { insert new Existing_Grants__c(Contact__c = req.contactId, Title__c = 'New profile grant'); }
        finally { GenericApplicantAssociationHandler.bypassAssociationSync = false; }
        CollaborativeCVSaveAPI.Response result = execute(req);
        System.assertEquals(false, result.success);
        System.assert(result.message.contains('changed in Salesforce'), result.message);
        System.assertEquals(1, [SELECT count() FROM Existing_Grants__c]);
        System.assertEquals(0, [SELECT count() FROM Employment_Details__c]);
    }
}