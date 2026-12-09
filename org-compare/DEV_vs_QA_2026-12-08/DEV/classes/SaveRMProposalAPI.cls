@RestResource(urlMapping='/saveRMProposal')
global without sharing class SaveRMProposalAPI {

    global class AnswerWrapper {
        public String rmQuestionnaireId;
        public String answer;
    }

    global class RequestWrapper {
        public String yearlySchemeId;
        public String recordTypeDeveloperName;
        public String participantId;   // Contact Id
        public List<AnswerWrapper> answers;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public Id ppaId;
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

        try {
            RequestWrapper req = (RequestWrapper) JSON.deserialize(
                RestContext.request.requestBody.toString(), RequestWrapper.class
            );

            // ---- Validation ----
            if (String.isBlank(req.yearlySchemeId) ||
                String.isBlank(req.recordTypeDeveloperName) ||
                String.isBlank(req.participantId)) {
                fail(res, out, 400, 'yearlySchemeId, recordTypeDeveloperName and participantId are required');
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
                       Is_Mandatory__c, MaxWord__c, Question__c, Section__c,Picklist_Values__c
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
                    answerMap.put(rmId, a.answer);
                }
            }

            sp = Database.setSavepoint();

            // ---- 1. Proposal ----
            Proposal__c proposal = new Proposal__c(
                Yearly_Scheme__c = req.yearlySchemeId,
                RecordTypeId     = rts[0].Id
            );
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

            // ---- 3. PPA ----
            Proposal_Participant_Association__c ppa = new Proposal_Participant_Association__c(
                Proposal__c    = proposal.Id,
                Roles__c= 'Supervisor',
                Participant__c = req.participantId
            );
            insert ppa;

            // ---- Response ----
            out.success = true;
            out.message = 'Proposal created successfully';
            out.proposalId = proposal.Id;
            out.ppaId = ppa.Id;
            out.questionnaireCount = pqList.size();
            out.proposalQuestionnaireIds = new List<Id>();
            for (Proposal_Questionnaire__c pq : pqList) {
                out.proposalQuestionnaireIds.add(pq.Id);
            }
            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(out));

        } catch (Exception e) {
            if (sp != null) {
                Database.rollback(sp);
            }
            fail(res, out, 500, e.getMessage());
        }
    }
}