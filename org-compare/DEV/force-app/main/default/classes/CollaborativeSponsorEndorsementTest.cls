@IsTest
private class CollaborativeSponsorEndorsementTest {
    private static final String TOKEN='0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    private class ProviderMock implements HttpCalloutMock {
        private Integer status;
        ProviderMock(Integer status){this.status=status;}
        public HttpResponse respond(HttpRequest request){
            System.assertEquals('POST',request.getMethod());System.assert(request.getEndpoint().endsWith('/v2/email/outbound-emails'));
            System.assert(request.getBody().contains('/sponsor-endorsement?ppaId='));System.assert(request.getBody().contains('&amp;expires='));
            System.assert(!request.getBody().contains('amp;amp;'));System.assert(!request.getBody().contains('{{InvitationLink_HTML}}'));
            System.assert(request.getBody().contains('sponsor-team@example.invalid'));
            HttpResponse response=new HttpResponse();response.setStatusCode(status);response.setBody(status==200?' {"MessageId":"mock-only"}':'{"message":"mock-rejection"}');return response;
        }
    }
    private class NoCalloutMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request){System.assert(false,'A changed sponsor recipient must not receive a queued invitation.');return new HttpResponse();}
    }
    @TestSetup static void fixtures(){
        List<Account> institutions=new List<Account>{new Account(Name='Endorsement Lead Institute'),new Account(Name='Endorsement Team Institute')};insert institutions;
        List<Contact> contacts=new List<Contact>{new Contact(LastName='EndorsementLeadFixture',AccountId=institutions[0].Id),new Contact(LastName='EndorsementTeamFixture',AccountId=institutions[1].Id),new Contact(FirstName='Lead',LastName='EndorsementSponsorLeadFixture',AccountId=institutions[0].Id,Email='sponsor-lead@example.invalid'),new Contact(FirstName='Team',LastName='EndorsementSponsorTeamFixture',AccountId=institutions[1].Id,Email='sponsor-team@example.invalid')};insert contacts;
        Yearly_Schemes__c year=new Yearly_Schemes__c(Deactivation_Reason__c='Isolated Apex test fixture');insert year;
        Proposal__c proposal=new Proposal__c(Yearly_Scheme__c=year.Id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Catalytic_Collaborative_Grants_CCG').getRecordTypeId(),Proposal_Status__c='Draft',Application_Stages__c='Full');insert proposal;
        List<Applicant_Proposal_Association__c> team=new List<Applicant_Proposal_Association__c>{new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=contacts[0].Id,Type__c='Applicant',PI_Role__c='Team Lead PI'),new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=contacts[1].Id,Type__c='Applicant',PI_Role__c='Team PI')};insert team;
        insert new Scheme_Section__c(Applicant_Proposal_Association__c=team[0].Id,Section_Name__c='Additional Role',Application_Stages__c='Full',Data_Filled_Successfully__c=false);
        insert new List<Proposal_Participant_Association__c>{new Proposal_Participant_Association__c(Proposal__c=proposal.Id,Participant__c=contacts[2].Id,Roles__c='Sponsor',Notify_through_Email__c=false,Re_Notify_Count__c=0,Document_Uploaded_for_Full__c=true,Document_Status_for_Full__c='Submitted',Document_URL_for_Full__c='https://example.invalid/lead-endorsement.pdf'),new Proposal_Participant_Association__c(Proposal__c=proposal.Id,Participant__c=contacts[3].Id,Roles__c='Sponsor',Notify_through_Email__c=false,Re_Notify_Count__c=0,Document_Uploaded_for_Full__c=false,Document_Status_for_Full__c='Pending')};
        if([SELECT count() FROM EmailTemplate WHERE DeveloperName='Collaborative_Sponsor_Endorsement' AND IsActive=true]==0)insert new EmailTemplate(Name='Collaborative Sponsor Endorsement',DeveloperName='Collaborative_Sponsor_Endorsement',FolderId=UserInfo.getUserId(),TemplateType='custom',IsActive=true,Subject='Sponsor endorsement {{ProposalId}}',HtmlValue='<p>{{FirstName}} {{LastName}}</p><a href="{{InvitationLink_HTML}}">Endorse</a>',Body='{{InvitationLink_HTML}}');
    }
    private static Proposal_Participant_Association__c sponsor(Boolean lead){String name=lead?'EndorsementSponsorLeadFixture':'EndorsementSponsorTeamFixture';return [SELECT Id,Proposal__c,Participant__c,Participant__r.AccountId,Invitation_Link__c,Email_Sent__c,Notify_through_Email__c,Re_Notify_Count__c,Document_Status_for_Full__c,Document_Uploaded_for_Full__c,Document_URL_for_Full__c FROM Proposal_Participant_Association__c WHERE Participant__r.LastName=:name LIMIT 1];}
    private static CollaborativeSponsorEndorsementAPI.Request invitation(Boolean lead){
        Test.setMock(HttpCalloutMock.class,new ProviderMock(200));Proposal_Participant_Association__c row=sponsor(lead);
        CollaborativeSponsorEndorsementRules.Context context=CollaborativeSponsorEndorsementRules.contexts(new Set<Id>{row.Id}).get(row.Id);
        CollaborativeSponsorEndorsementAPI.Request req=new CollaborativeSponsorEndorsementAPI.Request();req.ppaId=row.Id;req.token=TOKEN;req.expires=Datetime.now().addDays(1).getTime();
        // Avoid queuing a Host portal email in the same-institution authorization case.
        if(lead)row.Notify_through_Email__c=false;else row.Notify_through_Email__c=true;
        row.Invitation_Link__c='https://example.invalid/sponsor-endorsement?ppaId='+row.Id+'&recipient='+CollaborativeSponsorEndorsementRules.fingerprint(context)+'&expires='+req.expires+'&token='+TOKEN;update row;
        if(lead){row.Notify_through_Email__c=true;System.assertEquals(false,context.direct); /* direct API rejects this route before token use */}
        return req;
    }
    private static CollaborativeSponsorEndorsementAPI.Response load(CollaborativeSponsorEndorsementAPI.Request req){RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.addParameter('ppaId',String.valueOf(req.ppaId));RestContext.request.addParameter('expires',String.valueOf(req.expires));RestContext.request.addParameter('token',req.token);return CollaborativeSponsorEndorsementAPI.load();}
    private static CollaborativeSponsorEndorsementAPI.Request ready(){
        CollaborativeSponsorEndorsementAPI.Request req=invitation(false);CollaborativeSponsorEndorsementAPI.Response initial=load(req);System.assertEquals(true,initial.success,'The sponsor invitation should load. '+(initial.message==null?'No API error message.':initial.message));
        req.fields=new Map<String,String>{'title'=>'Dr.','firstName'=>'Updated','lastName'=>'EndorsementSponsorTeamFixture','gender'=>'Male','designation'=>'Professor','department'=>'Research','telephone'=>'1234567890','nationality'=>'Indian'};
        for(String key:initial.options.keySet())if(!initial.options.get(key).isEmpty())req.fields.put(key,initial.options.get(key)[0]);
        req.documentUrl='https://test-bucket.s3.ap-south-1.amazonaws.com/sponsor-endorsements/'+req.ppaId+'/fixture.pdf';return req;
    }
    private static CollaborativeSponsorEndorsementAPI.Response submit(CollaborativeSponsorEndorsementAPI.Request req){RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.requestBody=Blob.valueOf(JSON.serialize(req));return CollaborativeSponsorEndorsementAPI.submit();}
    private static void assertSubmission(String scheme){
        Proposal_Participant_Association__c row=sponsor(false);update new Proposal__c(Id=row.Proposal__c,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId());
        CollaborativeSponsorEndorsementAPI.Request req=ready();req.fields.put('email','changed@example.invalid');req.fields.put('AccountId',String.valueOf(sponsor(true).Participant__r.AccountId));
        CollaborativeSponsorEndorsementAPI.Response saved=submit(req);System.assertEquals(true,saved.success,'The endorsement should save. '+(saved.message==null?'No API error message.':saved.message));
        System.assertEquals(true,sponsor(false).Document_Uploaded_for_Full__c);System.assertEquals('Submitted',sponsor(false).Document_Status_for_Full__c);System.assertEquals(req.documentUrl,sponsor(false).Document_URL_for_Full__c);
        Contact person=[SELECT FirstName,Email,AccountId FROM Contact WHERE Id=:row.Participant__c];System.assertEquals('Updated',person.FirstName);System.assertEquals('sponsor-team@example.invalid',person.Email);System.assertEquals(row.Participant__r.AccountId,person.AccountId);
        System.assertEquals(false,load(req).canSubmit);System.assertEquals(true,submit(req).success,'Accepted retry is harmless.');
        req.documentUrl='https://test-bucket.s3.ap-south-1.amazonaws.com/sponsor-endorsements/'+req.ppaId+'/replacement.pdf';System.assertEquals(false,submit(req).success,'Submitted endorsement is locked until reopened or ReSubmit.');
        if(scheme!='Multi_institutional_Collaborative_Grants_MCG')System.assertEquals(true,[SELECT Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Section_Name__c='Additional Role' LIMIT 1].Data_Filled_Successfully__c);
    }
    @IsTest static void ccgSubmission(){assertSubmission('Catalytic_Collaborative_Grants_CCG');}
    @IsTest static void cdgSubmission(){assertSubmission('Career_Development_Grants_CDG');}
    @IsTest static void mcgSubmission(){assertSubmission('Multi_institutional_Collaborative_Grants_MCG');}
    @IsTest static void missingOrForeignDocumentAndDetailsRejected(){
        CollaborativeSponsorEndorsementAPI.Request req=ready();req.documentUrl=null;System.assertEquals(false,submit(req).success);
        req.documentUrl='https://example.invalid/forged.pdf';System.assertEquals(false,submit(req).success);
        req.documentUrl='https://test-bucket.s3.ap-south-1.amazonaws.com/sponsor-endorsements/'+sponsor(true).Id+'/foreign.pdf';System.assertEquals(false,submit(req).success);
        System.assertEquals(false,sponsor(false).Document_Uploaded_for_Full__c);Id personId=sponsor(false).Participant__c;System.assertEquals('Team',[SELECT FirstName FROM Contact WHERE Id=:personId].FirstName);
        req=ready();req.fields.put('department','');System.assertEquals(false,submit(req).success);
    }
    @IsTest static void expiredInvalidDisabledAndLeadInstitutionLinksRejected(){
        CollaborativeSponsorEndorsementAPI.Request req=invitation(false);req.token='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';System.assertEquals(false,load(req).success);
        req.token=TOKEN;req.expires=Datetime.now().addDays(-1).getTime();System.assertEquals(false,load(req).success);
        req=invitation(false);update new Proposal_Participant_Association__c(Id=req.ppaId,Notify_through_Email__c=false);System.assertEquals(false,load(req).success);
        req=invitation(true);System.assertEquals(false,load(req).success);
    }
    @IsTest static void currentTeamAndAssignmentAreRevalidated(){
        CollaborativeSponsorEndorsementAPI.Request req=invitation(false);Id proposal=sponsor(false).Proposal__c;
        delete [SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c=:proposal AND PI_Role__c='Team PI'];System.assertEquals(false,load(req).success);
    }
    @IsTest static void replacedSponsorAndChangedEmailInvalidateToken(){
        CollaborativeSponsorEndorsementAPI.Request req=invitation(false);Proposal_Participant_Association__c row=sponsor(false);
        Contact replacement=new Contact(LastName='Replacement',AccountId=row.Participant__r.AccountId,Email='replacement@example.invalid');insert replacement;
        update new Proposal_Participant_Association__c(Id=row.Id,Participant__c=replacement.Id);System.assertEquals(false,load(req).success);
        update new Proposal_Participant_Association__c(Id=row.Id,Participant__c=row.Participant__c);
        update new Contact(Id=row.Participant__c,Email='new-email@example.invalid');System.assertEquals(false,load(req).success);
    }
    @IsTest static void changedLeadInstitutionInvalidatesToken(){
        CollaborativeSponsorEndorsementAPI.Request req=invitation(false);Contact lead=[SELECT Id FROM Contact WHERE LastName='EndorsementLeadFixture' LIMIT 1];
        update new Contact(Id=lead.Id,AccountId=sponsor(false).Participant__r.AccountId);System.assertEquals(false,load(req).success);
    }
    // These states represent earlier completed HTTP requests. Do not execute
    // several successful submissions in the same Apex test transaction.
    private static CollaborativeSponsorEndorsementAPI.Request resubmissionRequest(Boolean closed){
        CollaborativeSponsorEndorsementAPI.Request req=ready();
        update new Proposal_Participant_Association__c(Id=req.ppaId,Document_Uploaded_for_Full__c=true,Document_Status_for_Full__c='Submitted',Document_URL_for_Full__c=req.documentUrl);
        if(closed){
            Id proposalId=sponsor(false).Proposal__c;
            update new Proposal__c(Id=proposalId,Proposal_Status__c='Submitted',Peer_Application_Stage__c='Final Submit');
        }
        update new Proposal_Participant_Association__c(Id=req.ppaId,Document_Status_for_Full__c='ReSubmit');
        return req;
    }
    @IsTest static void reSubmitRequiresFreshUpload(){
        CollaborativeSponsorEndorsementAPI.Request req=resubmissionRequest(false);
        Test.startTest();
        CollaborativeSponsorEndorsementAPI.Response initial=load(req);
        System.assertEquals(true,initial.canSubmit);System.assertEquals(true,initial.requiresNewDocument);
        CollaborativeSponsorEndorsementAPI.Response saved=submit(req);
        Test.stopTest();
        System.assertEquals(false,saved.success,'The previous document URL cannot satisfy ReSubmit.');
        System.assertEquals('ReSubmit',sponsor(false).Document_Status_for_Full__c);
    }
    @IsTest static void reSubmitAcceptsRevisedUpload(){
        CollaborativeSponsorEndorsementAPI.Request req=resubmissionRequest(false);
        req.documentUrl='https://test-bucket.s3.ap-south-1.amazonaws.com/sponsor-endorsements/'+req.ppaId+'/revised.pdf';
        Test.startTest();
        CollaborativeSponsorEndorsementAPI.Response saved=submit(req);
        Test.stopTest();
        System.assertEquals(true,saved.success,'A revised endorsement should save: '+(saved.message==null?'No API error message.':saved.message));
        System.assertEquals('ReSubmitted',sponsor(false).Document_Status_for_Full__c);
    }
    @IsTest static void closedProposalNeedsReopenedOtherRoles(){
        CollaborativeSponsorEndorsementAPI.Request req=resubmissionRequest(true);
        req.documentUrl='https://test-bucket.s3.ap-south-1.amazonaws.com/sponsor-endorsements/'+req.ppaId+'/closed.pdf';
        Test.startTest();
        CollaborativeSponsorEndorsementAPI.Response saved=submit(req);
        Test.stopTest();
        System.assertEquals(false,saved.success,'Closed proposals require a reopened Other Roles section.');
        System.assertEquals('ReSubmit',sponsor(false).Document_Status_for_Full__c);
    }
    @IsTest static void reopenedOtherRolesAllowsRevisedUpload(){
        CollaborativeSponsorEndorsementAPI.Request req=resubmissionRequest(true);
        Scheme_Section__c section=[SELECT Id FROM Scheme_Section__c WHERE Section_Name__c='Additional Role' LIMIT 1];
        update new Scheme_Section__c(Id=section.Id,Reopen_Status__c='Reopen');
        req.documentUrl='https://test-bucket.s3.ap-south-1.amazonaws.com/sponsor-endorsements/'+req.ppaId+'/reopened.pdf';
        Test.startTest();
        CollaborativeSponsorEndorsementAPI.Response saved=submit(req);
        Test.stopTest();
        System.assertEquals(true,saved.success,'A reopened endorsement should save: '+(saved.message==null?'No API error message.':saved.message));
        System.assertEquals('ReSubmitted',sponsor(false).Document_Status_for_Full__c);
    }
    @IsTest static void directInvitationUsesSingleEscapedLink(){
        Test.setMock(HttpCalloutMock.class,new ProviderMock(200));Proposal_Participant_Association__c row=sponsor(false);
        Test.startTest();Integer beforeCount=Limits.getQueueableJobs();row.Notify_through_Email__c=true;update row;System.assertEquals(beforeCount+1,Limits.getQueueableJobs());update row;System.assertEquals(beforeCount+1,Limits.getQueueableJobs());Test.stopTest();
        System.assertEquals(true,sponsor(false).Email_Sent__c);System.assert(sponsor(false).Invitation_Link__c.contains('/sponsor-endorsement?ppaId='+row.Id));
    }
    @IsTest static void failedReminderPreservesPriorLink(){
        CollaborativeSponsorEndorsementAPI.Request req=invitation(false);String prior=sponsor(false).Invitation_Link__c;
        Test.setMock(HttpCalloutMock.class,new ProviderMock(503));
        Test.startTest();System.enqueueJob(new CollaborativeSponsorEndorsementJob(new Map<Id,Decimal>{req.ppaId=>0}));Test.stopTest();System.assertEquals(prior,sponsor(false).Invitation_Link__c);System.assertEquals(false,sponsor(false).Email_Sent__c);
    }
    @IsTest static void queuedInvitationCannotFollowChangedEmail(){
        Proposal_Participant_Association__c row=sponsor(false);Test.setMock(HttpCalloutMock.class,new NoCalloutMock());
        Test.startTest();row.Notify_through_Email__c=true;update row;
        update new Contact(Id=row.Participant__c,Email='changed-after-invite@example.invalid');
        Test.stopTest();
        Proposal_Participant_Association__c saved=[SELECT Invitation_Link__c,Email_Sent__c FROM Proposal_Participant_Association__c WHERE Id=:row.Id];
        System.assertEquals(null,saved.Invitation_Link__c);System.assertNotEquals(true,saved.Email_Sent__c);
    }
    @IsTest static void queuedInvitationCannotFollowReassignedSponsor(){
        Proposal_Participant_Association__c row=sponsor(false);
        Contact replacement=new Contact(LastName='QueuedReplacement',AccountId=row.Participant__r.AccountId,Email='replacement-after-invite@example.invalid');insert replacement;
        Test.setMock(HttpCalloutMock.class,new NoCalloutMock());
        Test.startTest();row.Notify_through_Email__c=true;update row;
        update new Proposal_Participant_Association__c(Id=row.Id,Participant__c=replacement.Id);
        Test.stopTest();
        Proposal_Participant_Association__c saved=[SELECT Invitation_Link__c,Email_Sent__c FROM Proposal_Participant_Association__c WHERE Id=:row.Id];
        System.assertEquals(null,saved.Invitation_Link__c);System.assertNotEquals(true,saved.Email_Sent__c);
    }
    @IsTest static void disabledAndStaleRequestsDoNotChangeTheLink(){
        Proposal_Participant_Association__c row=sponsor(false);
        Test.startTest();System.enqueueJob(new CollaborativeSponsorEndorsementJob(new Map<Id,Decimal>{row.Id=>5}));Test.stopTest();
        System.assertEquals(null,sponsor(false).Invitation_Link__c);System.assertNotEquals(true,sponsor(false).Email_Sent__c);
    }
    @IsTest static void ecfRoutingIsExcluded(){
        Proposal_Participant_Association__c row=sponsor(false);update new Proposal__c(Id=row.Proposal__c,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId());
        System.assertEquals(0,CollaborativeSponsorEndorsementRules.contexts(new Set<Id>{row.Id}).size());
    }
}