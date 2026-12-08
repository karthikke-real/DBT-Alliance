@RestResource(urlMapping='/getProposalQuestionnaire')
global without sharing class GetProposalQuestionnaireAPI {

    global class QuestionItem {
        public Id rmQuestionnaireId;
        public Id proposalQuestionnaireId;   // null if not saved yet
        public Boolean isSaved;
        public String section;
        public String question;
        public String dataType;
        public Decimal displayOrder;
        public Boolean isMandatory;
        public Boolean isActive;
        public String maxWord;
        public String picklistValues;
        public String answer;
    }

    global class HostAccountDetails {
        public Id ahaId;                          // Applicant_Host_Association__c Id (null if no host selected yet)
        public Id hostId;                                 // Account Id
        public String name;
        public String phone;
        public String email;
        public String district;
        public String billingStreet;
        public String billingCity;
        public String billingState;
        public String billingPostalCode;
        public String billingCountry;
        public String isNonProfit;                        // Is_the_Host_Instituition_not_for_profit__c
        public Boolean proposalInBasicBiomedicalResearch; // Proposal__c checkbox
    }

    // NEW
    global class ProjectMilestoneItem {
        public Id milestoneId;                    // Project_Milestone__c Id
        public String milestoneName;              // Auto Number (Name)
        public String milestone;                  // Milestone__c
        public Date startDate;
        public Date endDate;
        public String locationExpectedToDeliver;  // Location_Expected_to_Deliver_Milestone__c
        public String deliverablesMappedToObjective; // Deliverables_mapped_to_the_objective__c (rich text)
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public Integer count;
        public HostAccountDetails hostAccountDetails;
        public List<ProjectMilestoneItem> projectMilestones;   // NEW
        public List<QuestionItem> data;
    }

    private static void fail(RestResponse res, ResponseWrapper out, Integer code, String msg) {
        res.statusCode = code;
        out.success = false;
        out.message = msg;
        res.responseBody = Blob.valueOf(JSON.serialize(out));
    }

    @HttpGet
    global static void getQuestionnaire() {
        RestResponse res = RestContext.response;
        res.addHeader('Content-Type', 'application/json');
        ResponseWrapper out = new ResponseWrapper();

        try {
            String proposalId = RestContext.request.params.get('proposalId');
            String section    = RestContext.request.params.get('section');   // optional

            if (String.isBlank(proposalId)) {
                fail(res, out, 400, 'proposalId is required');
                return;
            }

            List<Proposal__c> proposals = [
                SELECT Id, Yearly_Scheme__c, Proposal_In_Basic_Biomedical_Research__c
                FROM Proposal__c WHERE Id = :proposalId LIMIT 1
            ];
            if (proposals.isEmpty()) {
                fail(res, out, 404, 'Proposal not found');
                return;
            }
            Id schemeId = proposals[0].Yearly_Scheme__c;

            // ---- RM templates (optionally filtered by section) ----
            List<RM_Questionnaire__c> rmList;
            if (String.isBlank(section)) {
                rmList = [
                    SELECT Id, Answer__c, Data_Type__c, Display_Order__c, Is_Active__c,
                           Is_Mandatory__c, MaxWord__c, Picklist_Values__c, Question__c, Section__c
                    FROM RM_Questionnaire__c
                    WHERE Yearly_Schemes__c = :schemeId
                    ORDER BY Section__c ASC, Display_Order__c ASC NULLS LAST
                ];
            } else {
                rmList = [
                    SELECT Id, Answer__c, Data_Type__c, Display_Order__c, Is_Active__c,
                           Is_Mandatory__c, MaxWord__c, Picklist_Values__c, Question__c, Section__c
                    FROM RM_Questionnaire__c
                    WHERE Yearly_Schemes__c = :schemeId
                      AND Section__c = :section
                    ORDER BY Display_Order__c ASC NULLS LAST
                ];
            }

            Set<Id> rmIds = new Set<Id>();
            for (RM_Questionnaire__c rm : rmList) {
                rmIds.add(rm.Id);
            }

            // ---- Saved proposal records (single query) ----
            Map<Id, Proposal_Questionnaire__c> savedByRm = new Map<Id, Proposal_Questionnaire__c>();
            for (Proposal_Questionnaire__c pq : [
                SELECT Id, RM_Questionnaire__c, Answer__c, Data_Type__c, Display_Order__c,
                       Is_Active__c, Is_Mandatory__c, MaxWord__c, Picklist_Values__c,
                       Question__c, Section__c
                FROM Proposal_Questionnaire__c
                WHERE Proposal__c = :proposalId
                  AND RM_Questionnaire__c IN :rmIds
            ]) {
                savedByRm.put(pq.RM_Questionnaire__c, pq);
            }

            // ---- Merge ----
            List<QuestionItem> items = new List<QuestionItem>();
            for (RM_Questionnaire__c rm : rmList) {
                Proposal_Questionnaire__c pq = savedByRm.get(rm.Id);
                QuestionItem q = new QuestionItem();
                q.rmQuestionnaireId = rm.Id;
                q.isSaved = (pq != null);
                q.proposalQuestionnaireId = pq != null ? pq.Id : null;
                q.section        = pq != null ? pq.Section__c        : rm.Section__c;
                q.question       = pq != null ? pq.Question__c       : rm.Question__c;
                q.dataType       = pq != null ? pq.Data_Type__c      : rm.Data_Type__c;
                q.displayOrder   = pq != null ? pq.Display_Order__c  : rm.Display_Order__c;
                q.isMandatory    = pq != null ? pq.Is_Mandatory__c   : rm.Is_Mandatory__c;
                q.isActive       = pq != null ? pq.Is_Active__c      : rm.Is_Active__c;
                q.maxWord        = pq != null ? pq.MaxWord__c        : rm.MaxWord__c;
                q.picklistValues = pq != null ? pq.Picklist_Values__c : rm.Picklist_Values__c;
                q.answer         = pq != null ? pq.Answer__c         : null;
                items.add(q);
            }

            // ---- Host Account Details ----
            HostAccountDetails hostDetails = new HostAccountDetails();
            hostDetails.proposalInBasicBiomedicalResearch = proposals[0].Proposal_In_Basic_Biomedical_Research__c;

            List<Applicant_Host_Association__c> associations = [
                SELECT Id, Host__c, Is_the_Host_Instituition_not_for_profit__c
                FROM Applicant_Host_Association__c
                WHERE Proposal__c = :proposalId AND Status__c = 'Active'
                LIMIT 1
            ];
            if (!associations.isEmpty()) {
                Applicant_Host_Association__c assoc = associations[0];
                hostDetails.ahaId = assoc.Id;
                hostDetails.isNonProfit   = assoc.Is_the_Host_Instituition_not_for_profit__c;

                if (assoc.Host__c != null) {
                    List<Account> hosts = [
                        SELECT Id, Name, Phone, Email__c, District__c,
                               BillingStreet, BillingCity, BillingState, BillingPostalCode, BillingCountry
                        FROM Account
                        WHERE Id = :assoc.Host__c
                        LIMIT 1
                    ];
                    if (!hosts.isEmpty()) {
                        Account host = hosts[0];
                        hostDetails.hostId            = host.Id;
                        hostDetails.name              = host.Name;
                        hostDetails.phone             = host.Phone;
                        hostDetails.email             = host.Email__c;
                        hostDetails.district          = host.District__c;
                        hostDetails.billingStreet     = host.BillingStreet;
                        hostDetails.billingCity       = host.BillingCity;
                        hostDetails.billingState      = host.BillingState;
                        hostDetails.billingPostalCode = host.BillingPostalCode;
                        hostDetails.billingCountry    = host.BillingCountry;
                    }
                }
            }
            out.hostAccountDetails = hostDetails;

            // ---- NEW: Project Milestones ----
            List<ProjectMilestoneItem> milestoneItems = new List<ProjectMilestoneItem>();
            for (Project_Milestone__c pm : [
                SELECT Id, Name, Milestone__c, Start_Date__c, End_Date__c,
                       Location_Expected_to_Deliver_Milestone__c,
                       Deliverables_mapped_to_the_objective__c
                FROM Project_Milestone__c
                WHERE Proposal__c = :proposalId
                ORDER BY Start_Date__c ASC NULLS LAST, CreatedDate ASC
            ]) {
                ProjectMilestoneItem mi = new ProjectMilestoneItem();
                mi.milestoneId                   = pm.Id;
                mi.milestoneName                 = pm.Name;
                mi.milestone                     = pm.Milestone__c;
                mi.startDate                     = pm.Start_Date__c;
                mi.endDate                       = pm.End_Date__c;
                mi.locationExpectedToDeliver     = pm.Location_Expected_to_Deliver_Milestone__c;
                mi.deliverablesMappedToObjective = pm.Deliverables_mapped_to_the_objective__c;
                milestoneItems.add(mi);
            }
            out.projectMilestones = milestoneItems;

            out.success = true;
            out.message = 'OK';
            out.proposalId = proposalId;
            out.count = items.size();
            out.data = items;
            res.statusCode = 200;
            res.responseBody = Blob.valueOf(JSON.serialize(out));

        } catch (Exception e) {
            fail(res, out, 500, e.getMessage());
        }
    }
}