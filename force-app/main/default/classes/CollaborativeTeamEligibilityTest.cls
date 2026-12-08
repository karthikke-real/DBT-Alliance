@IsTest
private class CollaborativeTeamEligibilityTest {
    @TestSetup static void fixtures() {
        List<Contact> people=new List<Contact>{new Contact(LastName='TeamEligibilityLead'),new Contact(LastName='TeamEligibilityMember'),new Contact(LastName='TeamEligibilityOther')};insert people;
        Yearly_Schemes__c year=new Yearly_Schemes__c(Deactivation_Reason__c='Isolated Apex test fixture');insert year;
        Proposal__c proposal=new Proposal__c(Yearly_Scheme__c=year.Id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Catalytic_Collaborative_Grants_CCG').getRecordTypeId(),Proposal_Status__c='Draft',Application_Stages__c='Full');insert proposal;
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=people[0].Id,Type__c='Applicant',PI_Role__c='Team Lead PI'),
            new Applicant_Proposal_Association__c(Proposal__c=proposal.Id,Contact__c=people[1].Id,Type__c='Applicant',PI_Role__c='Team PI',Team_Interest_Confirmed_At__c=System.now())
        };
        insert new List<Eligibility_Question__c>{
            new Eligibility_Question__c(Yearly_Scheme__c=year.Id,Question_Text__c='Lead experience',Data_Type__c='Number',Minimum_Value__c=10,Applies_To_Role__c='Team Lead PI'),
            new Eligibility_Question__c(Yearly_Scheme__c=year.Id,Question_Text__c='Team experience',Data_Type__c='Number',Minimum_Value__c=3,Applies_To_Role__c='Team PI'),
            new Eligibility_Question__c(Yearly_Scheme__c=year.Id,Question_Text__c='Employment',Data_Type__c='Boolean',Allowed_Values__c='Yes',Applies_To_Role__c='All PIs')
        };
    }
    private static Applicant_Proposal_Association__c member() {return [SELECT Id,Contact__c,Proposal__c,Team_Eligibility_Confirmed_At__c FROM Applicant_Proposal_Association__c WHERE Contact__r.LastName='TeamEligibilityMember' LIMIT 1];}
    private static CollaborativeTeamEligibilityAPI.Request request() {
        Applicant_Proposal_Association__c row=member();CollaborativeTeamEligibilityAPI.Request req=new CollaborativeTeamEligibilityAPI.Request();req.proposalId=row.Proposal__c;req.actorContactId=row.Contact__c;req.answers=new List<CollaborativeEligibilityValidator.Answer>();
        for(Eligibility_Question__c question:[SELECT Id,Data_Type__c FROM Eligibility_Question__c WHERE Applies_To_Role__c!='Team Lead PI']) {
            CollaborativeEligibilityValidator.Answer answer=new CollaborativeEligibilityValidator.Answer();answer.eligibilityQuestionId=question.Id;answer.answer=question.Data_Type__c=='Number'?'3':'Yes';req.answers.add(answer);
        }
        return req;
    }
    private static CollaborativeTeamEligibilityAPI.Response save(CollaborativeTeamEligibilityAPI.Request req) {RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.requestBody=Blob.valueOf(JSON.serialize(req));return CollaborativeTeamEligibilityAPI.save();}
    private static CollaborativeTeamEligibilityAPI.Response load(CollaborativeTeamEligibilityAPI.Request req) {RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.addParameter('proposalId',String.valueOf(req.proposalId));RestContext.request.addParameter('actorContactId',String.valueOf(req.actorContactId));return CollaborativeTeamEligibilityAPI.load();}
    private static void passing(String scheme) {
        CollaborativeTeamEligibilityAPI.Request req=request();update new Proposal__c(Id=req.proposalId,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId());
        System.assertEquals(true,load(req).required);
        Test.startTest();CollaborativeTeamEligibilityAPI.Response result=save(req);Test.stopTest();
        System.assertEquals(true,result.success,'Should save Team PI answers: '+result.message);System.assertEquals(false,result.required);
        System.assertNotEquals(null,member().Team_Eligibility_Confirmed_At__c);
        List<Eligibility_Response__c> answers=[SELECT Applicant_Proposal_Association__c,Passed__c,Configuration_Snapshot__c,Eligibility_Question__r.Applies_To_Role__c FROM Eligibility_Response__c];
        System.assertEquals(2,answers.size());
        for(Eligibility_Response__c answer:answers) {System.assertEquals(member().Id,answer.Applicant_Proposal_Association__c);System.assertEquals(true,answer.Passed__c);System.assertNotEquals('Team Lead PI',answer.Eligibility_Question__r.Applies_To_Role__c);System.assert(answer.Configuration_Snapshot__c.contains('"evaluatedRole":"Team PI"'));}
        System.assertEquals(false,load(req).required);System.assertEquals(true,save(req).success);System.assertEquals(2,[SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void ccgPassingAndRetry() {passing('Catalytic_Collaborative_Grants_CCG');}
    @IsTest static void mcgPassingAndRetry() {passing('Multi_institutional_Collaborative_Grants_MCG');}
    @IsTest static void cdgPassingAndRetry() {passing('Career_Development_Grants_CDG');}
    @IsTest static void failingAnswerDoesNotComplete() {
        CollaborativeTeamEligibilityAPI.Request req=request();for(CollaborativeEligibilityValidator.Answer answer:req.answers)answer.answer='No';
        System.assertEquals(false,save(req).success);System.assertEquals(null,member().Team_Eligibility_Confirmed_At__c);System.assertEquals(0,[SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void missingAndDuplicateAnswersRejected() {
        CollaborativeTeamEligibilityAPI.Request req=request();req.answers.remove(0);System.assertEquals(false,save(req).success);
        req=request();req.answers.add(req.answers[0]);System.assertEquals(false,save(req).success);System.assertEquals(null,member().Team_Eligibility_Confirmed_At__c);
    }
    @IsTest static void leadAndNonMemberRejected() {
        CollaborativeTeamEligibilityAPI.Request req=request();req.actorContactId=[SELECT Id FROM Contact WHERE LastName='TeamEligibilityLead' LIMIT 1].Id;
        System.assertEquals(false,load(req).required);System.assertEquals(false,save(req).success);
        req.actorContactId=[SELECT Id FROM Contact WHERE LastName='TeamEligibilityOther' LIMIT 1].Id;System.assertEquals(false,load(req).success);System.assertEquals(false,save(req).success);
    }
    @IsTest static void removedMemberRejected() {
        CollaborativeTeamEligibilityAPI.Request req=request();delete member();System.assertEquals(false,save(req).success);
    }
    @IsTest static void emptyConfigurationCompletesWithoutQuestions() {
        CollaborativeTeamEligibilityAPI.Request req=request();delete [SELECT Id FROM Eligibility_Question__c];req.answers.clear();System.assertEquals(true,save(req).success);System.assertEquals(false,load(req).required);System.assertNotEquals(null,member().Team_Eligibility_Confirmed_At__c);System.assertEquals(0,[SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void noApplicableQuestionsStillCompletesOnce() {
        CollaborativeTeamEligibilityAPI.Request req=request();delete [SELECT Id FROM Eligibility_Question__c WHERE Applies_To_Role__c!='Team Lead PI'];req.answers.clear();
        System.assertEquals(true,save(req).success);System.assertEquals(false,load(req).required);System.assertNotEquals(null,member().Team_Eligibility_Confirmed_At__c);System.assertEquals(0,[SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void updatedRulesAndLeadQuestionRejected() {
        CollaborativeTeamEligibilityAPI.Request req=request();Eligibility_Question__c question=[SELECT Id FROM Eligibility_Question__c WHERE Applies_To_Role__c='Team PI' LIMIT 1];update new Eligibility_Question__c(Id=question.Id,Minimum_Value__c=4);CollaborativeTeamEligibilityAPI.Response failed=save(req);System.assertEquals(true,failed.success);System.assertEquals(false,failed.eligible);System.assertEquals('Not Eligible',failed.participationStatus);
        update new Eligibility_Question__c(Id=question.Id,Minimum_Value__c=3);
        req=request();CollaborativeEligibilityValidator.Answer extra=new CollaborativeEligibilityValidator.Answer();extra.eligibilityQuestionId=[SELECT Id FROM Eligibility_Question__c WHERE Applies_To_Role__c='Team Lead PI' LIMIT 1].Id;extra.answer='20';req.answers.add(extra);System.assertEquals(false,save(req).success);
    }
    @IsTest static void ecfIsExcluded() {
        CollaborativeTeamEligibilityAPI.Request req=request();update new Proposal__c(Id=req.proposalId,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId());System.assertEquals(false,load(req).success);System.assertEquals(false,save(req).success);
    }

    @IsTest static void consentIsRequiredAndDeclineBlocksAssessment() {
        CollaborativeTeamEligibilityAPI.Request req=request();
        update new Applicant_Proposal_Association__c(Id=member().Id,Team_Interest_Confirmed_At__c=null);
        System.assertEquals(true,load(req).interestRequired);
        System.assertEquals(false,save(req).success);
        req.action='interest';System.assertEquals(false,save(req).interestRequired);
        req.action='decline';System.assertEquals('Not Interested',save(req).participationStatus);
        req.action='assess';System.assertEquals(false,save(req).success);
        System.assertEquals(0,[SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void validFailedAssessmentIsRecordedAndCanBeCorrected() {
        CollaborativeTeamEligibilityAPI.Request req=request();
        for(CollaborativeEligibilityValidator.Answer answer:req.answers) if(answer.answer=='3') answer.answer='2';
        CollaborativeTeamEligibilityAPI.Response result=save(req);
        System.assertEquals(true,result.success);System.assertEquals(false,result.eligible);
        System.assertEquals('Not Eligible',result.participationStatus);System.assertEquals(true,result.required);
        System.assertEquals(1,[SELECT count() FROM Eligibility_Response__c WHERE Passed__c=false]);
        System.assertEquals(null,member().Team_Eligibility_Confirmed_At__c);
        req=request();result=save(req);System.assertEquals('Accepted',result.participationStatus);
        System.assertEquals(4,[SELECT count() FROM Eligibility_Response__c]);
        System.assertEquals(true,save(req).success);System.assertEquals(4,[SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void acceptedParticipationCannotBeDeclinedThroughEligibility() {
        CollaborativeTeamEligibilityAPI.Request req=request();
        update new Applicant_Proposal_Association__c(Id=member().Id,Team_Eligibility_Confirmed_At__c=System.now(),Team_Participation_Status__c='Accepted');
        req.action='decline';System.assertEquals('Accepted',save(req).participationStatus);
    }
}