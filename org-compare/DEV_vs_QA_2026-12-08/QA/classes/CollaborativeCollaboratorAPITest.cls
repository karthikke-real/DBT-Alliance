@IsTest
private class CollaborativeCollaboratorAPITest {
    private static final String TOKEN='0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    private class ProviderMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response=new HttpResponse();response.setStatusCode(200);response.setBody('{"MessageId":"mock-only"}');return response;
        }
    }
    @TestSetup static void fixtures() {
        Yearly_Schemes__c year=new Yearly_Schemes__c(Deactivation_Reason__c='Isolated Apex test fixture');insert year;
        Contact lead=new Contact(LastName='CollaboratorLeadFixture');insert lead;
        Proposal__c proposal=new Proposal__c(Yearly_Scheme__c=year.Id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Catalytic_Collaborative_Grants_CCG').getRecordTypeId(),Proposal_Status__c='Draft',Application_Stages__c='Full');insert proposal;
        Applicant_Proposal_Association__c apa=new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=lead.Id,Type__c='Applicant',PI_Role__c='Team Lead PI');insert apa;
        insert new Scheme_Section__c(Applicant_Proposal_Association__c=apa.Id,Section_Name__c='Collaboration',Application_Stages__c='Full',Data_Filled_Successfully__c=false);
        insert new Additional_Partcipant__c(Proposal__c=proposal.Id,Roles__c='Collaborator',First_Name__c='Test',Last_Name__c='CollaboratorResponseFixture',Email__c='collaborator@example.invalid',Notify_through_Email__c=false,Re_Notify_Count__c=0);
        if([SELECT count() FROM EmailTemplate WHERE DeveloperName='MCG_Collaborator_Notification' AND IsActive=true]==0)insert new EmailTemplate(Name='MCG Collaborator Notification',DeveloperName='MCG_Collaborator_Notification',FolderId=UserInfo.getUserId(),TemplateType='custom',IsActive=true,Subject='Collaborator invitation',HtmlValue='<a href="{{InvitationLink_HTML}}">Respond</a>',Body='{{InvitationLink}}');
    }
    private static Additional_Partcipant__c member() {return [SELECT Id,Proposal__c,DocumentUploaded__c,First_Name__c,Email__c FROM Additional_Partcipant__c WHERE Last_Name__c='CollaboratorResponseFixture' LIMIT 1];}
    private static CollaborativeCollaboratorAPI.Request invitation() {
        Test.setMock(HttpCalloutMock.class,new ProviderMock());
        Additional_Partcipant__c row=member();Long expires=Datetime.now().addDays(1).getTime();
        update new Additional_Partcipant__c(Id=row.Id,Notify_through_Email__c=true,Invitation_Link__c='https://example.invalid/collaborator?participantId='+row.Id+'&expires='+expires+'&token='+TOKEN);
        CollaborativeCollaboratorAPI.Request req=new CollaborativeCollaboratorAPI.Request();req.participantId=row.Id;req.token=TOKEN;req.expires=expires;return req;
    }
    private static CollaborativeCollaboratorAPI.Response load(CollaborativeCollaboratorAPI.Request req) {
        RestContext.request=new RestRequest();RestContext.response=new RestResponse();
        RestContext.request.addParameter('participantId',String.valueOf(req.participantId));RestContext.request.addParameter('expires',String.valueOf(req.expires));RestContext.request.addParameter('token',req.token);
        return CollaborativeCollaboratorAPI.load();
    }
    private static CollaborativeCollaboratorAPI.Request readyRequest() {
        CollaborativeCollaboratorAPI.Request req=invitation();CollaborativeCollaboratorAPI.Response initial=load(req);System.assertEquals(true,initial.success);
        req.fields=initial.fields;
        Map<String,String> values=new Map<String,String>{'title'=>'Dr','firstName'=>'Completed','lastName'=>'CollaboratorResponseFixture','organisation'=>'Test Institute','currentPosition'=>'Professor','expertise'=>'Research','yearsExperience'=>'5','postcode'=>'560001','extentOfCollaboration'=>'Scientific advice','mtaRequired'=>'No'};
        req.fields.putAll(values);
        for(String key:initial.options.keySet())if(!initial.options.get(key).isEmpty())req.fields.put(key,initial.options.get(key)[0]);
        req.documentUrl='https://test-bucket.s3.ap-south-1.amazonaws.com/collaborative-collaborator/fixture.pdf';req.documentName='fixture.pdf';return req;
    }
    private static CollaborativeCollaboratorAPI.Response submit(CollaborativeCollaboratorAPI.Request req) {
        RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.httpMethod='POST';RestContext.request.requestBody=Blob.valueOf(JSON.serialize(req));return CollaborativeCollaboratorAPI.submit();
    }
    private static void assertSubmission(String scheme) {
        Additional_Partcipant__c row=member();
        update new Proposal__c(Id=row.Proposal__c,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId());
        CollaborativeCollaboratorAPI.Request req=readyRequest();req.fields.put('emailAddress','changed@example.invalid');
        CollaborativeCollaboratorAPI.Response result=submit(req);System.assertEquals(true,result.success,result.message);
        System.assertEquals(true,member().DocumentUploaded__c);System.assertEquals('Completed',member().First_Name__c);System.assertEquals('collaborator@example.invalid',member().Email__c,'Invitation email is immutable.');
        System.assertEquals(1,[SELECT count() FROM User_Documents__c WHERE Additional_Partcipant__c=:row.Id AND Stages__c='Full']);
        System.assertEquals(true,CollaborativeCollaborationRules.evaluate(new Set<Id>{row.Proposal__c}).get(row.Proposal__c).complete);
        System.assertEquals(true,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Collaboration' LIMIT 1].Data_Filled_Successfully__c);
        System.assertEquals(true,submit(req).success,'Retry reuses the submitted document.');
        System.assertEquals(1,[SELECT count() FROM User_Documents__c WHERE Additional_Partcipant__c=:row.Id]);
        delete [SELECT Id FROM User_Documents__c WHERE Additional_Partcipant__c=:row.Id];
        System.assertEquals(false,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Collaboration' LIMIT 1].Data_Filled_Successfully__c);
    }
    @IsTest static void ccgSubmissionAndRetry() {assertSubmission('Catalytic_Collaborative_Grants_CCG');}
    @IsTest static void mcgSubmissionAndRetry() {assertSubmission('Multi_institutional_Collaborative_Grants_MCG');}
    @IsTest static void cdgSubmissionAndRetry() {assertSubmission('Career_Development_Grants_CDG');}
    @IsTest static void tokenExpiryAndRotationAreChecked() {
        CollaborativeCollaboratorAPI.Request req=invitation();System.assertEquals(true,load(req).success);
        req.token='ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff';System.assertEquals(false,load(req).success);
        req.token=TOKEN;req.expires=Datetime.now().addDays(-1).getTime();System.assertEquals(false,load(req).success);
        req=invitation();update new Additional_Partcipant__c(Id=req.participantId,Invitation_Link__c='https://example.invalid/replaced');System.assertEquals(false,load(req).success);
    }
    @IsTest static void missingDocumentRollsBackDetails() {
        CollaborativeCollaboratorAPI.Request req=readyRequest();req.documentUrl=null;req.documentName=null;
        System.assertEquals(false,submit(req).success);System.assertEquals(400,RestContext.response.statusCode);
        System.assertEquals('Test',member().First_Name__c);System.assertNotEquals(true,member().DocumentUploaded__c);System.assertEquals(0,[SELECT count() FROM User_Documents__c]);
        req.documentUrl='https://example.invalid/fixture.pdf';req.documentName='fixture.pdf';System.assertEquals(false,submit(req).success);
    }
    @IsTest static void missingRequiredDetailsRejected() {
        CollaborativeCollaboratorAPI.Request req=readyRequest();req.fields.put('extentOfCollaboration','');System.assertEquals(false,submit(req).success);
        System.assertEquals(0,[SELECT count() FROM User_Documents__c]);
    }
    @IsTest static void checkboxOrPreliminaryDocumentDoesNotComplete() {
        Additional_Partcipant__c row=member();update new Additional_Partcipant__c(Id=row.Id,DocumentUploaded__c=true);
        String otherStage;for(Schema.PicklistEntry entry:User_Documents__c.Stages__c.getDescribe().getPicklistValues())if(entry.isActive() && entry.getValue()!='Full'){otherStage=entry.getValue();break;}
        if(otherStage!=null)insert new User_Documents__c(Additional_Partcipant__c=row.Id,Proposal__c=row.Proposal__c,Stages__c=otherStage,User_Document_Name__c='fixture.pdf',Document_Link__c='https://example.invalid/fixture.pdf',Upload_Status__c='Submitted/Uploaded');
        System.assertEquals(false,CollaborativeCollaborationRules.evaluate(new Set<Id>{row.Proposal__c}).get(row.Proposal__c).complete);
        Scheme_Section__c section=[SELECT Id FROM Scheme_Section__c WHERE Section_Name__c='Collaboration' LIMIT 1];
        Database.SaveResult result=Database.update(new Scheme_Section__c(Id=section.Id,Data_Filled_Successfully__c=true),false);System.assertEquals(false,result.isSuccess());
        delete row;System.assertEquals(true,CollaborativeCollaborationRules.evaluate(new Set<Id>{row.Proposal__c}).get(row.Proposal__c).complete);
        update new Proposal__c(Id=row.Proposal__c,Scientific_Medical_Academic_colleagues__c=true);System.assertEquals(false,CollaborativeCollaborationRules.evaluate(new Set<Id>{row.Proposal__c}).get(row.Proposal__c).complete);
    }
    @IsTest static void ecfIsExcluded() {
        CollaborativeCollaboratorAPI.Request req=invitation();Additional_Partcipant__c row=member();
        update new Proposal__c(Id=row.Proposal__c,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId());
        System.assertEquals(false,load(req).success);System.assertEquals(0,CollaborativeCollaborationRules.evaluate(new Set<Id>{row.Proposal__c}).size());
    }
    @IsTest static void finalSubmissionCannotBypassMissingDocuments() {
        Test.setMock(HttpCalloutMock.class,new ProviderMock());
        Additional_Partcipant__c row=member();
        Account institution=new Account(Name='Collaborator submission fixture');insert institution;
        Contact lead=[SELECT Id FROM Contact WHERE LastName='CollaboratorLeadFixture' LIMIT 1];
        lead.AccountId=institution.Id;update lead;
        Contact sponsor=new Contact(LastName='CollaboratorSponsorFixture',AccountId=institution.Id,Email='sponsor@example.invalid');insert sponsor;
        insert new Proposal_Participant_Association__c(Proposal__c=row.Proposal__c,Participant__c=sponsor.Id,Roles__c='Sponsor',Notify_through_Email__c=false,Document_Uploaded_for_Full__c=true,Document_URL_for_Full__c='https://example.invalid/host.pdf',Document_Status_for_Full__c='Submitted');
        System.assertEquals(true,CollaborativeSponsorRules.evaluate(new Set<Id>{row.Proposal__c}).get(row.Proposal__c).complete,'Sponsor prerequisites must pass so this test isolates collaboration.');
        System.assertEquals(false,CollaborativeCollaborationRules.evaluate(new Set<Id>{row.Proposal__c}).get(row.Proposal__c).complete);
        Database.SaveResult result=Database.update(new Proposal__c(Id=row.Proposal__c,Proposal_Status__c='Submitted',Peer_Application_Stage__c='Final Submit'),false);
        System.assertEquals(false,result.isSuccess());
        Boolean found=false;List<String> messages=new List<String>();
        for(Database.Error error:result.getErrors()){messages.add(error.getMessage());if(error.getMessage().contains('support document'))found=true;}
        System.assert(found,'The collaboration guard must reject missing support documents: '+String.join(messages,' '));
    }
}