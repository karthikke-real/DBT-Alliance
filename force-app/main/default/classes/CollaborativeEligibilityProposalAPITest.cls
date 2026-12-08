@IsTest
private class CollaborativeEligibilityProposalAPITest {
    @TestSetup static void fixtures() {
        Contact applicant = new Contact(LastName = 'EligibilityFixture');
        insert applicant;
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        insert new List<Eligibility_Question__c>{
            new Eligibility_Question__c(Yearly_Scheme__c = year.Id, Question_Text__c = 'Years?', Data_Type__c = 'Number', Minimum_Value__c = 5, Applies_To_Role__c = 'Team Lead PI', Display_Order__c = 1),
            new Eligibility_Question__c(Yearly_Scheme__c = year.Id, Question_Text__c = 'Employment end?', Data_Type__c = 'Date', Reference_Date__c = Date.newInstance(2027, 6, 30), Offset_Months__c = 24, Applies_To_Role__c = 'All PIs', Display_Order__c = 2),
            new Eligibility_Question__c(Yearly_Scheme__c = year.Id, Question_Text__c = 'Degree?', Data_Type__c = 'Picklist', Picklist_Values__c = 'PhD\nMD\nOther', Allowed_Values__c = 'PhD\nMD', Applies_To_Role__c = 'All PIs', Display_Order__c = 3),
            new Eligibility_Question__c(Yearly_Scheme__c = year.Id, Question_Text__c = 'Team only?', Data_Type__c = 'Boolean', Allowed_Values__c = 'Yes', Applies_To_Role__c = 'Team PI', Display_Order__c = 4)
        };
        insert new List<RM_Questionnaire__c>{
            new RM_Questionnaire__c(Yearly_Schemes__c = year.Id, Section__c = 'Eligibility', Is_Active__c = true, Question__c = 'Eligible?', Display_Order__c = 1, Data_Type__c = 'Picklist', Picklist_Values__c = 'Yes,No', Is_Mandatory__c = true),
            new RM_Questionnaire__c(Yearly_Schemes__c = year.Id, Section__c = 'Eligibility', Is_Active__c = true, Question__c = 'Available?', Display_Order__c = 2, Data_Type__c = 'Picklist', Picklist_Values__c = 'Yes,No', Is_Mandatory__c = true)
        };
    }
    private static SaveRMTBOrRMGProposalAPI.RequestWrapper requestFor(String scheme) {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = new SaveRMTBOrRMGProposalAPI.RequestWrapper();
        req.yearlySchemeId = [SELECT Id FROM Yearly_Schemes__c LIMIT 1].Id;
        req.contactId = [SELECT Id FROM Contact WHERE LastName = 'EligibilityFixture' LIMIT 1].Id;
        req.recordTypeDeveloperName = scheme;
        req.answers = new List<SaveRMTBOrRMGProposalAPI.AnswerWrapper>();
        for (RM_Questionnaire__c question : [SELECT Id FROM RM_Questionnaire__c WHERE Yearly_Schemes__c = :req.yearlySchemeId AND Is_Active__c = true AND Section__c = 'Eligibility']) {
            SaveRMTBOrRMGProposalAPI.AnswerWrapper answer = new SaveRMTBOrRMGProposalAPI.AnswerWrapper();
            answer.rmQuestionnaireId = question.Id;
            answer.answer = 'Yes';
            req.answers.add(answer);
        }
        req.eligibilityAnswers = new List<CollaborativeEligibilityValidator.Answer>();
        for (Eligibility_Question__c question : [SELECT Id, Data_Type__c FROM Eligibility_Question__c WHERE Yearly_Scheme__c = :req.yearlySchemeId AND Applies_To_Role__c != 'Team PI' ORDER BY Display_Order__c]) {
            CollaborativeEligibilityValidator.Answer answer = new CollaborativeEligibilityValidator.Answer();
            answer.eligibilityQuestionId = question.Id;
            answer.answer = question.Data_Type__c == 'Number' ? '5' : question.Data_Type__c == 'Date' ? '2029-07-01' : 'PhD';
            req.eligibilityAnswers.add(answer);
        }
        return req;
    }
    private static Map<String,Object> execute(SaveRMTBOrRMGProposalAPI.RequestWrapper req) {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/saveRMTBOrRMGProposal';
        request.httpMethod = 'POST';
        request.requestBody = Blob.valueOf(JSON.serialize(req));
        RestContext.request = request;
        RestContext.response = new RestResponse();
        SaveRMTBOrRMGProposalAPI.saveProposal();
        return (Map<String,Object>)JSON.deserializeUntyped(RestContext.response.responseBody.toString());
    }
    private static void assertCreation(String scheme) {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor(scheme);
        Test.startTest();
        Map<String,Object> result = execute(req);
        Test.stopTest();
        System.assertEquals(true, result.get('success'), String.valueOf(result.get('message')));
        Id proposalId = (Id)(String)result.get('proposalId');
        Id apaId = (Id)(String)result.get('apaId');
        Proposal__c proposal = [SELECT Proposal_Status__c, Application_Stages__c, RecordType.DeveloperName FROM Proposal__c WHERE Id = :proposalId];
        System.assertEquals('Draft', proposal.Proposal_Status__c);
        System.assertEquals('Full', proposal.Application_Stages__c);
        System.assertEquals(scheme, proposal.RecordType.DeveloperName);
        Applicant_Proposal_Association__c apa = [SELECT Type__c, PI_Role__c, Is_Coordinator__c FROM Applicant_Proposal_Association__c WHERE Id = :apaId];
        System.assertEquals('Applicant', apa.Type__c);
        System.assertEquals('Team Lead PI', apa.PI_Role__c);
        System.assertEquals(false, apa.Is_Coordinator__c);
        List<Eligibility_Response__c> responses = [SELECT Answer__c, Passed__c, Evaluated_At__c, Configuration_Snapshot__c, Eligibility_Question__r.Applies_To_Role__c FROM Eligibility_Response__c WHERE Applicant_Proposal_Association__c = :apaId];
        System.assertEquals(3, responses.size());
        for (Eligibility_Response__c response : responses) {
            System.assertEquals(true, response.Passed__c);
            System.assertNotEquals(null, response.Evaluated_At__c);
            System.assertNotEquals('Team PI', response.Eligibility_Question__r.Applies_To_Role__c);
            Map<String, Object> snapshot = (Map<String, Object>)JSON.deserializeUntyped(response.Configuration_Snapshot__c);
            System.assertEquals('Team Lead PI', snapshot.get('evaluatedRole'));
            System.assertNotEquals(null, snapshot.get('questionText'));
        }
        List<Proposal_Questionnaire__c> savedAnswers = [
            SELECT Answer__c FROM Proposal_Questionnaire__c
            WHERE Proposal__c = :proposalId AND Section__c = 'Eligibility'
        ];
        System.assertEquals(2, savedAnswers.size());
        for (Proposal_Questionnaire__c savedAnswer : savedAnswers) {
            System.assertEquals('Yes', savedAnswer.Answer__c);
        }
    }
    @IsTest static void mcgCreation() { assertCreation('Multi_institutional_Collaborative_Grants_MCG'); }
    @IsTest static void ccgCreation() { assertCreation('Catalytic_Collaborative_Grants_CCG'); }
    @IsTest static void cdgCreation() { assertCreation('Career_Development_Grants_CDG'); }
    @IsTest static void noAnswerDoesNotCreateProposal() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Catalytic_Collaborative_Grants_CCG');
        req.answers[0].answer = 'No';
        System.assertEquals(false, execute(req).get('success'));
        System.assertEquals(0, [SELECT count() FROM Proposal__c]);
    }
    @IsTest static void missingAnswerDoesNotCreateProposal() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Career_Development_Grants_CDG');
        req.answers.remove(0);
        System.assertEquals(false, execute(req).get('success'));
        System.assertEquals(0, [SELECT count() FROM Proposal__c]);
    }
    @IsTest static void emptyConfigurationDoesNotCreateProposal() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Multi_institutional_Collaborative_Grants_MCG');
        delete [SELECT Id FROM RM_Questionnaire__c];
        req.answers.clear();
        System.assertEquals(false, execute(req).get('success'));
        System.assertEquals(0, [SELECT count() FROM Proposal__c]);
    }
    @IsTest static void retryReturnsExistingApplication() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Catalytic_Collaborative_Grants_CCG');
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = req.yearlySchemeId, RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(req.recordTypeDeveloperName).getRecordTypeId(), Proposal_Status__c = 'Draft', Application_Stages__c = 'Full');
        insert proposal;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = req.contactId, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI');
        insert apa;
        Test.startTest();
        Map<String,Object> result = execute(req);
        Test.stopTest();
        System.assertEquals(true, result.get('success'));
        System.assertEquals(String.valueOf(proposal.Id), result.get('proposalId'));
        System.assertEquals(String.valueOf(apa.Id), result.get('apaId'));
        System.assertEquals(1, [SELECT count() FROM Proposal__c]);
    }

    @IsTest static void coInvestigatorElsewhereCanStartOwnApplication() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Career_Development_Grants_CDG');
        Proposal__c other = new Proposal__c(Yearly_Scheme__c = req.yearlySchemeId, RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(req.recordTypeDeveloperName).getRecordTypeId(), Proposal_Status__c = 'Draft', Application_Stages__c = 'Full');
        insert other;
        Applicant_Proposal_Association__c member = new Applicant_Proposal_Association__c(Proposal__c = other.Id, Contact__c = req.contactId, Type__c = 'Applicant', PI_Role__c = 'Co-Investigator');
        insert member;
        Test.startTest();
        Map<String,Object> result = execute(req);
        Test.stopTest();
        System.assertEquals(true, result.get('success'), String.valueOf(result.get('message')));
        System.assertNotEquals(String.valueOf(other.Id), result.get('proposalId'));
        System.assertEquals(2, [SELECT count() FROM Proposal__c]);
        System.assertEquals('Team Lead PI', [SELECT PI_Role__c FROM Applicant_Proposal_Association__c WHERE Id = :(Id)(String)result.get('apaId')].PI_Role__c);
    }

    private static void assertRejected(SaveRMTBOrRMGProposalAPI.RequestWrapper req) {
        System.assertEquals(false, execute(req).get('success'));
        System.assertEquals(400, RestContext.response.statusCode);
        System.assertEquals(0, [SELECT count() FROM Proposal__c]);
        System.assertEquals(0, [SELECT count() FROM Applicant_Proposal_Association__c]);
        System.assertEquals(0, [SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void popupMissingAndDuplicateAnswersRejected() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Multi_institutional_Collaborative_Grants_MCG');
        req.eligibilityAnswers = null;
        assertRejected(req);
        req = requestFor('Multi_institutional_Collaborative_Grants_MCG');
        req.eligibilityAnswers.remove(0);
        assertRejected(req);
        req = requestFor('Multi_institutional_Collaborative_Grants_MCG');
        req.eligibilityAnswers.add(req.eligibilityAnswers[0]);
        assertRejected(req);
    }
    @IsTest static void popupNumberAndDateBoundariesRejected() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Catalytic_Collaborative_Grants_CCG');
        req.eligibilityAnswers[0].answer = '4.99';
        assertRejected(req);
        req.eligibilityAnswers[0].answer = 'NaN';
        assertRejected(req);
        req.eligibilityAnswers[0].answer = '5';
        req.eligibilityAnswers[1].answer = '2029-06-30';
        assertRejected(req);
        System.assert(RestContext.response.responseBody.toString().contains('30/06/2029'), 'Date errors must use Indian date format.');
        req.eligibilityAnswers[1].answer = '2030-02-31';
        assertRejected(req);
    }
    @IsTest static void popupUnacceptedDegreeAndForeignQuestionRejected() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Career_Development_Grants_CDG');
        req.eligibilityAnswers[2].answer = 'Other';
        assertRejected(req);
        req.eligibilityAnswers[2].answer = 'PhD';
        req.eligibilityAnswers[2].eligibilityQuestionId = req.contactId;
        assertRejected(req);
    }
    @IsTest static void popupCurrentRulesRecheckedAndEmptyConfigurationAllowed() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Multi_institutional_Collaborative_Grants_MCG');
        update new Eligibility_Question__c(Id = req.eligibilityAnswers[0].eligibilityQuestionId, Minimum_Value__c = 6);
        assertRejected(req);
        delete [SELECT Id FROM Eligibility_Question__c];
        req.eligibilityAnswers.clear();
        // No questions configured for the round: the application opens without an eligibility check.
        System.assertEquals(true, execute(req).get('success'));
        System.assertEquals(0, [SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void onlyTeamQuestionsDoNotBlockLead() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Career_Development_Grants_CDG');
        delete [SELECT Id FROM Eligibility_Question__c WHERE Applies_To_Role__c != 'Team PI'];
        req.eligibilityAnswers.clear();
        System.assertEquals(true, execute(req).get('success'));
        System.assertEquals(0, [SELECT count() FROM Eligibility_Response__c]);
    }
    @IsTest static void successfulRetryDoesNotDuplicateResponses() {
        SaveRMTBOrRMGProposalAPI.RequestWrapper req = requestFor('Catalytic_Collaborative_Grants_CCG');
        Map<String,Object> first = execute(req);
        System.assertEquals(true, first.get('success'));
        Map<String,Object> second = execute(req);
        System.assertEquals(true, second.get('success'));
        System.assertEquals(first.get('apaId'), second.get('apaId'));
        System.assertEquals(1, [SELECT count() FROM Proposal__c]);
        System.assertEquals(3, [SELECT count() FROM Eligibility_Response__c]);
    }
}