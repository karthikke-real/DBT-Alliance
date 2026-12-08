public with sharing class MyEligibilityChecksController {

    @AuraEnabled
    public static void markEligibleForFull(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        List<Proposal__c> proposalsToUpdate = new List<Proposal__c>();
        for (Id proposalId : proposalIds) {
            proposalsToUpdate.add(new Proposal__c(
                Id = proposalId,
                Eligible_For_Full__c = 'Eligible',
                Peer_Application_Stage__c = 'Draft',
                Moved_to_Full_Stage_By_Grant_Team_Member__c = true,
                Proposal_Status__c = 'Full Application'
            ));
        }
        update proposalsToUpdate;
    }

    // "Check Eligibility v2" pre-check: names of the Hosts on this Proposal (through its
    // Applicant_Host_Association__c records) whose Organization_Status__c is not 'Listed'.
    // Same rule as ProposalHostStatusGuard. Empty list = every Host is Listed (or none is linked).
    @AuraEnabled
    public static List<String> getUnlistedHostNames(Id proposalId) {
        List<String> names = new List<String>();
        if (proposalId == null) {
            return names;
        }
        Set<Id> seenHosts = new Set<Id>();
        for (Applicant_Host_Association__c aha : [
            SELECT Host__c, Host__r.Name
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId
            AND Host__c != NULL
            AND Host__r.Organization_Status__c != 'Listed'
            ORDER BY CreatedDate ASC
        ]) {
            if (seenHosts.add(aha.Host__c)) {
                names.add(aha.Host__r.Name);
            }
        }
        return names;
    }

    // Interview tab -> "Interview Scheduled" sub-tab -> Send Email button: sends the interview
    // invitation email ('Proposal_Invited') for the selected proposals, then moves them to the
    // 'Pre-Interview' stage. Only proposals still in status 'Interview' / stage 'Interview Scheduled'
    // are processed, so a double-click or stale selection can't email twice.
    @AuraEnabled
    public static Integer sendInterviewInvitationEmails(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        try {
            List<Proposal__c> proposals = [
                SELECT Id, Proposal_Id__c, Proposal_Status__c, Interview_Stage__c, Interview_Invitation_Sent__c
                FROM Proposal__c
                WHERE Id IN :proposalIds
                AND Proposal_Status__c = 'Interview'
                AND Interview_Stage__c = 'Interview Scheduled'
                FOR UPDATE
            ];
            if (proposals.isEmpty()) {
                throw new AuraHandledException('None of the selected proposals are in the Interview Scheduled stage.');
            }
            // oldMap = null -> every proposal in status 'Interview' is queued for the email.
            ProposalTriggerHandler.sendInterviewInvitationEmail(proposals, null);
            for (Proposal__c proposal : proposals) {
                proposal.Interview_Stage__c = 'Pre-Interview';
                proposal.Interview_Invitation_Sent__c = true;
            }
            update proposals;
            createInterviewInvitationNotifications(proposals);
            return proposals.size();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // One portal Notification__c per Applicant alongside the email above - same Contact
    // (coordinator APA) the invitation email itself goes to. Mirrors NotificationHandler's own
    // Notification__c shape (For_all__c = false, Title__c/Description__c/Expiry_Date__c).
    private static void createInterviewInvitationNotifications(List<Proposal__c> proposals) {
        Set<Id> proposalIds = new Set<Id>();
        Map<Id, String> applicationIdByProposal = new Map<Id, String>();
        for (Proposal__c proposal : proposals) {
            proposalIds.add(proposal.Id);
            applicationIdByProposal.put(proposal.Id, proposal.Proposal_Id__c);
        }

        List<Notification__c> notificationsToInsert = new List<Notification__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Proposal__c, Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds
            // Fellowships notify the coordinator; Collaborative Grants notify every applicant association.
            AND (Is_Coordinator__c = true OR Proposal__r.RecordType.DeveloperName IN :CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES)
            AND Contact__c != null
        ]) {
            String applicationId = applicationIdByProposal.get(apa.Proposal__c);
            Notification__c notif = new Notification__c();
            notif.For_all__c = false;
            notif.Contact__c = apa.Contact__c;
            notif.Title__c = 'Interview Invitation';
            notif.Description__c = 'You have been invited to interview for your proposal '
                + (String.isNotBlank(applicationId) ? applicationId : '') + '. Please check your email for details.';
            notif.Expiry_Date__c = Date.today().addDays(10);
            notificationsToInsert.add(notif);
        }

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }
    }

    // Interview tab -> "Pre-Interview" sub-tab -> Send Email button: tells the applicant the
    // proposal is now Eligible for Post-Interview/Pre-Award - only proposals already confirmed
    // eligible (set via collaborativePreInterviewDocs "Eligible for Pre-Award" button) are
    // processed. Interview_Stage__c and Invited_For_Post_Interview_Award__c are advanced here,
    // synchronously, in the same transaction as this call - not inside the queueable - so the
    // LWC's refreshApex() (which runs right after this method returns) sees the new stage
    // immediately, the same pattern sendInterviewInvitationEmails uses. The actual SES send still
    // happens asynchronously in EmailNotificationQueueable (DML can't be followed by a callout in
    // the same transaction).
    @AuraEnabled
    public static Integer sendPostInterviewEligibilityEmails(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        try {
            List<Proposal__c> proposals = [
                SELECT Id, Proposal_Id__c
                FROM Proposal__c
                WHERE Id IN :proposalIds
                AND Proposal_Status__c = 'Interview'
                AND Interview_Stage__c = 'Pre-Interview'
                AND Eligible_For_Post_Interview_Pre_Award__c = 'Approved'
            ];
            if (proposals.isEmpty()) {
                throw new AuraHandledException('None of the selected proposals are Eligible for Post-Interview/Pre-Award.');
            }

            List<Id> eligibleProposalIds = new List<Id>();
            for (Proposal__c proposal : proposals) {
                eligibleProposalIds.add(proposal.Id);
                proposal.Interview_Stage__c = 'Post-Interview';
                proposal.Invited_For_Post_Interview_Award__c = true;
            }
            update proposals;
            createPostInterviewEligibleNotifications(proposals);

            URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
            String baseUrl = reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c) ? reactSiteLink.URL_Value__c.trim() : '';
            while (baseUrl.endsWith('/')) {
                baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
            }
            String loginLink = baseUrl + '/login';
            Map<Id, String> loginLinks = new Map<Id, String>();
            for (Id proposalId : eligibleProposalIds) {
                loginLinks.put(proposalId, loginLink);
            }

            System.enqueueJob(new EmailNotificationQueueable('POST_INTERVIEW_ELIGIBLE', eligibleProposalIds, loginLinks, 'Proposal_Eligible_For_Post_Interview'));
            return eligibleProposalIds.size();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // Interview tab -> "Post-Interview" sub-tab -> Send Email button (also reachable from the
    // Pre-Award tab): re-sends the same "Eligible for Post-Interview/Pre-Award" email +
    // notification as the Pre-Interview tab's Send Email, (re-)sets
    // Invited_For_Post_Interview_Award__c = true, and moves the proposal to Proposal_Status__c =
    // 'Award' - Interview_Stage__c is left untouched.
    @AuraEnabled
    public static Integer sendPostInterviewReminderEmails(List<Id> proposalIds) {
        return sendPostInterviewEmails(proposalIds, true);
    }

    // Pre-Award tab -> Send Email: same email + notification + Invited_For_Post_Interview_Award__c, but the proposal's
    // Proposal_Status__c is NOT changed, and the Proposal_Status__c = 'Interview' condition is not required (that
    // condition was removed from the Pre-Award tab).
    @AuraEnabled
    public static Integer sendPreAwardTabEmails(List<Id> proposalIds) {
        return sendPostInterviewEmails(proposalIds, false);
    }

    // Pre-Award tab -> Move to Award: only proposals with Budget_Revision_Status__c = 'Submitted' and
    // Pre_Award_Docs_Verification_Status__c = 'Verified' (and not already at Award) are moved to Proposal_Status__c = 'Award'.
    // The applicant(s) get the "Pre-Award documents verified" email (template Proposal_Pre_Award_Docs_Verified).
    @AuraEnabled
    public static Integer moveToAward(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        try {
            List<Proposal__c> proposals = [
                SELECT Id, Proposal_Status__c
                FROM Proposal__c
                WHERE Id IN :proposalIds
                AND Budget_Revision_Status__c = 'Submitted'
                AND Pre_Award_Docs_Verification_Status__c = 'Verified'
                AND Proposal_Status__c != 'Award'
            ];
            if (proposals.isEmpty()) {
                throw new AuraHandledException('None of the selected proposals can be moved: they need Budget Revision Status = Submitted, Pre-Award Docs Status = Verified, and must not already be at Award.');
            }
            List<Id> movedIds = new List<Id>();
            for (Proposal__c proposal : proposals) {
                proposal.Proposal_Status__c = 'Award';
                movedIds.add(proposal.Id);
            }
            update proposals;

            URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
            String baseUrl = reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c) ? reactSiteLink.URL_Value__c.trim() : '';
            while (baseUrl.endsWith('/')) {
                baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
            }
            Map<Id, String> loginLinks = new Map<Id, String>();
            for (Id proposalId : movedIds) {
                loginLinks.put(proposalId, baseUrl + '/login');
            }
            System.enqueueJob(new EmailNotificationQueueable('PRE_AWARD_DOCS_VERIFIED', movedIds, loginLinks, 'Proposal_Pre_Award_Docs_Verified'));
            return movedIds.size();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    private static Integer sendPostInterviewEmails(List<Id> proposalIds, Boolean moveToAward) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        try {
            List<Proposal__c> proposals = [
                SELECT Id, Proposal_Id__c, Proposal_Status__c, Budget_Revision_Status__c, Pre_Award_Docs_Verification_Status__c
                FROM Proposal__c
                WHERE Id IN :proposalIds
                AND Interview_Stage__c = 'Post-Interview'
                AND Eligible_For_Post_Interview_Pre_Award__c = 'Approved'
            ];
            // Interview tab (moveToAward) still requires Proposal_Status__c = 'Interview'; the Pre-Award tab does not.
            if (moveToAward) {
                List<Proposal__c> inInterview = new List<Proposal__c>();
                for (Proposal__c candidate : proposals) {
                    if (candidate.Proposal_Status__c == 'Interview') {
                        inInterview.add(candidate);
                    }
                }
                proposals = inInterview;
            } else {
                // Pre-Award tab "Pre Award Email": Budget Revision Status = Submitted and Pre-Award Docs Status not yet Verified.
                List<Proposal__c> ready = new List<Proposal__c>();
                for (Proposal__c candidate : proposals) {
                    if (candidate.Budget_Revision_Status__c == 'Submitted' && candidate.Pre_Award_Docs_Verification_Status__c != 'Verified') {
                        ready.add(candidate);
                    }
                }
                proposals = ready;
            }
            if (proposals.isEmpty()) {
                throw new AuraHandledException('None of the selected proposals are Eligible for Post-Interview/Pre-Award.');
            }

            List<Id> eligibleProposalIds = new List<Id>();
            for (Proposal__c proposal : proposals) {
                eligibleProposalIds.add(proposal.Id);
                proposal.Invited_For_Post_Interview_Award__c = true;
                if (moveToAward) {
                    proposal.Proposal_Status__c = 'Award';
                }
            }
            update proposals;
            createPostInterviewEligibleNotifications(proposals);

            URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
            String baseUrl = reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c) ? reactSiteLink.URL_Value__c.trim() : '';
            while (baseUrl.endsWith('/')) {
                baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
            }
            String loginLink = baseUrl + '/login';
            Map<Id, String> loginLinks = new Map<Id, String>();
            for (Id proposalId : eligibleProposalIds) {
                loginLinks.put(proposalId, loginLink);
            }

            System.enqueueJob(new EmailNotificationQueueable('POST_INTERVIEW_ELIGIBLE', eligibleProposalIds, loginLinks, 'Proposal_Eligible_For_Post_Interview'));
            return eligibleProposalIds.size();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // One portal Notification__c per Applicant alongside the "Eligible For Post-Interview" email
    // above - same shape and same coordinator-APA Contact resolution as
    // createInterviewInvitationNotifications.
    private static void createPostInterviewEligibleNotifications(List<Proposal__c> proposals) {
        Set<Id> proposalIds = new Set<Id>();
        Map<Id, String> applicationIdByProposal = new Map<Id, String>();
        for (Proposal__c proposal : proposals) {
            proposalIds.add(proposal.Id);
            applicationIdByProposal.put(proposal.Id, proposal.Proposal_Id__c);
        }

        List<Notification__c> notificationsToInsert = new List<Notification__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Proposal__c, Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds
            // Fellowships notify the coordinator; Collaborative Grants notify every applicant association.
            AND (Is_Coordinator__c = true OR Proposal__r.RecordType.DeveloperName IN :CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES)
            AND Contact__c != null
        ]) {
            String applicationId = applicationIdByProposal.get(apa.Proposal__c);
            Notification__c notif = new Notification__c();
            notif.For_all__c = false;
            notif.Contact__c = apa.Contact__c;
            notif.Title__c = 'Eligible for Post-Interview';
            notif.Description__c = 'Your proposal '
                + (String.isNotBlank(applicationId) ? applicationId : '')
                + ' is now eligible for the Post-Interview/Pre-Award stage. Please check your email for details.';
            notif.Expiry_Date__c = Date.today().addDays(10);
            notificationsToInsert.add(notif);
        }

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }
    }

    // Every Scheme Item under the "Research Fellowships" Scheme, whether or not it already has proposals -
    // so a newly added Scheme Item shows up in the "Fellowship Applications" filter right away.
    // The row-level filter matches on Scheme Item Name (see schemeItemName on EligibilityCheckWrapper),
    // so the option value here is the Name too, not the Id.
    @AuraEnabled(cacheable=true)
    public static List<SchemeItemOption> getFellowshipSchemeItems() {
        List<SchemeItemOption> options = new List<SchemeItemOption>();
        for (Scheme_Items__c item : [
            SELECT Name
            FROM Scheme_Items__c
            WHERE Scheme__r.Name = 'Research Fellowships'
            ORDER BY Name
        ]) {
            options.add(new SchemeItemOption(item.Name, item.Name));
        }
        return options;
    }

    // "Assigned Applications" is a Research Fellowships page - these are the only Proposal__c
    // Record Types it should ever show. A Grants Team Member can also be assigned to Collaborative
    // (CDG/CCG/MCG) or RM (RMF/RMG/RMTB) Yearly Schemes via Grants_Team_Members__c, and without this
    // filter their proposals leaked in here too, since the query below has no other scheme-family
    // guard. A whitelist, not a blacklist, so a future non-Fellowship Record Type is excluded by
    // default rather than silently reappearing.
    private static final Set<String> FELLOWSHIP_RECORD_TYPE_DEV_NAMES = new Set<String>{
        'Early_Career_Fellowship_Basic_ECF',
        'Clinical_and_Public_Health_Early_Career_Research_Fellowship_CPHE',
        'Clinical_and_Public_Health_Intermediate_Research_Fellowship_CPHI',
        'Intermediate_Fellowship_Basic'
    };

    // "My Tasks" tab: every Task owned by the current user - open ones first (earliest due date first), then completed.
    @AuraEnabled
    public static List<MyTaskWrapper> getMyTasks() {
        List<Task> tasks = [
            SELECT Id, Subject, Status, Priority, ActivityDate, Description, IsClosed, WhatId, What.Name, What.Type, CreatedDate
            FROM Task
            WHERE OwnerId = :UserInfo.getUserId()
            ORDER BY IsClosed ASC, ActivityDate ASC NULLS LAST, CreatedDate DESC
            LIMIT 1000
        ];
        // a task related to a Proposal shows the Proposal Id (e.g. IA/BRCP/...) instead of the record name
        Set<Id> proposalIds = new Set<Id>();
        for (Task t : tasks) {
            if (t.WhatId != null && t.WhatId.getSobjectType() == Proposal__c.SObjectType) {
                proposalIds.add(t.WhatId);
            }
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>(
            [SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id IN :proposalIds]);
        List<MyTaskWrapper> rows = new List<MyTaskWrapper>();
        for (Task t : tasks) {
            MyTaskWrapper row = new MyTaskWrapper();
            row.id = t.Id;
            row.subject = t.Subject;
            row.status = t.Status;
            row.priority = t.Priority;
            row.dueDate = t.ActivityDate;
            row.description = t.Description;
            row.isClosed = t.IsClosed;
            row.relatedId = t.WhatId;
            row.relatedType = t.WhatId == null ? null : String.valueOf(t.WhatId.getSobjectType());
            row.relatedName = proposals.containsKey(t.WhatId) && String.isNotBlank(proposals.get(t.WhatId).Proposal_Id__c)
                ? proposals.get(t.WhatId).Proposal_Id__c
                : (t.What != null ? t.What.Name : null);
            rows.add(row);
        }
        return rows;
    }

    // "My Tasks" tab -> Mark Complete. Only the current user's own tasks can be completed here.
    @AuraEnabled
    public static void completeMyTask(Id taskId) {
        List<Task> rows = [SELECT Id, IsClosed FROM Task WHERE Id = :taskId AND OwnerId = :UserInfo.getUserId() LIMIT 1];
        if (rows.isEmpty()) {
            throw new AuraHandledException('This task was not found among your tasks.');
        }
        if (rows[0].IsClosed) {
            return;
        }
        try {
            update new Task(Id = taskId, Status = 'Completed');
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    public class MyTaskWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String subject;
        @AuraEnabled public String status;
        @AuraEnabled public String priority;
        @AuraEnabled public Date dueDate;
        @AuraEnabled public String description;
        @AuraEnabled public Boolean isClosed;
        @AuraEnabled public Id relatedId;
        @AuraEnabled public String relatedType;
        @AuraEnabled public String relatedName;
    }

    @AuraEnabled(cacheable=true)
    public static List<EligibilityCheckWrapper> getMyEligibilityChecks() {
        Id currentUserId = UserInfo.getUserId();

        List<Grants_Team_Members__c> memberRecords = [
            SELECT Id
            FROM Grants_Team_Members__c
            WHERE User__c = :currentUserId
        ];
        if (memberRecords.isEmpty()) {
            return new List<EligibilityCheckWrapper>();
        }

        Set<Id> memberIds = new Set<Id>();
        for (Grants_Team_Members__c member : memberRecords) {
            memberIds.add(member.Id);
        }

        List<Grants_Team_Response__c> responses = [
            SELECT Id,
                   CreatedDate,
                   Status__c,
                   Stage__c,
                   Eligible_For_Prelim__c,
                   Eligible_For_Full__c,
                   Proposal__c,
                   Proposal__r.Name,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Proposal_Status__c,
                   Proposal__r.Application_Stages__c,
                   Proposal__r.Peer_Application_Stage__c,
                   Proposal__r.Interview_Stage__c,
                   Proposal__r.Pre_Interview_Documentation_Verified__c,
                   Proposal__r.Pre_Award_Docs_Verification_Status__c,
                   Proposal__r.Eligible_For_Post_Interview_Pre_Award__c,
                   Proposal__r.Budget_Revision_Status__c,
                   Proposal__r.DCM_Assignment_Status__c,
                   Proposal__r.Moved_To_Interview_Decision__c,
                   Proposal__r.Committee_Overall_Interview_Score__c,
                   Proposal__r.All_Committee_Rating_Submitted__c,
                   Proposal__r.Eligible_For_Prelim__c,
                   Proposal__r.Eligible_For_Full__c,
                   Proposal__r.Moved_to_Full_Stage_By_Grant_Team_Member__c,
                   Proposal__r.Prelim_Reviewer_Eligibility_Status__c,
                   Proposal__r.Peer_Reviewer_Eligibility_Status__c,
                   Proposal__r.Recommended_for_Committee_Review__c,
                   Proposal__r.Committee_Review_Submitted__c,
                   Proposal__r.Recommended_for_Chair_Co_Chair_Stage__c,
                   Proposal__r.GT_Committee_Evaluation_Response__c,
                   Proposal__r.GT_Chair_Co_Chair_Decision__c,
                   Proposal__r.Yearly_Scheme__r.Name,
                   Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name,
                   Proposal__r.Yearly_Scheme__r.Prelim_Grants_Responses_Required__c,
                   Proposal__r.Yearly_Scheme__r.Full_Grants_Responses_Required__c,
                   Proposal__r.RecordType.DeveloperName
            FROM Grants_Team_Response__c
            WHERE Grants_Team_Members__c IN :memberIds
            AND Proposal__c != NULL
            AND Proposal__r.RecordType.DeveloperName IN :FELLOWSHIP_RECORD_TYPE_DEV_NAMES
            // AND Proposal__r.Proposal_Status__c = 'Eligibility Check'
            // AND Proposal__r.Proposal_Status__c != 'Rejected'
            ORDER BY CreatedDate DESC
        ];

        Set<Id> proposalIds = new Set<Id>();
        for (Grants_Team_Response__c resp : responses) {
            if (resp.Proposal__c != null) {
                proposalIds.add(resp.Proposal__c);
            }
        }

        Map<Id, String> applicantNameByProposal = new Map<Id, String>();
        Map<Id, Id> applicantContactIdByProposal = new Map<Id, Id>();
        if (!proposalIds.isEmpty()) {
            for (Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c, Contact__c, Contact__r.Name
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds
                AND Contact__c != null
                ORDER BY CreatedDate ASC
            ]) {
                if (!applicantNameByProposal.containsKey(apa.Proposal__c)) {
                    applicantNameByProposal.put(apa.Proposal__c, apa.Contact__r.Name);
                    applicantContactIdByProposal.put(apa.Proposal__c, apa.Contact__c);
                }
            }
        }

        // Interview tab (Committee Pack sub-tab) - the proposal's most recent scheduled
        // interview start time, same "most recent first" pick as InterviewHistoryController.
        Map<Id, Datetime> interviewStartByProposal = new Map<Id, Datetime>();
        Map<Id, String> interviewRecordStatusByProposal = new Map<Id, String>();
        if (!proposalIds.isEmpty()) {
            for (Interview__c interview : [
                SELECT Proposal__c, Start_Date_Time__c, Status__c
                FROM Interview__c
                WHERE Proposal__c IN :proposalIds
                ORDER BY CreatedDate DESC
            ]) {
                if (!interviewStartByProposal.containsKey(interview.Proposal__c)) {
                    interviewStartByProposal.put(interview.Proposal__c, interview.Start_Date_Time__c);
                    interviewRecordStatusByProposal.put(interview.Proposal__c, interview.Status__c);
                }
            }
        }

        // Eligibility Check sub-tabs: how many members have submitted a verdict (Conflict is not counted) and
        // whether any OTHER member said Eligible, per proposal and stage.
        Set<Id> myResponseIds = new Set<Id>();
        Map<Id, String> stageByProposal = new Map<Id, String>();
        for (Grants_Team_Response__c resp : responses) {
            myResponseIds.add(resp.Id);
            stageByProposal.put(resp.Proposal__c, resp.Proposal__r.Application_Stages__c);
        }
        Map<Id, Integer> submittedCountByProposal = new Map<Id, Integer>();
        Set<Id> proposalsEligibleFromOthers = new Set<Id>();
        if (!proposalIds.isEmpty()) {
            for (Grants_Team_Response__c other : [
                SELECT Id, Proposal__c, Eligible_For_Prelim__c, Eligible_For_Full__c
                FROM Grants_Team_Response__c
                WHERE Proposal__c IN :proposalIds AND Status__c = 'Submitted'
            ]) {
                String verdict = stageByProposal.get(other.Proposal__c) == 'Full' ? other.Eligible_For_Full__c : other.Eligible_For_Prelim__c;
                if (verdict != 'Eligible' && verdict != 'Not Eligible') {
                    continue;
                }
                submittedCountByProposal.put(other.Proposal__c,
                    (submittedCountByProposal.containsKey(other.Proposal__c) ? submittedCountByProposal.get(other.Proposal__c) : 0) + 1);
                if (verdict == 'Eligible' && !myResponseIds.contains(other.Id)) {
                    proposalsEligibleFromOthers.add(other.Proposal__c);
                }
            }
        }

        // Proposals where at least one Grants Team response is not submitted yet (Move to Peer Review waits for everyone).
        Set<Id> proposalsWithPendingResponses = new Set<Id>();
        if (!proposalIds.isEmpty()) {
            for (AggregateResult ar : [
                SELECT Proposal__c p FROM Grants_Team_Response__c
                WHERE Proposal__c IN :proposalIds AND Status__c != 'Submitted'
                GROUP BY Proposal__c
            ]) {
                proposalsWithPendingResponses.add((Id) ar.get('p'));
            }
        }

        List<EligibilityCheckWrapper> results = new List<EligibilityCheckWrapper>();
        for (Grants_Team_Response__c resp : responses) {
            String stage = resp.Proposal__r.Application_Stages__c;
            // "My Verdict" - this individual member's own submitted response for this stage.
            String eligibility;
            if (stage == 'Prelims') {
                eligibility = resp.Eligible_For_Prelim__c;
            } else if (stage == 'Full') {
                eligibility = resp.Eligible_For_Full__c;
            }

            // Proposal-level aggregate outcome (set by GrantsTeamResponseHandler once the
            // required number of members have submitted and agreed) - not any one person's vote.
            String proposalEligibility;
            if (stage == 'Prelims') {
                proposalEligibility = resp.Proposal__r.Eligible_For_Prelim__c;
            } else if (stage == 'Full') {
                proposalEligibility = resp.Proposal__r.Eligible_For_Full__c;
            }

            EligibilityCheckWrapper row = new EligibilityCheckWrapper(
                resp.Id,
                resp.Proposal__c,
                resp.Proposal__r.Name,
                resp.Proposal__r.Proposal_Id__c,
                resp.Proposal__r.Yearly_Scheme__r != null ? resp.Proposal__r.Yearly_Scheme__r.Name : null,
                resp.Proposal__r.Yearly_Scheme__r != null && resp.Proposal__r.Yearly_Scheme__r.Scheme_Items__r != null && resp.Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name != null ? resp.Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name : null,
                resp.Proposal__r.Proposal_Status__c,
                resp.Proposal__r.Application_Stages__c,
                resp.Status__c,
                eligibility,
                resp.Proposal__r.Eligible_For_Prelim__c,
                resp.Proposal__r.Eligible_For_Full__c,
                proposalEligibility,
                resp.Proposal__r.Prelim_Reviewer_Eligibility_Status__c,
                applicantNameByProposal.get(resp.Proposal__c),
                resp.CreatedDate,
                resp.Stage__c,
                resp.Proposal__r.Peer_Application_Stage__c,
                resp.Proposal__r.Moved_to_Full_Stage_By_Grant_Team_Member__c,
                resp.Proposal__r.Peer_Reviewer_Eligibility_Status__c,
                resp.Proposal__r.Recommended_for_Committee_Review__c,
                resp.Proposal__r.Committee_Review_Submitted__c,
                resp.Proposal__r.Recommended_for_Chair_Co_Chair_Stage__c
            );
            row.applicantContactId = applicantContactIdByProposal.get(resp.Proposal__c);
            // Eligibility Check sub-tabs (same idea as the RM Schemes Applications screen)
            row.submittedNonConflictCount = submittedCountByProposal.containsKey(resp.Proposal__c) ? submittedCountByProposal.get(resp.Proposal__c) : 0;
            row.eligibleFromOthers = proposalsEligibleFromOthers.contains(resp.Proposal__c);
            row.allMembersSubmitted = !proposalsWithPendingResponses.contains(resp.Proposal__c);
            Decimal configuredRequired = resp.Proposal__r.Yearly_Scheme__r == null ? null
                : (stage == 'Full' ? resp.Proposal__r.Yearly_Scheme__r.Full_Grants_Responses_Required__c
                                   : resp.Proposal__r.Yearly_Scheme__r.Prelim_Grants_Responses_Required__c);
            row.requiredResponses = configuredRequired != null ? Integer.valueOf(configuredRequired) : 2;
            row.interviewStatus = resp.Proposal__r.Interview_Stage__c;
            row.preInterviewDocumentationVerified = resp.Proposal__r.Pre_Interview_Documentation_Verified__c;
            row.preAwardDocsVerificationStatus = resp.Proposal__r.Pre_Award_Docs_Verification_Status__c;
            // Eligible_For_Post_Interview_Pre_Award__c is a picklist: Approved / Waitlisted / Reject
        row.eligibleForPostInterviewPreAward = resp.Proposal__r.Eligible_For_Post_Interview_Pre_Award__c == 'Approved';
        row.postAwardDecision = resp.Proposal__r.Eligible_For_Post_Interview_Pre_Award__c;
        row.budgetRevisionStatus = resp.Proposal__r.Budget_Revision_Status__c;
        row.dcmAssignmentStatus = resp.Proposal__r.DCM_Assignment_Status__c;
        row.movedToInterviewDecision = resp.Proposal__r.Moved_To_Interview_Decision__c == true;
        row.interviewStartDateTime = interviewStartByProposal.get(resp.Proposal__c);
        row.interviewRecordStatus = interviewRecordStatusByProposal.get(resp.Proposal__c);
        row.committeeAvgScore = resp.Proposal__r.Committee_Overall_Interview_Score__c;
        row.allCommitteeRatingSubmitted = resp.Proposal__r.All_Committee_Rating_Submitted__c == true;
        row.gtCommitteeEvaluationResponse = resp.Proposal__r.GT_Committee_Evaluation_Response__c;
        row.gtChairCoChairDecision = resp.Proposal__r.GT_Chair_Co_Chair_Decision__c;
            results.add(row);
        }
        return results;
    }

    public class SchemeItemOption {
        @AuraEnabled public String value;
        @AuraEnabled public String label;

        public SchemeItemOption(String value, String label) {
            this.value = value;
            this.label = label;
        }
    }

    public class EligibilityCheckWrapper {
        @AuraEnabled public Id responseId;
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalName;
        @AuraEnabled public String proposalIdDisplay;
        @AuraEnabled public String yearlyScheme;
        @AuraEnabled public String schemeItemName;
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public String applicationStage;
        @AuraEnabled public String status;
        @AuraEnabled public String eligibility;
        @AuraEnabled public String eligibleForPrelim;
        @AuraEnabled public String eligibleForFull;
        @AuraEnabled public String proposalEligibility;
        @AuraEnabled public String prelimReviewerEligibilityStatus;
        @AuraEnabled public String applicantName;
        @AuraEnabled public Id applicantContactId;
        @AuraEnabled public String interviewStatus;
        @AuraEnabled public String preInterviewDocumentationVerified;
        @AuraEnabled public String preAwardDocsVerificationStatus;
        @AuraEnabled public Boolean eligibleForPostInterviewPreAward;
        // the picklist value itself (Approved / Waitlisted / Reject), null while undecided-by-default
        @AuraEnabled public String postAwardDecision;
        @AuraEnabled public String budgetRevisionStatus;
        @AuraEnabled public String dcmAssignmentStatus;
        // Committee Pack -> Interview Decision: true once moved with the button (Proposal__c.Moved_To_Interview_Decision__c)
        @AuraEnabled public Boolean movedToInterviewDecision = false;
        @AuraEnabled public Decimal committeeAvgScore;
        // Interview Decision sub-tab, "Non-Conflicted Rating" column (Proposal__c.All_Committee_Rating_Submitted__c)
        @AuraEnabled public Boolean allCommitteeRatingSubmitted = false;
        @AuraEnabled public Datetime interviewStartDateTime;
        // Interview__c.Status__c of that same (most recent) interview - Interview Scheduled sub-tab "Status" column
        @AuraEnabled public String interviewRecordStatus;
        @AuraEnabled public Datetime createdDate;
        @AuraEnabled public String dueDate;
        // The response record's own Stage__c ('Prelims'/'Full') - not to be confused with
        // applicationStage (Proposal__r.Application_Stages__c), which reflects the Proposal's
        // current stage and can be out of sync with which stage this particular response
        // record belongs to (e.g. a member's old Prelims response once the Proposal has moved
        // on to Full). Used to correctly scope the Full Application tab to Full-stage responses.
        @AuraEnabled public String responseStage;
        @AuraEnabled public String peerApplicationStage;
        @AuraEnabled public Boolean movedToFullStageByGrantTeamMember;
        @AuraEnabled public String peerReviewerEligibilityStatus;
        @AuraEnabled public String recommendedForCommitteeReview;
        @AuraEnabled public Boolean committeeReviewSubmitted;
        @AuraEnabled public String recommendedForChairCoChairStage;
        // Chair/Co-Chair tab's own decision column (Reject / Proceed To Schedule Interview / Undecided).
        @AuraEnabled public String gtCommitteeEvaluationResponse;
        @AuraEnabled public String gtChairCoChairDecision;
        // Eligibility Check sub-tabs: submitted verdicts (Eligible / Not Eligible) for this proposal and stage, whether another
        // Grants Team member said Eligible, and how many submissions the scheme needs (Yearly Scheme Prelim/Full responses required, default 2).
        @AuraEnabled public Integer submittedNonConflictCount = 0;
        @AuraEnabled public Boolean eligibleFromOthers = false;
        @AuraEnabled public Integer requiredResponses = 2;
        // true when every Grants Team response on the proposal is Submitted (Move to Peer Review in the Check Eligibility pop-up)
        @AuraEnabled public Boolean allMembersSubmitted = false;

        public EligibilityCheckWrapper(
            Id responseId,
            Id proposalId,
            String proposalName,
            String proposalIdDisplay,
            String yearlyScheme,
            String schemeItemName,
            String proposalStatus,
            String applicationStage,
            String status,
            String eligibility,
            String eligibleForPrelim,
            String eligibleForFull,
            String proposalEligibility,
            String prelimReviewerEligibilityStatus,
            String applicantName,
            Datetime createdDate,
            String responseStage,
            String peerApplicationStage,
            Boolean movedToFullStageByGrantTeamMember,
            String peerReviewerEligibilityStatus,
            String recommendedForCommitteeReview,
            Boolean committeeReviewSubmitted,
            String recommendedForChairCoChairStage
        ) {
            this.responseId = responseId;
            this.proposalId = proposalId;
            this.proposalName = proposalName;
            this.proposalIdDisplay = proposalIdDisplay;
            this.yearlyScheme = yearlyScheme;
            this.schemeItemName = schemeItemName;
            this.proposalStatus = proposalStatus;
            this.applicationStage = applicationStage;
            this.status = status;
            this.eligibility = eligibility;
            this.eligibleForPrelim = eligibleForPrelim;
            this.eligibleForFull = eligibleForFull;
            this.proposalEligibility = proposalEligibility;
            this.prelimReviewerEligibilityStatus = prelimReviewerEligibilityStatus;
            this.applicantName = applicantName;
            this.createdDate = createdDate;
            this.responseStage = responseStage;
            this.peerApplicationStage = peerApplicationStage;
            this.movedToFullStageByGrantTeamMember = movedToFullStageByGrantTeamMember;
            this.peerReviewerEligibilityStatus = peerReviewerEligibilityStatus;
            this.recommendedForCommitteeReview = recommendedForCommitteeReview;
            this.committeeReviewSubmitted = committeeReviewSubmitted;
            this.recommendedForChairCoChairStage = recommendedForChairCoChairStage;
            this.dueDate = '—';
        }
    }

    // FA Eligibility tab -> bulk "Assign Reviewers": matches Peer reviewers by keyword against
    // each proposal's Yearly_Scheme__c (same keyword-substring algorithm
    // ProposalTriggerHandler.autoAssignReviewers used to run automatically for the Full stage,
    // now manual-only here), creates Reviewer_Mapping__c records for newly matched reviewers,
    // and moves every selected proposal's Proposal_Status__c to 'Peer Review' unconditionally
    // (reviewer count is informational only, same as the old automation - never a gate). Finally
    // emails every Peer reviewer now mapped (new or already-mapped) to any of these proposals,
    // one email per reviewer listing every proposal in this batch they're on.
    @AuraEnabled
    public static BulkAssignReviewersResult bulkAssignReviewersAndMoveToPeerReview(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }

        Map<Id, Proposal__c> proposalsById = new Map<Id, Proposal__c>([
            SELECT Id, Keywords__c, Yearly_Scheme__c
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ]);

        Set<Id> yearlySchemeIds = new Set<Id>();
        for (Proposal__c prop : proposalsById.values()) {
            if (prop.Yearly_Scheme__c != null) {
                yearlySchemeIds.add(prop.Yearly_Scheme__c);
            }
        }

        Map<Id, Set<Id>> existingReviewerIdsByProposal = new Map<Id, Set<Id>>();
        for (Reviewer_Mapping__c existing : [
            SELECT Proposal__c, Reviewer__c
            FROM Reviewer_Mapping__c
            WHERE Proposal__c IN :proposalIds
            AND Application_Stages__c = 'Full'
        ]) {
            if (!existingReviewerIdsByProposal.containsKey(existing.Proposal__c)) {
                existingReviewerIdsByProposal.put(existing.Proposal__c, new Set<Id>());
            }
            existingReviewerIdsByProposal.get(existing.Proposal__c).add(existing.Reviewer__c);
        }

        Map<Id, Set<Id>> reviewerIdsByScheme = new Map<Id, Set<Id>>();
        Set<Id> candidateReviewerIds = new Set<Id>();
        if (!yearlySchemeIds.isEmpty()) {
            for (Scheme_Reviewer__c sr : [
                SELECT Reviewer__c, Yearly_Schemes__c
                FROM Scheme_Reviewer__c
                WHERE Yearly_Schemes__c IN :yearlySchemeIds
                AND Type_of_Reviewer__c = 'Peer'
                AND Reviewer__c != null
                AND Is_Active__c = true
            ]) {
                if (!reviewerIdsByScheme.containsKey(sr.Yearly_Schemes__c)) {
                    reviewerIdsByScheme.put(sr.Yearly_Schemes__c, new Set<Id>());
                }
                reviewerIdsByScheme.get(sr.Yearly_Schemes__c).add(sr.Reviewer__c);
                candidateReviewerIds.add(sr.Reviewer__c);
            }
        }

        Map<Id, Reviewer__c> reviewersById = new Map<Id, Reviewer__c>();
        if (!candidateReviewerIds.isEmpty()) {
            for (Reviewer__c rev : [
                SELECT Id, First_Name__c, Last_Name__c, Email_Address__c, Reviewer_Type__c,
                       (SELECT Keyword_Name__c FROM Keywords__r)
                FROM Reviewer__c
                WHERE Id IN :candidateReviewerIds
                AND Email_Address__c != null
                AND Is_Active__c = true
            ]) {
                reviewersById.put(rev.Id, rev);
            }
        }

        List<Reviewer_Mapping__c> mappingsToInsert = new List<Reviewer_Mapping__c>();
        List<Reviewer_Assignment_Logs__c> logs = new List<Reviewer_Assignment_Logs__c>();
        Integer matchedCount = 0;

        for (Id propId : proposalIds) {
            Proposal__c prop = proposalsById.get(propId);
            if (prop == null) {
                continue;
            }
            List<String> propKeywords = new List<String>();
            if (String.isNotBlank(prop.Keywords__c)) {
                for (String kw : prop.Keywords__c.split(',')) {
                    String normalized = kw.trim().toLowerCase();
                    if (String.isNotBlank(normalized)) {
                        propKeywords.add(normalized);
                    }
                }
            }
            if (propKeywords.isEmpty()) {
                logs.add(new Reviewer_Assignment_Logs__c(Proposal__c = propId, Outcome__c = 'Skipped', Reason__c = 'No keywords defined on proposal'));
                continue;
            }
            if (prop.Yearly_Scheme__c == null) {
                logs.add(new Reviewer_Assignment_Logs__c(Proposal__c = propId, Outcome__c = 'Skipped', Reason__c = 'No Yearly Scheme set on proposal'));
                continue;
            }
            Set<Id> schemeReviewerIds = reviewerIdsByScheme.get(prop.Yearly_Scheme__c);
            if (schemeReviewerIds == null || schemeReviewerIds.isEmpty()) {
                logs.add(new Reviewer_Assignment_Logs__c(Proposal__c = propId, Outcome__c = 'Skipped', Reason__c = 'No Peer Scheme Reviewers found for this Yearly Scheme'));
                continue;
            }
            Set<Id> existingIds = existingReviewerIdsByProposal.get(propId);
            if (existingIds == null) {
                existingIds = new Set<Id>();
            }
            List<Id> matchedIds = new List<Id>();
            for (Id schemeRevId : schemeReviewerIds) {
                if (existingIds.contains(schemeRevId)) {
                    continue;
                }
                Reviewer__c rev = reviewersById.get(schemeRevId);
                if (rev == null) {
                    continue;
                }
                List<SObject> revKeywords = rev.getSObjects('Keywords__r');
                if (revKeywords == null || revKeywords.isEmpty()) {
                    continue;
                }
                Boolean isMatch = false;
                for (SObject kwr : revKeywords) {
                    String keywordName = (String) kwr.get('Keyword_Name__c');
                    if (String.isBlank(keywordName)) {
                        continue;
                    }
                    String revKw = keywordName.toLowerCase();
                    for (String propKw : propKeywords) {
                        if (propKw.contains(revKw)) {
                            isMatch = true;
                            break;
                        }
                    }
                    if (isMatch) {
                        break;
                    }
                }
                if (isMatch) {
                    matchedIds.add(rev.Id);
                }
            }
            for (Id revId : matchedIds) {
                mappingsToInsert.add(new Reviewer_Mapping__c(
                    Proposal__c = propId,
                    Reviewer__c = revId,
                    Status__c = 'Pending',
                    Application_Stages__c = 'Full'
                ));
            }
            matchedCount += matchedIds.size();
            Boolean hasAnyReviewer = !matchedIds.isEmpty() || !existingIds.isEmpty();
            logs.add(new Reviewer_Assignment_Logs__c(
                Proposal__c = propId,
                Outcome__c = hasAnyReviewer ? 'Success' : 'Skipped',
                Reason__c = matchedIds.isEmpty()
                    ? 'No new reviewers matched by keyword'
                    : ('Auto-assigned ' + matchedIds.size() + ' reviewer(s) via manual Assign Reviewers action')
            ));
        }

        if (!mappingsToInsert.isEmpty()) {
            insert mappingsToInsert;
        }
        if (!logs.isEmpty()) {
            try {
                insert logs;
            } catch (Exception e) {
                System.debug(LoggingLevel.ERROR, 'Failed to insert Reviewer_Assignment_Logs__c: ' + e.getMessage());
            }
        }

        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id propId : proposalIds) {
            toUpdate.add(new Proposal__c(Id = propId, Proposal_Status__c = 'Peer Review'));
        }
        update toUpdate;

        List<Reviewer_Mapping__c> allRelevantMappings = [
            SELECT Id
            FROM Reviewer_Mapping__c
            WHERE Proposal__c IN :proposalIds
            AND Application_Stages__c = 'Full'
        ];
        if (!allRelevantMappings.isEmpty()) {
            List<Id> mappingIds = new List<Id>();
            for (Reviewer_Mapping__c m : allRelevantMappings) {
                mappingIds.add(m.Id);
            }
            System.enqueueJob(new EmailNotificationQueueable('PEER_REVIEWER_BULK_ASSIGNMENT', mappingIds));
        }

        BulkAssignReviewersResult result = new BulkAssignReviewersResult();
        result.proposalsMoved = toUpdate.size();
        result.reviewersMatched = matchedCount;
        return result;
    }

    public class BulkMoveResult {
        @AuraEnabled public Integer movedCount = 0;
        @AuraEnabled public List<String> errors = new List<String>();
    }

    // Interview > Committee Pack -> Move to Interview Decision: assigning a DCM only sets DCM_Assignment_Status__c; the proposal stays in
    // Committee Pack until this is called. Only Pre-Interview, Verified proposals whose DCM is Assigned are moved.
    @AuraEnabled
    public static Integer moveToInterviewDecision(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        try {
            List<Proposal__c> proposals = [
                SELECT Id, Moved_To_Interview_Decision__c
                FROM Proposal__c
                WHERE Id IN :proposalIds
                AND RecordType.DeveloperName IN :FELLOWSHIP_RECORD_TYPE_DEV_NAMES
                AND Proposal_Status__c = 'Interview'
                AND Interview_Stage__c = 'Pre-Interview'
                AND Pre_Interview_Documentation_Verified__c = 'Verified'
                AND DCM_Assignment_Status__c = 'Assigned'
                AND Moved_To_Interview_Decision__c = false
            ];
            if (proposals.isEmpty()) {
                throw new AuraHandledException('None of the selected proposals can be moved: a DCM must be assigned and they must not already be in Interview Decision.');
            }
            for (Proposal__c proposal : proposals) {
                proposal.Moved_To_Interview_Decision__c = true;
            }
            update proposals;
            return proposals.size();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // Interview > Committee Pack -> Email to Committee Member: emails the committee members of the selected proposals' Upcoming
    // interviews (CommitteeInterviewInviteJob.sendToCommitteeMembers) and records Last_Email_Status__c / Committee_Invite_Sent_At__c /
    // Show_to_Committee_Member__c on those interviews. Returns a short summary for the toast.
    @AuraEnabled
    public static String emailCommitteeMembers(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        try {
            Set<Id> eligible = new Map<Id, Proposal__c>([
                SELECT Id FROM Proposal__c
                WHERE Id IN :proposalIds
                AND RecordType.DeveloperName IN :FELLOWSHIP_RECORD_TYPE_DEV_NAMES
                AND Proposal_Status__c = 'Interview'
            ]).keySet();
            CommitteeInterviewInviteJob.SendSummary summary = CommitteeInterviewInviteJob.sendToCommitteeMembers(eligible, 'Committee_Invite_Sent_At__c');
            if (summary.interviews == 0) {
                throw new AuraHandledException('None of the selected proposals has an Upcoming or Scheduled interview to email the committee about.');
            }
            return summary.succeeded + ' interview(s) emailed to the committee members' + (summary.failed > 0 ? ', ' + summary.failed + ' failed (see Last Email Status on the interview).' : '.');
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    // Fellowship Applications > Eligibility Check > "Eligible by Both GTs" > "Move to Peer Review" button. Replaces the
    // old automatic move: when the Grants Team marks a proposal Eligible (Eligible_For_Prelim__c = 'Eligible', or all members have
    // submitted and the logged-in member's own verdict is Eligible) nothing
    // moves by itself any more. This sets Proposal_Status__c to 'Prelim Review', and that status change is what runs the
    // existing automation (ProposalTriggerHandler.autoAssignReviewers: keyword reviewer matching, Reviewer_Mapping__c
    // records, assignment log). Only a Grants Team member of the proposal who has not declared a conflict can do it, and
    // each proposal is handled on its own so one failure does not block the others.
    @AuraEnabled
    public static BulkMoveResult bulkMoveToPeerReview(List<Id> proposalIds) {
        BulkMoveResult result = new BulkMoveResult();
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, Application_Stages__c, Eligible_For_Prelim__c
            FROM Proposal__c
            WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :FELLOWSHIP_RECORD_TYPE_DEV_NAMES
        ]);
        Set<Id> memberOf = new Set<Id>();
        Set<Id> myEligible = new Set<Id>();
        for (Grants_Team_Response__c r : [
            SELECT Proposal__c, Eligible_For_Prelim__c FROM Grants_Team_Response__c
            WHERE Proposal__c IN :proposals.keySet()
            AND Grants_Team_Members__r.User__c = :UserInfo.getUserId()
            AND Eligible_For_Prelim__c != 'Conflict'
        ]) {
            memberOf.add(r.Proposal__c);
            if (r.Eligible_For_Prelim__c == 'Eligible') {
                myEligible.add(r.Proposal__c);
            }
        }
        Set<Id> notAllSubmitted = new Set<Id>();
        for (AggregateResult ar : [
            SELECT Proposal__c p FROM Grants_Team_Response__c
            WHERE Proposal__c IN :proposals.keySet() AND Status__c != 'Submitted'
            GROUP BY Proposal__c
        ]) {
            notAllSubmitted.add((Id) ar.get('p'));
        }
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id pid : proposalIds) {
            Proposal__c p = proposals.get(pid);
            if (p == null) {
                result.errors.add(pid + ': Fellowship proposal not found or access denied.');
                continue;
            }
            String label = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            if (p.Proposal_Status__c != 'Eligibility Check') {
                result.errors.add(label + ': no longer at Eligibility Check.');
            } else if (p.Eligible_For_Prelim__c != 'Eligible' && !(myEligible.contains(pid) && !notAllSubmitted.contains(pid))) {
                // allowed when the proposal is Eligible, or when every Grants Team member has submitted and MY verdict is
                // Eligible (the other members' verdicts do not matter)
                result.errors.add(label + ': needs the proposal to be Eligible, or every Grants Team member to have submitted with your verdict Eligible.');
            } else if (!memberOf.contains(pid)) {
                result.errors.add(label + ': only a Grants Team member of this proposal (without a conflict) can move it.');
            } else {
                toUpdate.add(new Proposal__c(Id = pid, Proposal_Status__c = 'Prelim Review'));
            }
        }
        if (toUpdate.isEmpty()) {
            return result;
        }
        List<Database.SaveResult> saves = Database.update(toUpdate, false);
        for (Integer i = 0; i < saves.size(); i++) {
            if (saves[i].isSuccess()) {
                result.movedCount++;
            } else {
                Proposal__c p = proposals.get(toUpdate[i].Id);
                String label = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
                result.errors.add(label + ': ' + saves[i].getErrors()[0].getMessage());
            }
        }
        return result;
    }

    public class BulkAssignReviewersResult {
        @AuraEnabled public Integer proposalsMoved = 0;
        @AuraEnabled public Integer reviewersMatched = 0;
    }
}