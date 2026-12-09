@RestResource(urlMapping='/saveRMTBOrRMGProposal')
global without sharing class SaveRMTBOrRMGProposalAPI {
    private static final Set<String> COLLABORATIVE_SCHEMES = new Set<String>{
        'Multi_institutional_Collaborative_Grants_MCG',
        'Catalytic_Collaborative_Grants_CCG',
        'Career_Development_Grants_CDG'
    };

    global class AnswerWrapper {
        public String rmQuestionnaireId;
        public String answer;
    }

    global class RequestWrapper {
        public String yearlySchemeId;
        public String recordTypeDeveloperName;
        public String contactId;   // Contact Id (replaces participantId)
        public List<AnswerWrapper> answers;
        public List<CollaborativeEligibilityValidator.Answer> eligibilityAnswers;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public Id apaId;           // Applicant_Proposal_Association__c Id (replaces ppaId)
        public Integer questionnaireCount;
        public List<Id> proposalQuestionnaireIds;
    }

    private static void fail(RestResponse res, ResponseWrapper out, Integer code, String msg) {
        res.statusCode = code;
        out.success = false;
        out.message = msg;
        res.responseBody = Blob.valueOf(JSON.serialize(out));
    }

    @HttpPost
    global static void saveProposal() {
        RestResponse res = RestContext.response;
        res.addHeader('Content-Type', 'application/json');
        ResponseWrapper out = new ResponseWrapper();
        Savepoint sp;
        List<Eligibility_Response__c> eligibilityResponses = new List<Eligibility_Response__c>();

        try {
            RequestWrapper req = (RequestWrapper) JSON.deserialize(
                RestContext.request.requestBody.toString(), RequestWrapper.class
            );
            Boolean collaborative = req != null && COLLABORATIVE_SCHEMES.contains(req.recordTypeDeveloperName);

            // ---- Validation ----
            if (req == null || String.isBlank(req.yearlySchemeId) ||
                String.isBlank(req.recordTypeDeveloperName) ||
                String.isBlank(req.contactId)) {
                fail(res, out, 400, 'yearlySchemeId, recordTypeDeveloperName and contactId are required');
                return;
            }

            // ---- Record Type lookup ----
            List<RecordType> rts = [
                SELECT Id FROM RecordType
                WHERE SobjectType = 'Proposal__c'
                  AND DeveloperName = :req.recordTypeDeveloperName
                  AND IsActive = true
                LIMIT 1
            ];
            if (rts.isEmpty()) {
                fail(res, out, 400, 'Invalid recordTypeDeveloperName: ' + req.recordTypeDeveloperName);
                return;
            }

            // ---- RM Questionnaire templates (single query) ----
            List<RM_Questionnaire__c> rmQuestions = [
                SELECT Id, Answer__c, Data_Type__c, Display_Order__c, Is_Active__c,
                       Is_Mandatory__c, MaxWord__c, Question__c, Section__c, Picklist_Values__c
                FROM RM_Questionnaire__c
                WHERE Yearly_Schemes__c = :req.yearlySchemeId
                ORDER BY Display_Order__c ASC NULLS LAST
            ];

            Set<Id> validRmIds = new Set<Id>();
            for (RM_Questionnaire__c rm : rmQuestions) {
                validRmIds.add(rm.Id);
            }

            // ---- Answers from payload: rmQuestionnaireId -> answer ----
            Map<Id, String> answerMap = new Map<Id, String>();
            if (req.answers != null) {
                for (AnswerWrapper a : req.answers) {
                    if (String.isBlank(a.rmQuestionnaireId)) {
                        fail(res, out, 400, 'rmQuestionnaireId is required for every answer');
                        return;
                    }
                    Id rmId = (Id) a.rmQuestionnaireId;
                    if (!validRmIds.contains(rmId)) {
                        fail(res, out, 400, 'rmQuestionnaireId ' + rmId + ' does not belong to this Yearly Scheme');
                        return;
                    }
                    if (collaborative && answerMap.containsKey(rmId)) {
                        fail(res, out, 400, 'An eligibility question was answered more than once');
                        return;
                    }
                    answerMap.put(rmId, a.answer);
                }
            }

            if (collaborative) {
                Set<Id> eligibilityIds = new Set<Id>();
                for (RM_Questionnaire__c rm : rmQuestions) {
                    if (rm.Is_Active__c && rm.Section__c == 'Eligibility') {
                        eligibilityIds.add(rm.Id);
                        if (String.isBlank(rm.Question__c) || answerMap.get(rm.Id) != 'Yes') {
                            fail(res, out, 400, 'Answer Yes to every active eligibility question before creating a proposal');
                            return;
                        }
                    }
                }
                if (eligibilityIds.isEmpty() || eligibilityIds.size() != answerMap.size()) {
                    fail(res, out, 400, 'Submit answers for the current active Eligibility questions only');
                    return;
                }
                // Revalidate the independent popup answers against current SF rules.
                eligibilityResponses = CollaborativeEligibilityValidator.evaluate((Id)req.yearlySchemeId, req.eligibilityAnswers);
                // Serialize creation for the same applicant to make retries safe.
                Id contactId = (Id)req.contactId;
                Id yearlySchemeId = (Id)req.yearlySchemeId;
                List<Contact> lockedContact = [SELECT Id FROM Contact WHERE Id = :contactId FOR UPDATE];
                if (lockedContact.isEmpty()) {
                    fail(res, out, 400, 'The applicant Contact could not be found');
                    return;
                }
                Id recordTypeId = rts[0].Id;
                List<Applicant_Proposal_Association__c> existing = [
                    SELECT Id, Proposal__c FROM Applicant_Proposal_Association__c
                    WHERE Contact__c = :contactId AND Type__c = 'Applicant'
                    AND (PI_Role__c = null OR PI_Role__c NOT IN :CollaborativeRoles.MEMBER_ROLES)
                    AND Proposal__r.Yearly_Scheme__c = :yearlySchemeId
                    AND Proposal__r.RecordTypeId = :recordTypeId LIMIT 1
                ];
                if (!existing.isEmpty()) {
                    out.success = true;
                    out.message = 'An application already exists for this grant round';
                    out.proposalId = existing[0].Proposal__c;
                    out.apaId = existing[0].Id;
                    res.statusCode = 200;
                    res.responseBody = Blob.valueOf(JSON.serialize(out));
                    return;
                }
            }

            sp = Database.setSavepoint();

            // ---- 1. Proposal ----
            Proposal__c proposal = new Proposal__c(
                Yearly_Scheme__c = req.yearlySchemeId,
                RecordTypeId     = rts[0].Id
            );
            if (collaborative) {
                proposal.Proposal_Status__c = 'Draft';
                proposal.Application_Stages__c = 'Full';
            }
            insert proposal;

            // ---- 2. Proposal Questionnaires (bulk) ----
            List<Proposal_Questionnaire__c> pqList = new List<Proposal_Questionnaire__c>();
            for (RM_Questionnaire__c rm : rmQuestions) {
                pqList.add(new Proposal_Questionnaire__c(
                    Proposal__c          = proposal.Id,
                    RM_Questionnaire__c  = rm.Id,
                    Answer__c            = answerMap.containsKey(rm.Id) ? answerMap.get(rm.Id) : rm.Answer__c,
                    Data_Type__c         = rm.Data_Type__c,
                    Display_Order__c     = rm.Display_Order__c,
                    Is_Active__c         = rm.Is_Active__c,
                    Is_Mandatory__c      = rm.Is_Mandatory__c,
                    MaxWord__c           = rm.MaxWord__c,
                    Question__c          = rm.Question__c,
                    Section__c           = rm.Section__c,
                    Picklist_Values__c   = rm.Picklist_Values__c
                ));
            }
            if (!pqList.isEmpty()) {
                insert pqList;
            }

            // ---- 3. APA (Applicant_Proposal_Association__c) ----
            Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
                Proposal__c = proposal.Id,
				 Yearly_Scheme__c = req.yearlySchemeId,
                 Is_Coordinator__c = true,
                Contact__c  = req.contactId
            );
            if (collaborative) {
                apa.Type__c = 'Applicant';
                apa.PI_Role__c = 'Team Lead PI';
                apa.Is_Coordinator__c = false;
            }
            insert apa;

            // The parent exists only inside this transaction. Any response DML
            // failure rolls back the Proposal, questionnaires and APA as well.
            for (Eligibility_Response__c response : eligibilityResponses) {
                response.Applicant_Proposal_Association__c = apa.Id;
            }
            if (!eligibilityResponses.isEmpty()) insert eligibilityResponses;

            // ---- Response ----
            out.success = true;
            out.message = 'Proposal created successfully';
            out.proposalId = proposal.Id;
            out.apaId = apa.Id;
            out.questionnaireCount = pqList.size();
            out.proposalQuestionnaireIds = new List<Id>();
            for (Proposal_Questionnaire__c pq : pqList) {
                out.proposalQuestionnaireIds.add(pq.Id);
            }
            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(out));

        } catch (CollaborativeEligibilityValidator.EligibilityException e) {
            if (sp != null) Database.rollback(sp);
            fail(res, out, 400, e.getMessage());
        } catch (Exception e) {
            if (sp != null) {
                Database.rollback(sp);
            }
            fail(res, out, 500, e.getMessage());
        }
    }
}