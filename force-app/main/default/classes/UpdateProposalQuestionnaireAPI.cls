@RestResource(urlMapping='/updateProposalQuestionnaire')
global without sharing class UpdateProposalQuestionnaireAPI {

    global class AnswerWrapper {
        public String rmQuestionnaireId;
        public String answer;
    }

    global class HostAccountDetailsRequest {
        public String hostId;                              // Account Id of the selected host (optional if hostAccountName is sent)
        public String applicantId;                         // OPTIONAL - falls back to Nominee APA Contact
        public String isNonProfit;                         // Is_the_Host_Instituition_not_for_profit__c
        public Boolean proposalInBasicBiomedicalResearch;  // null = leave unchanged

        // Used to create a new Account when hostId is blank.
        // Mirrors HostInput in ProposalDetailsBasicAPI.
        public String hostAccountName;
        public String hostAccountPhone;
        public String hostAccountEmail;
        public String hostAccountDistrict;
        public String hostAccountBillingStreet;
        public String hostAccountBillingCity;
        public String hostAccountBillingState;
        public String hostAccountBillingPostalCode;
        public String hostAccountBillingCountry;
    }

    // NEW
    global class ProjectMilestoneInput {
        public String milestoneId;                    // blank = create, Id = update
        public String milestone;                      // Milestone__c
        public String startDate;                      // yyyy-MM-dd
        public String endDate;                        // yyyy-MM-dd
        public String locationExpectedToDeliver;      // Location_Expected_to_Deliver_Milestone__c
        public String deliverablesMappedToObjective;  // Deliverables_mapped_to_the_objective__c
        public Boolean isDeleted;                     // true = delete this milestone (needs milestoneId)
    }

    global class RequestWrapper {
        public String proposalId;
        public List<AnswerWrapper> answers;
        public HostAccountDetailsRequest hostAccountDetails;
        public List<ProjectMilestoneInput> projectMilestones;   // NEW - null = leave unchanged
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public Integer updatedCount;
        public Integer createdCount;
        public Id hostAssociationId;
        public Id createdHostAccountId;
        public List<Id> projectMilestoneIds;      // NEW - created + updated
        public Integer milestonesDeletedCount;    // NEW
    }

    private static void fail(RestResponse res, ResponseWrapper out, Integer code, String msg) {
        res.statusCode = code;
        out.success = false;
        out.message = msg;
        res.responseBody = Blob.valueOf(JSON.serialize(out));
    }

    @HttpPatch
    global static void updateQuestionnaire() {
        RestResponse res = RestContext.response;
        res.addHeader('Content-Type', 'application/json');
        ResponseWrapper out = new ResponseWrapper();
        Savepoint sp;

        try {
            RequestWrapper req = (RequestWrapper) JSON.deserialize(
                RestContext.request.requestBody.toString(), RequestWrapper.class
            );

            // ---- Validation ----
            if (String.isBlank(req.proposalId)) {
                fail(res, out, 400, 'proposalId is required');
                return;
            }
            if (req.answers == null || req.answers.isEmpty()) {
                fail(res, out, 400, 'answers are required');
                return;
            }

            List<Proposal__c> proposals = [
                SELECT Id, Yearly_Scheme__c, RecordType.DeveloperName
                FROM Proposal__c WHERE Id = :req.proposalId LIMIT 1
            ];
            if (proposals.isEmpty()) {
                fail(res, out, 404, 'Proposal not found');
                return;
            }
            Id schemeId = proposals[0].Yearly_Scheme__c;

            // ---- Answers: rmQuestionnaireId -> answer ----
            Map<Id, String> answerMap = new Map<Id, String>();
            for (AnswerWrapper a : req.answers) {
                if (String.isBlank(a.rmQuestionnaireId)) {
                    fail(res, out, 400, 'rmQuestionnaireId is required for every answer');
                    return;
                }
                answerMap.put((Id) a.rmQuestionnaireId, a.answer);
            }

            // ---- RM templates for the answers sent (single query) ----
            Map<Id, RM_Questionnaire__c> rmMap = new Map<Id, RM_Questionnaire__c>([
                SELECT Id, Data_Type__c, Display_Order__c, Is_Active__c, Is_Mandatory__c,
                       MaxWord__c, Picklist_Values__c, Question__c, Section__c
                FROM RM_Questionnaire__c
                WHERE Yearly_Schemes__c = :schemeId
                  AND Id IN :answerMap.keySet()
            ]);
            for (Id rmId : answerMap.keySet()) {
                if (!rmMap.containsKey(rmId)) {
                    fail(res, out, 400, 'rmQuestionnaireId ' + rmId + ' does not belong to this proposal\'s Yearly Scheme');
                    return;
                }
            }

            // ---- Existing proposal records (single query) ----
            Map<Id, Proposal_Questionnaire__c> existingByRm = new Map<Id, Proposal_Questionnaire__c>();
            for (Proposal_Questionnaire__c pq : [
                SELECT Id, RM_Questionnaire__c, Answer__c
                FROM Proposal_Questionnaire__c
                WHERE Proposal__c = :req.proposalId
                  AND RM_Questionnaire__c IN :answerMap.keySet()
            ]) {
                existingByRm.put(pq.RM_Questionnaire__c, pq);
            }

            // ---- Host details validation (before any DML) ----
            HostAccountDetailsRequest hd = req.hostAccountDetails;
            Id hostAccId;
            Account newHostAccount;   // built here, inserted after savepoint
            Applicant_Host_Association__c existingAssoc;
            Id applicantContactId;

            if (hd != null) {
                if (String.isNotBlank(hd.hostId)) {
                    try {
                        hostAccId = (Id) hd.hostId;
                    } catch (Exception ex) {
                        fail(res, out, 400, 'Invalid hostId: ' + hd.hostId);
                        return;
                    }
                    if (hostAccId.getSObjectType() != Account.SObjectType ||
                        [SELECT COUNT() FROM Account WHERE Id = :hostAccId] == 0) {
                        fail(res, out, 400, 'Host Account not found: ' + hd.hostId);
                        return;
                    }
                } else if (String.isNotBlank(hd.hostAccountName)) {
                    // hostId not passed -> prepare a new Host Account from payload
                    newHostAccount = new Account();
                    newHostAccount.Name = hd.hostAccountName;
                    newHostAccount.Phone = hd.hostAccountPhone;
                    newHostAccount.Email__c = hd.hostAccountEmail;
                    newHostAccount.District__c = hd.hostAccountDistrict;
                    newHostAccount.BillingStreet = hd.hostAccountBillingStreet;
                    newHostAccount.BillingCity = hd.hostAccountBillingCity;
                    newHostAccount.BillingState = hd.hostAccountBillingState;
                    newHostAccount.BillingPostalCode = hd.hostAccountBillingPostalCode;
                    newHostAccount.BillingCountry = hd.hostAccountBillingCountry;
                    newHostAccount.Type = 'Host';
                }

                List<Applicant_Host_Association__c> assocs = [
                    SELECT Id FROM Applicant_Host_Association__c
                    WHERE Proposal__c = :req.proposalId
                    LIMIT 1
                ];
                if (!assocs.isEmpty()) {
                    existingAssoc = assocs[0];
                } else if (hostAccId != null || newHostAccount != null) {
                    // creating a new association needs the applicant (required field)
                    if (String.isNotBlank(hd.applicantId)) {
                        // 1) applicantId passed in payload
                        try {
                            applicantContactId = (Id) hd.applicantId;
                        } catch (Exception ex) {
                            fail(res, out, 400, 'Invalid applicantId: ' + hd.applicantId);
                            return;
                        }
                    } else {
                        // 2) fall back to Nominee on Applicant_Proposal_Association__c
                        List<Applicant_Proposal_Association__c> apas = [
                            SELECT Contact__c
                            FROM Applicant_Proposal_Association__c
                            WHERE Proposal__c = :req.proposalId
                              AND Type__c = 'Nominee'
                              AND Contact__c != null
                            LIMIT 1
                        ];
                        if (apas.isEmpty()) {
                            fail(res, out, 400, 'applicantId not passed and no Nominee found on Applicant Proposal Association for this proposal');
                            return;
                        }
                        applicantContactId = apas[0].Contact__c;
                    }
                }

                // RMG validation (applicant Current Organisation must match the Host) is disabled for now.
                /*
                // ---- RMG: applicant's Current Organisation must match the Host ----
                if (proposals[0].RecordType.DeveloperName == 'RM_Grants_RMG'
                    && (hostAccId != null || newHostAccount != null)) {

                    Id rmgApplicantId = applicantContactId;
                    if (rmgApplicantId == null && String.isNotBlank(hd.applicantId)) {
                        try {
                            rmgApplicantId = (Id) hd.applicantId;
                        } catch (Exception ex) {
                            fail(res, out, 400, 'Invalid applicantId: ' + hd.applicantId);
                            return;
                        }
                    }
                    if (rmgApplicantId == null) {
                        List<Applicant_Proposal_Association__c> rmgApas = [
                            SELECT Contact__c
                            FROM Applicant_Proposal_Association__c
                            WHERE Proposal__c = :req.proposalId
                              AND Type__c = 'Nominee'
                              AND Contact__c != null
                            LIMIT 1
                        ];
                        if (!rmgApas.isEmpty()) rmgApplicantId = rmgApas[0].Contact__c;
                    }

                    if (rmgApplicantId != null) {
                        List<Contact> applicants = [
                            SELECT Id, AccountId FROM Contact WHERE Id = :rmgApplicantId LIMIT 1
                        ];
                        if (!applicants.isEmpty()) {
                            if (applicants[0].AccountId == null) {
                                fail(res, out, 400, 'Please add Current Organisation in Profile');
                                return;
                            }
                            // a brand-new host account can never equal the applicant's existing account
                            if (hostAccId == null || applicants[0].AccountId != hostAccId) {
                                fail(res, out, 400, 'Host Institute and Current Organisation needs to be same');
                                return;
                            }
                        }
                    }
                }
                */
            }

            // ---- NEW: Project Milestones validation (before any DML) ----
            List<Project_Milestone__c> milestonesToUpsert = new List<Project_Milestone__c>();
            List<Project_Milestone__c> milestonesToDelete = new List<Project_Milestone__c>();

            if (req.projectMilestones != null && !req.projectMilestones.isEmpty()) {

                // Collect ids sent, and make sure they belong to this proposal
                Set<Id> sentIds = new Set<Id>();
                for (ProjectMilestoneInput m : req.projectMilestones) {
                    if (String.isNotBlank(m.milestoneId)) {
                        try {
                            sentIds.add((Id) m.milestoneId);
                        } catch (Exception ex) {
                            fail(res, out, 400, 'Invalid milestoneId: ' + m.milestoneId);
                            return;
                        }
                    }
                }

                Map<Id, Project_Milestone__c> ownedMilestones = new Map<Id, Project_Milestone__c>();
                if (!sentIds.isEmpty()) {
                    ownedMilestones = new Map<Id, Project_Milestone__c>([
                        SELECT Id FROM Project_Milestone__c
                        WHERE Proposal__c = :req.proposalId
                          AND Id IN :sentIds
                    ]);
                }

                for (ProjectMilestoneInput m : req.projectMilestones) {
                    Boolean hasId = String.isNotBlank(m.milestoneId);
                    Boolean markedDelete = (m.isDeleted == true);

                    if (hasId && !ownedMilestones.containsKey((Id) m.milestoneId)) {
                        fail(res, out, 400, 'milestoneId ' + m.milestoneId + ' does not belong to this proposal');
                        return;
                    }

                    if (markedDelete) {
                        if (hasId) {
                            milestonesToDelete.add(new Project_Milestone__c(Id = (Id) m.milestoneId));
                        }
                        continue;   // nothing to delete for an unsaved row
                    }

                    Date sd;
                    Date ed;
                    try {
                        if (String.isNotBlank(m.startDate)) sd = Date.valueOf(m.startDate);
                    } catch (Exception ex) {
                        fail(res, out, 400, 'Invalid startDate (use yyyy-MM-dd): ' + m.startDate);
                        return;
                    }
                    try {
                        if (String.isNotBlank(m.endDate)) ed = Date.valueOf(m.endDate);
                    } catch (Exception ex) {
                        fail(res, out, 400, 'Invalid endDate (use yyyy-MM-dd): ' + m.endDate);
                        return;
                    }
                    if (sd != null && ed != null && ed < sd) {
                        fail(res, out, 400, 'endDate cannot be before startDate for milestone: ' + m.milestone);
                        return;
                    }

                    Project_Milestone__c pm = new Project_Milestone__c();
                    if (hasId) {
                        pm.Id = (Id) m.milestoneId;
                    } else {
                        pm.Proposal__c = req.proposalId;   // set only on create
                    }
                    pm.Milestone__c = m.milestone;
                    pm.Start_Date__c = sd;
                    pm.End_Date__c = ed;
                    pm.Location_Expected_to_Deliver_Milestone__c = m.locationExpectedToDeliver;
                    pm.Deliverables_mapped_to_the_objective__c = m.deliverablesMappedToObjective;
                    milestonesToUpsert.add(pm);
                }
            }

            // ---- Split into update / insert ----
            List<Proposal_Questionnaire__c> toUpdate = new List<Proposal_Questionnaire__c>();
            List<Proposal_Questionnaire__c> toInsert = new List<Proposal_Questionnaire__c>();

            for (Id rmId : answerMap.keySet()) {
                if (existingByRm.containsKey(rmId)) {
                    Proposal_Questionnaire__c pq = existingByRm.get(rmId);
                    pq.Answer__c = answerMap.get(rmId);
                    toUpdate.add(pq);
                } else {
                    RM_Questionnaire__c rm = rmMap.get(rmId);
                    toInsert.add(new Proposal_Questionnaire__c(
                        Proposal__c         = req.proposalId,
                        RM_Questionnaire__c = rmId,
                        Answer__c           = answerMap.get(rmId),
                        Data_Type__c        = rm.Data_Type__c,
                        Display_Order__c    = rm.Display_Order__c,
                        Is_Active__c        = rm.Is_Active__c,
                        Is_Mandatory__c     = rm.Is_Mandatory__c,
                        MaxWord__c          = rm.MaxWord__c,
                        Question__c         = rm.Question__c,
                        Section__c          = rm.Section__c,
                        Picklist_Values__c  = rm.Picklist_Values__c
                    ));
                }
            }

            sp = Database.setSavepoint();
            if (!toUpdate.isEmpty()) update toUpdate;
            if (!toInsert.isEmpty()) insert toInsert;

            // ---- Create new Host Account if hostId was not passed ----
            if (newHostAccount != null) {
                insert newHostAccount;
                hostAccId = newHostAccount.Id;
                out.createdHostAccountId = newHostAccount.Id;
            }

            // ---- Host association + Proposal checkbox ----
            if (hd != null) {
                if (existingAssoc != null) {
                    if (hostAccId != null)        existingAssoc.Host__c = hostAccId;
                    if (hd.isNonProfit != null)   existingAssoc.Is_the_Host_Instituition_not_for_profit__c = hd.isNonProfit;
                    update existingAssoc;
                    out.hostAssociationId = existingAssoc.Id;
                } else if (hostAccId != null) {
                    Applicant_Host_Association__c newAssoc = new Applicant_Host_Association__c(
                        Proposal__c = req.proposalId,
                        Applicant__c = applicantContactId,
                        Host__c = hostAccId,
                        Is_the_Host_Instituition_not_for_profit__c = hd.isNonProfit
                    );
                    insert newAssoc;
                    out.hostAssociationId = newAssoc.Id;
                }

                if (hd.proposalInBasicBiomedicalResearch != null) {
                    update new Proposal__c(
                        Id = req.proposalId,
                        Proposal_In_Basic_Biomedical_Research__c = hd.proposalInBasicBiomedicalResearch
                    );
                }
            }

            // ---- NEW: Project Milestones DML ----
            out.projectMilestoneIds = new List<Id>();
            if (!milestonesToUpsert.isEmpty()) {
                upsert milestonesToUpsert;
                for (Project_Milestone__c pm : milestonesToUpsert) {
                    out.projectMilestoneIds.add(pm.Id);
                }
            }
            if (!milestonesToDelete.isEmpty()) {
                delete milestonesToDelete;
            }
            out.milestonesDeletedCount = milestonesToDelete.size();

            out.success = true;
            out.message = 'Questionnaire saved successfully';
            out.proposalId = req.proposalId;
            out.updatedCount = toUpdate.size();
            out.createdCount = toInsert.size();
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









/*
@RestResource(urlMapping='/updateProposalQuestionnaire')
global without sharing class UpdateProposalQuestionnaireAPI {

    global class AnswerWrapper {
        public String rmQuestionnaireId;
        public String answer;
    }

    global class HostAccountDetailsRequest {
        public String hostId;                              // Account Id of the selected host (optional if hostAccountName is sent)
        public String applicantId;                         // OPTIONAL - falls back to Nominee APA Contact
        public String isNonProfit;                         // Is_the_Host_Instituition_not_for_profit__c
        public Boolean proposalInBasicBiomedicalResearch;  // null = leave unchanged

        // Used to create a new Account when hostId is blank.
        // Mirrors HostInput in ProposalDetailsBasicAPI.
        public String hostAccountName;
        public String hostAccountPhone;
        public String hostAccountEmail;
        public String hostAccountDistrict;
        public String hostAccountBillingStreet;
        public String hostAccountBillingCity;
        public String hostAccountBillingState;
        public String hostAccountBillingPostalCode;
        public String hostAccountBillingCountry;
    }

    global class RequestWrapper {
        public String proposalId;
        public List<AnswerWrapper> answers;
        public HostAccountDetailsRequest hostAccountDetails;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public Integer updatedCount;
        public Integer createdCount;
        public Id hostAssociationId;
        public Id createdHostAccountId;
    }

    private static void fail(RestResponse res, ResponseWrapper out, Integer code, String msg) {
        res.statusCode = code;
        out.success = false;
        out.message = msg;
        res.responseBody = Blob.valueOf(JSON.serialize(out));
    }

    @HttpPatch
    global static void updateQuestionnaire() {
        RestResponse res = RestContext.response;
        res.addHeader('Content-Type', 'application/json');
        ResponseWrapper out = new ResponseWrapper();
        Savepoint sp;

        try {
            RequestWrapper req = (RequestWrapper) JSON.deserialize(
                RestContext.request.requestBody.toString(), RequestWrapper.class
            );

            // ---- Validation ----
            if (String.isBlank(req.proposalId)) {
                fail(res, out, 400, 'proposalId is required');
                return;
            }
            if (req.answers == null || req.answers.isEmpty()) {
                fail(res, out, 400, 'answers are required');
                return;
            }

            List<Proposal__c> proposals = [
                SELECT Id, Yearly_Scheme__c FROM Proposal__c WHERE Id = :req.proposalId LIMIT 1
            ];
            if (proposals.isEmpty()) {
                fail(res, out, 404, 'Proposal not found');
                return;
            }
            Id schemeId = proposals[0].Yearly_Scheme__c;

            // ---- Answers: rmQuestionnaireId -> answer ----
            Map<Id, String> answerMap = new Map<Id, String>();
            for (AnswerWrapper a : req.answers) {
                if (String.isBlank(a.rmQuestionnaireId)) {
                    fail(res, out, 400, 'rmQuestionnaireId is required for every answer');
                    return;
                }
                answerMap.put((Id) a.rmQuestionnaireId, a.answer);
            }

            // ---- RM templates for the answers sent (single query) ----
            Map<Id, RM_Questionnaire__c> rmMap = new Map<Id, RM_Questionnaire__c>([
                SELECT Id, Data_Type__c, Display_Order__c, Is_Active__c, Is_Mandatory__c,
                       MaxWord__c, Picklist_Values__c, Question__c, Section__c
                FROM RM_Questionnaire__c
                WHERE Yearly_Schemes__c = :schemeId
                  AND Id IN :answerMap.keySet()
            ]);
            for (Id rmId : answerMap.keySet()) {
                if (!rmMap.containsKey(rmId)) {
                    fail(res, out, 400, 'rmQuestionnaireId ' + rmId + ' does not belong to this proposal\'s Yearly Scheme');
                    return;
                }
            }

            // ---- Existing proposal records (single query) ----
            Map<Id, Proposal_Questionnaire__c> existingByRm = new Map<Id, Proposal_Questionnaire__c>();
            for (Proposal_Questionnaire__c pq : [
                SELECT Id, RM_Questionnaire__c, Answer__c
                FROM Proposal_Questionnaire__c
                WHERE Proposal__c = :req.proposalId
                  AND RM_Questionnaire__c IN :answerMap.keySet()
            ]) {
                existingByRm.put(pq.RM_Questionnaire__c, pq);
            }

            // ---- Host details validation (before any DML) ----
            HostAccountDetailsRequest hd = req.hostAccountDetails;
            Id hostAccId;
            Account newHostAccount;   // built here, inserted after savepoint
            Applicant_Host_Association__c existingAssoc;
            Id applicantContactId;

            if (hd != null) {
                if (String.isNotBlank(hd.hostId)) {
                    try {
                        hostAccId = (Id) hd.hostId;
                    } catch (Exception ex) {
                        fail(res, out, 400, 'Invalid hostId: ' + hd.hostId);
                        return;
                    }
                    if (hostAccId.getSObjectType() != Account.SObjectType ||
                        [SELECT COUNT() FROM Account WHERE Id = :hostAccId] == 0) {
                        fail(res, out, 400, 'Host Account not found: ' + hd.hostId);
                        return;
                    }
                } else if (String.isNotBlank(hd.hostAccountName)) {
                    // hostId not passed -> prepare a new Host Account from payload
                    newHostAccount = new Account();
                    newHostAccount.Name = hd.hostAccountName;
                    newHostAccount.Phone = hd.hostAccountPhone;
                    newHostAccount.Email__c = hd.hostAccountEmail;
                    newHostAccount.District__c = hd.hostAccountDistrict;
                    newHostAccount.BillingStreet = hd.hostAccountBillingStreet;
                    newHostAccount.BillingCity = hd.hostAccountBillingCity;
                    newHostAccount.BillingState = hd.hostAccountBillingState;
                    newHostAccount.BillingPostalCode = hd.hostAccountBillingPostalCode;
                    newHostAccount.BillingCountry = hd.hostAccountBillingCountry;
                    newHostAccount.Type = 'Host';
                }

                List<Applicant_Host_Association__c> assocs = [
                    SELECT Id FROM Applicant_Host_Association__c
                    WHERE Proposal__c = :req.proposalId
                    LIMIT 1
                ];
                if (!assocs.isEmpty()) {
                    existingAssoc = assocs[0];
                } else if (hostAccId != null || newHostAccount != null) {
                    // creating a new association needs the applicant (required field)
                    if (String.isNotBlank(hd.applicantId)) {
                        // 1) applicantId passed in payload
                        try {
                            applicantContactId = (Id) hd.applicantId;
                        } catch (Exception ex) {
                            fail(res, out, 400, 'Invalid applicantId: ' + hd.applicantId);
                            return;
                        }
                    } else {
                        // 2) fall back to Nominee on Applicant_Proposal_Association__c
                        List<Applicant_Proposal_Association__c> apas = [
                            SELECT Contact__c
                            FROM Applicant_Proposal_Association__c
                            WHERE Proposal__c = :req.proposalId
                              AND Type__c = 'Nominee'
                              AND Contact__c != null
                            LIMIT 1
                        ];
                        if (apas.isEmpty()) {
                            fail(res, out, 400, 'applicantId not passed and no Nominee found on Applicant Proposal Association for this proposal');
                            return;
                        }
                        applicantContactId = apas[0].Contact__c;
                    }
                }
            }

            // ---- Split into update / insert ----
            List<Proposal_Questionnaire__c> toUpdate = new List<Proposal_Questionnaire__c>();
            List<Proposal_Questionnaire__c> toInsert = new List<Proposal_Questionnaire__c>();

            for (Id rmId : answerMap.keySet()) {
                if (existingByRm.containsKey(rmId)) {
                    Proposal_Questionnaire__c pq = existingByRm.get(rmId);
                    pq.Answer__c = answerMap.get(rmId);
                    toUpdate.add(pq);
                } else {
                    RM_Questionnaire__c rm = rmMap.get(rmId);
                    toInsert.add(new Proposal_Questionnaire__c(
                        Proposal__c         = req.proposalId,
                        RM_Questionnaire__c = rmId,
                        Answer__c           = answerMap.get(rmId),
                        Data_Type__c        = rm.Data_Type__c,
                        Display_Order__c    = rm.Display_Order__c,
                        Is_Active__c        = rm.Is_Active__c,
                        Is_Mandatory__c     = rm.Is_Mandatory__c,
                        MaxWord__c          = rm.MaxWord__c,
                        Question__c         = rm.Question__c,
                        Section__c          = rm.Section__c,
                        Picklist_Values__c  = rm.Picklist_Values__c
                    ));
                }
            }

            sp = Database.setSavepoint();
            if (!toUpdate.isEmpty()) update toUpdate;
            if (!toInsert.isEmpty()) insert toInsert;

            // ---- Create new Host Account if hostId was not passed ----
            if (newHostAccount != null) {
                insert newHostAccount;
                hostAccId = newHostAccount.Id;
                out.createdHostAccountId = newHostAccount.Id;
            }

            // ---- Host association + Proposal checkbox ----
            if (hd != null) {
                if (existingAssoc != null) {
                    if (hostAccId != null)        existingAssoc.Host__c = hostAccId;
                    if (hd.isNonProfit != null)   existingAssoc.Is_the_Host_Instituition_not_for_profit__c = hd.isNonProfit;
                    update existingAssoc;
                    out.hostAssociationId = existingAssoc.Id;
                } else if (hostAccId != null) {
                    Applicant_Host_Association__c newAssoc = new Applicant_Host_Association__c(
                        Proposal__c = req.proposalId,
                        Applicant__c = applicantContactId,
                        Host__c = hostAccId,
                        Is_the_Host_Instituition_not_for_profit__c = hd.isNonProfit
                    );
                    insert newAssoc;
                    out.hostAssociationId = newAssoc.Id;
                }

                if (hd.proposalInBasicBiomedicalResearch != null) {
                    update new Proposal__c(
                        Id = req.proposalId,
                        Proposal_In_Basic_Biomedical_Research__c = hd.proposalInBasicBiomedicalResearch
                    );
                }
            }

            out.success = true;
            out.message = 'Questionnaire saved successfully';
            out.proposalId = req.proposalId;
            out.updatedCount = toUpdate.size();
            out.createdCount = toInsert.size();
            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(out));

        } catch (Exception e) {
            if (sp != null) {
                Database.rollback(sp);
            }
            fail(res, out, 500, e.getMessage());
        }
    }
}*/