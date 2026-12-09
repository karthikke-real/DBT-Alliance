@IsTest
private class CollaborativeTeamInvitationTest {
    private static final String TOKEN='0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    @TestSetup static void fixtures() {
        Yearly_Schemes__c year=new Yearly_Schemes__c(Deactivation_Reason__c='Isolated participation test');insert year;
        Proposal__c proposal=new Proposal__c(Yearly_Scheme__c=year.Id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Catalytic_Collaborative_Grants_CCG').getRecordTypeId(),Proposal_Status__c='Draft',Application_Stages__c='Full');insert proposal;
        List<Contact> people=new List<Contact>{new Contact(LastName='ParticipationLead'),new Contact(LastName='ParticipationTeam',Email='team-participation@example.invalid')};insert people;
        insert new List<Applicant_Proposal_Association__c>{new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=people[0].Id,Type__c='Applicant',PI_Role__c='Team Lead PI'),new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=people[1].Id,Type__c='Applicant',PI_Role__c='Team PI',Notify_through_Email__c=false)};
    }
    private static Applicant_Proposal_Association__c row() { return [SELECT Id,Proposal__c,Contact__c,Contact__r.Email,Team_Participation_Status__c,Team_Eligibility_Confirmed_At__c,Email_Sent__c FROM Applicant_Proposal_Association__c WHERE PI_Role__c='Team PI' LIMIT 1]; }
    private static CollaborativeTeamInvitationAPI.Request invitation() {
        Applicant_Proposal_Association__c record=row();
        update new Applicant_Proposal_Association__c(Id=record.Id,Team_Invitation_Token_Hash__c=CollaborativeTeamParticipation.digest(TOKEN,record),Team_Invitation_Expires_At__c=System.now().addDays(1));
        CollaborativeTeamInvitationAPI.Request req=new CollaborativeTeamInvitationAPI.Request();req.apaId=record.Id;req.token=TOKEN;req.action='decline';return req;
    }
    private static CollaborativeTeamInvitationAPI.Response load(CollaborativeTeamInvitationAPI.Request req) {RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.addParameter('apaId',String.valueOf(req.apaId));RestContext.request.addParameter('token',req.token);return CollaborativeTeamInvitationAPI.load();}
    private static CollaborativeTeamInvitationAPI.Response decline(CollaborativeTeamInvitationAPI.Request req) {RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.requestBody=Blob.valueOf(JSON.serialize(req));return CollaborativeTeamInvitationAPI.respond();}
    @IsTest static void readingNeverDeclinesAndConfirmationIsIdempotent() {
        CollaborativeTeamInvitationAPI.Request req=invitation();
        System.assertEquals(true,load(req).success);System.assertEquals(null,row().Team_Participation_Status__c);
        System.assertEquals('Not Interested',decline(req).participationStatus);
        System.assertEquals('Not Interested',decline(req).participationStatus);
        System.assertEquals(0,[SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void staleExpiredAndForgedTokensFail() {
        CollaborativeTeamInvitationAPI.Request req=invitation();req.token='f'.repeat(64);System.assertEquals(false,decline(req).success);
        req.token=TOKEN;update new Applicant_Proposal_Association__c(Id=req.apaId,Team_Invitation_Expires_At__c=System.now().addSeconds(-1));System.assertEquals(false,load(req).success);
        req=invitation();update new Applicant_Proposal_Association__c(Id=req.apaId,Team_Invitation_Token_Hash__c='e'.repeat(64));System.assertEquals(false,decline(req).success);
        System.assertEquals(null,row().Team_Participation_Status__c);
    }
    @IsTest static void changedEmailAndRemovedAssignmentInvalidateLink() {
        CollaborativeTeamInvitationAPI.Request req=invitation();Applicant_Proposal_Association__c record=row();
        update new Contact(Id=record.Contact__c,Email='changed@example.invalid');System.assertEquals(false,decline(req).success);
        req=invitation();delete new Applicant_Proposal_Association__c(Id=req.apaId);System.assertEquals(false,load(req).success);
    }
    @IsTest static void changedRecipientInvalidatesLink() {
        CollaborativeTeamInvitationAPI.Request req=invitation();Contact replacement=new Contact(LastName='ParticipationReplacement',Email='replacement@example.invalid');insert replacement;
        update new Applicant_Proposal_Association__c(Id=req.apaId,Contact__c=replacement.Id);System.assertEquals(false,decline(req).success);
    }
    @IsTest static void acceptedParticipationCannotBeDeclinedByEmail() {
        CollaborativeTeamInvitationAPI.Request req=invitation();update new Applicant_Proposal_Association__c(Id=req.apaId,Team_Participation_Status__c='Accepted',Team_Eligibility_Confirmed_At__c=System.now());
        System.assertEquals(false,decline(req).success);System.assertEquals('Accepted',row().Team_Participation_Status__c);
    }
    @IsTest static void unsupportedActionAndSchemeFail() {
        CollaborativeTeamInvitationAPI.Request req=invitation();req.action='accept';System.assertEquals(false,decline(req).success);
        update new Proposal__c(Id=row().Proposal__c,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId());System.assertEquals(false,load(req).success);
    }
    @IsTest static void mcgAndCdgCanReviewInvitations() {
        CollaborativeTeamInvitationAPI.Request req=invitation();
        for(String scheme:new List<String>{'Multi_institutional_Collaborative_Grants_MCG','Career_Development_Grants_CDG'}) {
            update new Proposal__c(Id=row().Proposal__c,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId());System.assertEquals(true,load(req).success);
        }
    }
    @IsTest static void submissionRequiresAcceptedParticipation() {
        Id proposalId=row().Proposal__c;
        // Assert this rule independently of messages from the other submission
        // triggers. This fixture also lacks sponsor/collaboration completion.
        System.assert(CollaborativeTeamParticipation.pendingProposals(new Set<Id>{proposalId}).contains(proposalId),'A pending Team PI must block submission.');
        Test.startTest();
        Database.SaveResult result=Database.update(new Proposal__c(Id=proposalId,Proposal_Status__c='Submitted',Peer_Application_Stage__c='Final Submit'),false);
        Test.stopTest();
        System.assertEquals(false,result.isSuccess(),'A proposal with a pending Team PI must not submit.');
    }
    @IsTest static void acceptedStatusAlsoRequiresSavedEligibility() {
        Applicant_Proposal_Association__c record=row();Set<Id> proposals=new Set<Id>{record.Proposal__c};
        update new Applicant_Proposal_Association__c(Id=record.Id,Team_Participation_Status__c='Accepted');
        System.assertEquals(true,CollaborativeTeamParticipation.pendingProposals(proposals).contains(record.Proposal__c),'The Accepted label alone must not bypass eligibility.');
        update new Applicant_Proposal_Association__c(Id=record.Id,Team_Eligibility_Confirmed_At__c=System.now());
        System.assertEquals(false,CollaborativeTeamParticipation.pendingProposals(proposals).contains(record.Proposal__c),'Accepted and eligibility-confirmed Team PIs satisfy this rule.');
    }
    @IsTest static void declinedAndIneligibleParticipantsRemainBlocking() {
        Applicant_Proposal_Association__c record=row();Set<Id> proposals=new Set<Id>{record.Proposal__c};
        for(String status:new List<String>{'Not Interested','Not Eligible'}) {
            update new Applicant_Proposal_Association__c(Id=record.Id,Team_Participation_Status__c=status,Team_Eligibility_Confirmed_At__c=System.now());
            System.assertEquals(true,CollaborativeTeamParticipation.pendingProposals(proposals).contains(record.Proposal__c),'An explicit negative response must block even with a stale eligibility timestamp.');
        }
    }
    @IsTest static void legacyConfirmationIsAcceptedUnlessExplicitlyDeclined() {
        Applicant_Proposal_Association__c record=row();record.Team_Eligibility_Confirmed_At__c=System.now();System.assertEquals('Accepted',CollaborativeTeamParticipation.state(record));
        record.Team_Participation_Status__c='Not Interested';System.assertEquals('Not Interested',CollaborativeTeamParticipation.state(record));System.assertEquals(false,CollaborativeTeamParticipation.canInvite(record));
    }
}