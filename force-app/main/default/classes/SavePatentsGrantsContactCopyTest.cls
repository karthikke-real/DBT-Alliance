// savePatentsPublicationsGrantsDetails: every record saved under an APA is also kept as a Contact-level copy, and updates reach both.
@IsTest
private class SavePatentsGrantsContactCopyTest {

    private class Fixture {
        Id apaId;
        Id contactId;
    }

    private static Fixture createFixture() {
        Fixture f = new Fixture();
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Contact copy test');
        insert proposal;
        Contact applicant = new Contact(LastName = 'Copy Applicant', Email = 'copy.applicant@example.invalid');
        insert applicant;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);
        insert apa;
        f.apaId = apa.Id;
        f.contactId = applicant.Id;
        return f;
    }

    private static savePatentsPublicationsGrantsDetails.ResponseWrapper call(Map<String, Object> body) {
        RestRequest request = new RestRequest();
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return savePatentsPublicationsGrantsDetails.save();
    }

    private static Map<String, Object> item(String key, String value) {
        return new Map<String, Object>{ key => value };
    }

    @IsTest
    static void everyNewRecordIsSavedUnderTheApaAndUnderTheContact() {
        Fixture f = createFixture();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => f.apaId, 'saveType' => 'submit',
            'patents' => new List<Object>{ item('title', 'Patent A') },
            'publications' => new List<Object>{ item('title', 'Publication A') },
            'existingGrants' => new List<Object>{ item('title', 'Grant A') },
            'otherGrants' => new List<Object>{ item('projectTitle_Ongoing', 'Project O') }
        });
        System.assertEquals(true, result.success, result.message);

        // APA-level record: tagged to the APA, no Contact, Pre-Interview flag set
        Patents__c apaPatent = [SELECT Id, Contact__c, Added_in_PreInterview__c FROM Patents__c WHERE Applicant_Proposal_Association__c = :f.apaId];
        System.assertEquals(null, apaPatent.Contact__c);
        System.assertEquals(true, apaPatent.Added_in_PreInterview__c);
        // Contact-level copy: tagged to the Contact, no APA, no flags
        Patents__c copy = [SELECT Title__c, Applicant_Proposal_Association__c, Source_APA_Record_Id__c, Added_in_PreInterview__c
                           FROM Patents__c WHERE Contact__c = :f.contactId];
        System.assertEquals('Patent A', copy.Title__c);
        System.assertEquals(null, copy.Applicant_Proposal_Association__c);
        System.assertEquals(String.valueOf(apaPatent.Id), copy.Source_APA_Record_Id__c, 'The copy points back to its APA record.');
        System.assertNotEquals(true, copy.Added_in_PreInterview__c);

        System.assertEquals(1, [SELECT COUNT() FROM Publications__c WHERE Applicant_Proposal_Association__c = :f.apaId]);
        System.assertEquals(1, [SELECT COUNT() FROM Publications__c WHERE Contact__c = :f.contactId AND Applicant_Proposal_Association__c = null]);
        System.assertEquals(1, [SELECT COUNT() FROM Existing_Grants__c WHERE Applicant_Proposal_Association__c = :f.apaId]);
        System.assertEquals(1, [SELECT COUNT() FROM Existing_Grants__c WHERE Contact__c = :f.contactId AND Applicant_Proposal_Association__c = null]);
        // Other Grants have no Contact field: saved under the APA only
        System.assertEquals(1, [SELECT COUNT() FROM Other_Grants__c WHERE Applicant_Proposal_Association__c = :f.apaId]);
    }

    @IsTest
    static void updatingARecordUpdatesTheApaRecordAndTheContactCopy() {
        Fixture f = createFixture();
        call(new Map<String, Object>{ 'apaId' => f.apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ new Map<String, Object>{ 'title' => 'Old title', 'inventors' => 'First' } } });
        Patents__c apaPatent = [SELECT Id FROM Patents__c WHERE Applicant_Proposal_Association__c = :f.apaId];

        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => f.apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ new Map<String, Object>{ 'id' => apaPatent.Id, 'title' => 'New title', 'inventors' => 'Second' } } });
        System.assertEquals(true, result.success, result.message);

        Patents__c updated = [SELECT Title__c, Inventors__c FROM Patents__c WHERE Id = :apaPatent.Id];
        System.assertEquals('New title', updated.Title__c);
        List<Patents__c> copies = [SELECT Title__c, Inventors__c FROM Patents__c WHERE Contact__c = :f.contactId];
        System.assertEquals(1, copies.size(), 'The copy is updated, not duplicated.');
        System.assertEquals('New title', copies[0].Title__c);
        System.assertEquals('Second', copies[0].Inventors__c);
    }

    @IsTest
    static void twoSimilarRecordsKeepTheirOwnCopies() {
        Fixture f = createFixture();
        call(new Map<String, Object>{ 'apaId' => f.apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ item('title', 'Patent one'), item('title', 'Patent two') } });
        Patents__c two = [SELECT Id FROM Patents__c WHERE Applicant_Proposal_Association__c = :f.apaId AND Title__c = 'Patent two'];

        call(new Map<String, Object>{ 'apaId' => f.apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ new Map<String, Object>{ 'id' => two.Id, 'title' => 'Patent two edited' } } });

        Set<String> titles = new Set<String>();
        for (Patents__c copy : [SELECT Title__c FROM Patents__c WHERE Contact__c = :f.contactId]) {
            titles.add(copy.Title__c);
        }
        System.assertEquals(new Set<String>{ 'Patent one', 'Patent two edited' }, titles);
    }

    @IsTest
    static void aRecordSavedBeforeGetsItsCopyWhenItIsSavedAgain() {
        Fixture f = createFixture();
        // older shape: tagged to the APA and also carrying the Contact, no separate Contact record
        Patents__c legacy = new Patents__c(Title__c = 'Legacy', Applicant_Proposal_Association__c = f.apaId, Contact__c = f.contactId);
        insert legacy;

        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'apaId' => f.apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ new Map<String, Object>{ 'id' => legacy.Id, 'title' => 'Legacy edited' } } });
        System.assertEquals(true, result.success, result.message);

        System.assertEquals(null, [SELECT Contact__c FROM Patents__c WHERE Id = :legacy.Id].Contact__c);
        List<Patents__c> copies = [SELECT Title__c FROM Patents__c WHERE Applicant_Proposal_Association__c = null AND Contact__c = :f.contactId];
        System.assertEquals(1, copies.size());
        System.assertEquals('Legacy edited', copies[0].Title__c);
    }

    @IsTest
    static void twoRecordsWithTheSameValuesStillKeepTheirOwnCopies() {
        Fixture f = createFixture();
        call(new Map<String, Object>{ 'apaId' => f.apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ item('title', 'Same'), item('title', 'Same') } });
        List<Patents__c> apaRows = [SELECT Id FROM Patents__c WHERE Applicant_Proposal_Association__c = :f.apaId ORDER BY CreatedDate, Id];
        System.assertEquals(2, apaRows.size());

        call(new Map<String, Object>{ 'apaId' => f.apaId, 'saveType' => 'draft',
            'patents' => new List<Object>{ new Map<String, Object>{ 'id' => apaRows[1].Id, 'title' => 'Second changed' } } });

        Map<String, Patents__c> copyBySource = new Map<String, Patents__c>();
        for (Patents__c copy : [SELECT Title__c, Source_APA_Record_Id__c FROM Patents__c WHERE Contact__c = :f.contactId]) {
            copyBySource.put(copy.Source_APA_Record_Id__c, copy);
        }
        System.assertEquals(2, copyBySource.size());
        System.assertEquals('Same', copyBySource.get(String.valueOf(apaRows[0].Id)).Title__c);
        System.assertEquals('Second changed', copyBySource.get(String.valueOf(apaRows[1].Id)).Title__c);
    }

    @IsTest
    static void aRecordCreatedWithOnlyAContactStaysASingleContactRecord() {
        Fixture f = createFixture();
        savePatentsPublicationsGrantsDetails.ResponseWrapper result = call(new Map<String, Object>{
            'contactId' => f.contactId, 'saveType' => 'draft',
            'patents' => new List<Object>{ item('title', 'Profile only') } });
        System.assertEquals(true, result.success, result.message);
        System.assertEquals(1, [SELECT COUNT() FROM Patents__c WHERE Title__c = 'Profile only']);
    }
}