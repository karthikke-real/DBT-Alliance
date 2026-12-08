@IsTest
private class CollaborativeSponsorAPITest {
    private class ProviderMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200); response.setBody('{"MessageId":"mock-sponsor-invitation"}');
            return response;
        }
    }
    @TestSetup static void fixtures() {
        List<Account> institutions = new List<Account>{new Account(Name='Sponsor Test A'),new Account(Name='Sponsor Test B')};
        insert institutions;
        insert new List<Contact>{
            new Contact(LastName='Sponsor Lead',Email='lead@example.invalid',AccountId=institutions[0].Id),
            new Contact(LastName='Sponsor Team',Email='team@example.invalid',AccountId=institutions[1].Id),
            new Contact(LastName='Sponsor A',Email='sponsor-a@example.invalid',AccountId=institutions[0].Id),
            new Contact(LastName='Sponsor B',Email='sponsor-b@example.invalid',AccountId=institutions[1].Id)
        };
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c='Isolated Apex test fixture'); insert year;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c=year.Id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Catalytic_Collaborative_Grants_CCG').getRecordTypeId(),Proposal_Status__c='Draft',Application_Stages__c='Full'); insert proposal;
        Map<String,Id> contacts = new Map<String,Id>();
        for (Contact c : [SELECT Id,LastName FROM Contact]) contacts.put(c.LastName,c.Id);
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=contacts.get('Sponsor Lead'),Type__c='Applicant',PI_Role__c='Team Lead PI'),
            new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=contacts.get('Sponsor Team'),Type__c='Applicant',PI_Role__c='Team PI')
        };
    }
    private static Id proposalId() { return [SELECT Id FROM Proposal__c LIMIT 1].Id; }
    private static Id contactId(String name) { return [SELECT Id FROM Contact WHERE LastName = :name LIMIT 1].Id; }
    private static CollaborativeSponsorAPI.Response execute(String actor, String sponsor, String action) {
        Id proposal = proposalId(), actorId = contactId(actor);
        Contact actorContact = [SELECT AccountId FROM Contact WHERE Id = :actorId];
        Id targetInstitution = actorContact.AccountId;
        if (action == 'invite' && sponsor != null) { Id targetContact = contactId(sponsor); targetInstitution = [SELECT AccountId FROM Contact WHERE Id = :targetContact].AccountId; }
        List<Proposal_Participant_Association__c> rows = [SELECT Id,LastModifiedDate FROM Proposal_Participant_Association__c WHERE Proposal__c = :proposal AND Roles__c = 'Sponsor' AND Participant__r.AccountId = :targetInstitution];
        CollaborativeSponsorAPI.Request payload = new CollaborativeSponsorAPI.Request();
        payload.proposalId=proposal; payload.actorContactId=actorId; payload.contactId=sponsor==null?null:contactId(sponsor); payload.action=action;
        if (!rows.isEmpty()) { payload.expectedSponsorId=rows[0].Id; payload.expectedModified=rows[0].LastModifiedDate.getTime(); }
        RestContext.request=new RestRequest(); RestContext.response=new RestResponse();
        RestContext.request.requestUri='/services/apexrest/collaborativeSponsor'; RestContext.request.httpMethod='POST'; RestContext.request.requestBody=Blob.valueOf(JSON.serialize(payload));
        return CollaborativeSponsorAPI.save();
    }
    private static void addSponsors() {
        Id proposal=proposalId();
        insert new List<Proposal_Participant_Association__c>{
            new Proposal_Participant_Association__c(Proposal__c=proposal,Participant__c=contactId('Sponsor A'),Roles__c='Sponsor',Notify_through_Email__c=false),
            new Proposal_Participant_Association__c(Proposal__c=proposal,Participant__c=contactId('Sponsor B'),Roles__c='Sponsor',Notify_through_Email__c=false)
        };
    }
    private static List<Additional_Partcipant__c> validMCGAlternates() {
        Id proposal=proposalId();
        update new Proposal__c(Id=proposal,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId());
        Applicant_Proposal_Association__c lead=[SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c=:proposal AND PI_Role__c='Team Lead PI' LIMIT 1];
        insert new Scheme_Section__c(Applicant_Proposal_Association__c=lead.Id,Section_Name__c='Other Roles',Application_Stages__c='Full',Data_Filled_Successfully__c=false);
        addSponsors();
        List<Proposal_Participant_Association__c> sponsors=[SELECT Id FROM Proposal_Participant_Association__c WHERE Proposal__c=:proposal AND Roles__c='Sponsor'];
        for(Proposal_Participant_Association__c sponsor:sponsors) {sponsor.Document_Uploaded_for_Full__c=true;sponsor.Document_Status_for_Full__c='Submitted';sponsor.Document_URL_for_Full__c='https://example.invalid/endorsement.pdf';}
        update sponsors;
        List<Additional_Partcipant__c> alternates=new List<Additional_Partcipant__c>();
        for(Applicant_Proposal_Association__c pi:[SELECT Id,PI_Role__c FROM Applicant_Proposal_Association__c WHERE Proposal__c=:proposal AND Type__c='Applicant']) {
            alternates.add(new Additional_Partcipant__c(Proposal__c=proposal,Applicant_Proposal_Association__c=pi.Id,Roles__c='Alternate PI',Contact__c=contactId(pi.PI_Role__c=='Team Lead PI'?'Sponsor A':'Sponsor B'),Has_Three_Years_Experience__c=true,Notify_through_Email__c=false));
        }
        insert alternates;
        return alternates;
    }
    @IsTest static void savedAlternatePIRoleCompletesOtherRoles() {
        List<Additional_Partcipant__c> alternates=validMCGAlternates();Id proposal=proposalId();
        Test.startTest();
        System.assertEquals(true,CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal).complete,'Actual Alternate PI records must satisfy the submission check.');
        System.assertEquals(true,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Other Roles' LIMIT 1].Data_Filled_Successfully__c);
        delete alternates[0];
        System.assertEquals(false,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Other Roles' LIMIT 1].Data_Filled_Successfully__c);
        undelete alternates[0];
        System.assertEquals(true,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Other Roles' LIMIT 1].Data_Filled_Successfully__c);
        Test.stopTest();
    }
    @IsTest static void piSharingAnInstitutionNeedsNoAlternate() {
        Id proposal=proposalId();
        update new Proposal__c(Id=proposal,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId());
        update new Contact(Id=contactId('Sponsor Team'),AccountId=[SELECT AccountId FROM Contact WHERE LastName='Sponsor Lead' LIMIT 1].AccountId);
        insert new Proposal_Participant_Association__c(Proposal__c=proposal,Participant__c=contactId('Sponsor A'),Roles__c='Sponsor',Notify_through_Email__c=false);
        List<Proposal_Participant_Association__c> sponsors=[SELECT Id FROM Proposal_Participant_Association__c WHERE Proposal__c=:proposal AND Roles__c='Sponsor'];
        for(Proposal_Participant_Association__c sponsor:sponsors) {sponsor.Document_Uploaded_for_Full__c=true;sponsor.Document_Status_for_Full__c='Submitted';sponsor.Document_URL_for_Full__c='https://example.invalid/endorsement.pdf';}
        update sponsors;
        Test.startTest();
        CollaborativeSponsorRules.State state=CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal);
        Test.stopTest();
        System.assertEquals(true,state.complete,String.join(state.issues,'; '));
    }
    @IsTest static void piAloneAtItsInstitutionStillNeedsAlternate() {
        List<Additional_Partcipant__c> alternates=validMCGAlternates();Id proposal=proposalId();
        Test.startTest();
        delete alternates[1];
        CollaborativeSponsorRules.State state=CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal);
        Test.stopTest();
        System.assertEquals(false,state.complete);
        System.assert(state.issues.contains('Complete the Alternate assignment for every PI.'));
    }
    @IsTest static void alternateExperienceChangeRefreshesOtherRoles() {
        List<Additional_Partcipant__c> alternates=validMCGAlternates();
        Test.startTest();
        update new Additional_Partcipant__c(Id=alternates[0].Id,Has_Three_Years_Experience__c=false);
        System.assertEquals(false,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Other Roles' LIMIT 1].Data_Filled_Successfully__c);
        update new Additional_Partcipant__c(Id=alternates[0].Id,Has_Three_Years_Experience__c=true);
        System.assertEquals(true,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Other Roles' LIMIT 1].Data_Filled_Successfully__c);
        Test.stopTest();
    }
    @IsTest static void teamPIManagesOnlyOwnInstitution() {
        Test.startTest();
        CollaborativeSponsorAPI.Response result=execute('Sponsor Team','Sponsor B','save');
        Test.stopTest();
        System.assertEquals(true,result.success,result.message);
        System.assertEquals(1,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
        System.assertEquals(true,[SELECT Added_as_Sponsor__c FROM Contact WHERE Id = :contactId('Sponsor B')].Added_as_Sponsor__c,'Saved sponsor Contact must be flagged.');
        System.assertNotEquals(true,[SELECT Added_as_Sponsor__c FROM Contact WHERE Id = :contactId('Sponsor A')].Added_as_Sponsor__c);
    }
    @IsTest static void crossInstitutionSelectionAndInviteAreRejected() {
        addSponsors();
        Test.startTest();
        CollaborativeSponsorAPI.Response result=execute('Sponsor Team','Sponsor A','save');
        CollaborativeSponsorAPI.Response invitation=execute('Sponsor Team','Sponsor A','invite');
        Test.stopTest();
        System.assertEquals(false,result.success);
        System.assertEquals(false,invitation.success);
        System.assertEquals(2,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
    }
    @IsTest static void ownRemovalPreservesOtherInstitutions() {
        addSponsors(); Id other=contactId('Sponsor A');
        Test.startTest(); CollaborativeSponsorAPI.Response result=execute('Sponsor Team',null,'save'); Test.stopTest();
        System.assertEquals(true,result.success,result.message);
        System.assertEquals(1,[SELECT count() FROM Proposal_Participant_Association__c WHERE Participant__c = :other AND Roles__c='Sponsor']);
        System.assertEquals(1,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
    }
    @IsTest static void sameInstitutionPIsShareOneSponsor() {
        Contact lead=[SELECT Id,AccountId FROM Contact WHERE LastName='Sponsor Lead' LIMIT 1];
        update new Contact(Id=contactId('Sponsor Team'),AccountId=lead.AccountId);
        System.assertEquals(true,execute('Sponsor Lead','Sponsor A','save').success);
        Test.startTest(); CollaborativeSponsorAPI.Response result=execute('Sponsor Team','Sponsor A','save'); Test.stopTest();
        System.assertEquals(true,result.success,result.message);
        System.assertEquals(1,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
    }
    @IsTest static void readinessRequiresEveryHostDocumentAndRejectsResubmit() {
        addSponsors(); Id proposal=proposalId();
        System.assertEquals(false,CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal).complete);
        List<Proposal_Participant_Association__c> sponsors=[SELECT Id FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor'];
        for (Proposal_Participant_Association__c row:sponsors) { row.Document_Status_for_Full__c='Submitted'; row.Document_Uploaded_for_Full__c=true; row.Document_URL_for_Full__c='https://example.invalid/endorsement.pdf'; }
        Test.startTest(); update sponsors;
        System.assertEquals(true,CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal).complete);
        sponsors[0].Document_Status_for_Full__c='ReSubmit'; update sponsors[0];
        System.assertEquals(false,CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal).complete);
        Test.stopTest();
    }
    @IsTest static void cdgUsesSponsorDocumentsWithoutAlternates() {
        Id proposal=proposalId();
        update new Proposal__c(Id=proposal,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Career_Development_Grants_CDG').getRecordTypeId());
        addSponsors();
        List<Proposal_Participant_Association__c> sponsors=[SELECT Id FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor'];
        for (Proposal_Participant_Association__c row:sponsors) { row.Document_Status_for_Full__c='Submitted'; row.Document_Uploaded_for_Full__c=true; row.Document_URL_for_Full__c='https://example.invalid/endorsement.pdf'; }
        Test.startTest(); update sponsors; System.assertEquals(true,CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal).complete); Test.stopTest();
    }
    @IsTest static void mcgStillRequiresAlternates() {
        Id proposal=proposalId();
        update new Proposal__c(Id=proposal,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId());
        addSponsors();
        List<Proposal_Participant_Association__c> sponsors=[SELECT Id FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor'];
        for (Proposal_Participant_Association__c row:sponsors) { row.Document_Status_for_Full__c='Submitted'; row.Document_Uploaded_for_Full__c=true; row.Document_URL_for_Full__c='https://example.invalid/endorsement.pdf'; }
        Test.startTest(); update sponsors; CollaborativeSponsorRules.State result=CollaborativeSponsorRules.evaluate(new Set<Id>{proposal}).get(proposal); Test.stopTest();
        System.assertEquals(false,result.complete);
        System.assert(String.join(result.issues,' ').contains('Alternate'));
    }
    @IsTest static void hostUploadRefreshesSectionCompletion() {
        Id proposal=proposalId();
        Applicant_Proposal_Association__c lead=[SELECT Id FROM Applicant_Proposal_Association__c WHERE PI_Role__c='Team Lead PI' LIMIT 1];
        Scheme_Section__c section=new Scheme_Section__c(Applicant_Proposal_Association__c=lead.Id,Section_Name__c='Additional Role',Application_Stages__c='Full',Data_Filled_Successfully__c=false);
        insert section;
        addSponsors();
        List<Proposal_Participant_Association__c> sponsors=[SELECT Id FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor'];
        for (Proposal_Participant_Association__c row:sponsors) { row.Document_Status_for_Full__c='Submitted'; row.Document_Uploaded_for_Full__c=true; row.Document_URL_for_Full__c='https://example.invalid/endorsement.pdf'; }
        Test.startTest(); update sponsors; Test.stopTest();
        System.assertEquals(true,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Id = :section.Id].Data_Filled_Successfully__c,'Install the document completion trigger before running this test.');
    }
    @IsTest static void finalSubmissionCannotBypassPendingEndorsements() {
        Id proposal=proposalId(); addSponsors();
        Test.startTest();
        Database.SaveResult result=Database.update(new Proposal__c(Id=proposal,Proposal_Status__c='Submitted',Peer_Application_Stage__c='Final Submit'),false);
        Test.stopTest();
        System.assertEquals(false,result.isSuccess(),'Install the submission validation trigger before running this test.');
        System.assert(result.getErrors()[0].getMessage().contains('host endorsement'),result.getErrors()[0].getMessage());
    }
    @IsTest static void staleSponsorSnapshotIsRejected() {
        addSponsors(); Id proposal=proposalId(), actor=contactId('Sponsor Team');
        Id sponsorB=contactId('Sponsor B');
        Proposal_Participant_Association__c previous=[SELECT Id FROM Proposal_Participant_Association__c WHERE Participant__c = :sponsorB LIMIT 1];
        CollaborativeSponsorAPI.Request req=new CollaborativeSponsorAPI.Request(); req.action='save'; req.proposalId=proposal; req.actorContactId=actor; req.expectedSponsorId=previous.Id; req.expectedModified=0;
        RestContext.request=new RestRequest(); RestContext.response=new RestResponse(); RestContext.request.requestBody=Blob.valueOf(JSON.serialize(req));
        Test.startTest(); CollaborativeSponsorAPI.Response result=CollaborativeSponsorAPI.save(); Test.stopTest();
        System.assertEquals(false,result.success);
        System.assert(result.message.contains('changed'),result.message);
        System.assertEquals(2,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
    }

    private static void assertLeadEmailsOtherInstitution(String scheme) {
        Id proposal = proposalId();
        update new Proposal__c(Id=proposal,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId());
        addSponsors();
        Id ownContact = contactId('Sponsor A'), otherContact = contactId('Sponsor B');
        Test.setMock(HttpCalloutMock.class,new ProviderMock());
        Test.startTest();
        CollaborativeSponsorAPI.Response result = execute('Sponsor Lead','Sponsor B','invite');
        System.assertEquals(true,result.success,result.message);
        Proposal_Participant_Association__c other = [SELECT Participant__c,Notify_through_Email__c FROM Proposal_Participant_Association__c WHERE Participant__c = :otherContact AND Proposal__c = :proposal LIMIT 1];
        System.assertEquals(otherContact,other.Participant__c);
        System.assertEquals(true,other.Notify_through_Email__c,'Lead may request email for an existing sponsor at another institution.');
        Test.stopTest();
        System.assertEquals(false,[SELECT Notify_through_Email__c FROM Proposal_Participant_Association__c WHERE Participant__c = :ownContact AND Proposal__c = :proposal LIMIT 1].Notify_through_Email__c);
        System.assertEquals(2,[SELECT count() FROM Proposal_Participant_Association__c WHERE Proposal__c = :proposal AND Roles__c = 'Sponsor'],'An email request must not add, replace or remove a sponsor.');
    }
    @IsTest static void mcgLeadEmailsOtherInstitution() { assertLeadEmailsOtherInstitution('Multi_institutional_Collaborative_Grants_MCG'); }
    @IsTest static void ccgLeadEmailsOtherInstitution() { assertLeadEmailsOtherInstitution('Catalytic_Collaborative_Grants_CCG'); }
    @IsTest static void cdgLeadEmailsOtherInstitution() { assertLeadEmailsOtherInstitution('Career_Development_Grants_CDG'); }
    @IsTest static void leadCannotAddOrReplaceOtherInstitutionSponsor() {
        System.assertEquals(false,execute('Sponsor Lead','Sponsor B','save').success);
        System.assertEquals(0,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
        addSponsors();
        System.assertEquals(false,execute('Sponsor Lead','Sponsor B','save').success);
        System.assertEquals(2,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
    }
    @IsTest static void leadCannotEmailAnUnassignedSponsor() {
        Test.startTest();
        CollaborativeSponsorAPI.Response result = execute('Sponsor Lead','Sponsor B','invite');
        Test.stopTest();
        System.assertEquals(false,result.success);
        System.assertEquals(0,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
    }
    @IsTest static void leadCrossInstitutionReminderKeepsCooldown() {
        addSponsors(); Id otherContact=contactId('Sponsor B');
        Proposal_Participant_Association__c row=[SELECT Id FROM Proposal_Participant_Association__c WHERE Participant__c = :otherContact LIMIT 1];
        Test.setMock(HttpCalloutMock.class,new ProviderMock());
        Test.startTest();
        row.Notify_through_Email__c=true; update row;
        CollaborativeSponsorAPI.Response result=execute('Sponsor Lead','Sponsor B','invite');
        System.assertEquals(false,result.success);
        System.assert(result.message.contains('one minute'),result.message);
        System.assertEquals(2,[SELECT count() FROM Proposal_Participant_Association__c WHERE Roles__c='Sponsor']);
        Test.stopTest();
    }

    @IsTest static void leadCannotRemoveAnotherInstitutionSponsor() {
        addSponsors(); Id proposal=proposalId(), otherContact=contactId('Sponsor B');
        Proposal_Participant_Association__c other=[SELECT Id,LastModifiedDate FROM Proposal_Participant_Association__c WHERE Participant__c = :otherContact LIMIT 1];
        CollaborativeSponsorAPI.Request payload=new CollaborativeSponsorAPI.Request();
        payload.action='save'; payload.proposalId=proposal; payload.actorContactId=contactId('Sponsor Lead');
        payload.contactId=null; payload.expectedSponsorId=other.Id; payload.expectedModified=other.LastModifiedDate.getTime();
        RestContext.request=new RestRequest(); RestContext.response=new RestResponse();
        RestContext.request.requestBody=Blob.valueOf(JSON.serialize(payload));
        Test.startTest(); CollaborativeSponsorAPI.Response result=CollaborativeSponsorAPI.save(); Test.stopTest();
        System.assertEquals(false,result.success);
        System.assertEquals(2,[SELECT count() FROM Proposal_Participant_Association__c WHERE Proposal__c = :proposal AND Roles__c='Sponsor']);
    }
    @IsTest static void leadCannotEmailSponsorOutsideCurrentResearchTeam() {
        addSponsors(); Id teamContact=contactId('Sponsor Team');
        delete [SELECT Id FROM Applicant_Proposal_Association__c WHERE Contact__c = :teamContact];
        Test.startTest(); CollaborativeSponsorAPI.Response result=execute('Sponsor Lead','Sponsor B','invite'); Test.stopTest();
        System.assertEquals(false,result.success);
        System.assert(result.message.contains('current Research Team'),result.message);
    }
}