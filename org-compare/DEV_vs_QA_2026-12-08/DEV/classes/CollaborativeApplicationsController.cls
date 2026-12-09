/**
 * Collaborative Grants' own "My Dashboard" backend - cloned from
 * MyEligibilityChecksController, scoped to just the three Collaborative
 * Grants Record Types. Collaborative Grants is a structurally different
 * scheme (multi-institutional / multi-PI) from the fellowship schemes this
 * dashboard was originally built for, so it gets its own controller +
 * component (collaborativeApplicationsLWC) rather than extending the shared
 * one - same isolation precedent used for the CPHI/IF Full Application form.
 */
public with sharing class CollaborativeApplicationsController {

    public static final Set<String> COLLABORATIVE_GRANTS_RECORD_TYPES = new Set<String>{
        'Career_Development_Grants_CDG',
        'Catalytic_Collaborative_Grants_CCG',
        'Multi_institutional_Collaborative_Grants_MCG'
    };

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
                Peer_Application_Stage__c = 'Draft'
            ));
        }
        update proposalsToUpdate;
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
                AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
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
                AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
                AND Proposal_Status__c = 'Interview'
            ]).keySet();
            CommitteeInterviewInviteJob.SendSummary summary = CommitteeInterviewInviteJob.sendToCommitteeMembers(eligible);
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

    // ---- Pre-Award tab (Collaborative's own copies of the Fellowship Applications Pre Award Email / Move to Award) ----

    // Pre-Award tab -> Pre Award Email: proposals with Budget_Revision_Status__c = 'Submitted' and Pre_Award_Docs_Verification_Status__c
    // not yet 'Verified' (Post-Interview stage, Approved for Pre-Award). The "Eligible for Post-Interview/Pre-Award" email + notification
    // go to the applicants and Invited_For_Post_Interview_Award__c is set; the proposal's Proposal_Status__c is NOT changed.
    @AuraEnabled
    public static Integer sendPreAwardTabEmails(List<Id> proposalIds) {
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        try {
            List<Proposal__c> proposals = new List<Proposal__c>();
            for (Proposal__c candidate : [
                SELECT Id, Proposal_Id__c, Budget_Revision_Status__c, Pre_Award_Docs_Verification_Status__c
                FROM Proposal__c
                WHERE Id IN :proposalIds
                AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
                AND Interview_Stage__c = 'Post-Interview'
                AND Eligible_For_Post_Interview_Pre_Award__c = 'Approved'
            ]) {
                if (candidate.Budget_Revision_Status__c == 'Submitted' && candidate.Pre_Award_Docs_Verification_Status__c != 'Verified') {
                    proposals.add(candidate);
                }
            }
            if (proposals.isEmpty()) {
                throw new AuraHandledException('None of the selected proposals are Eligible for Post-Interview/Pre-Award.');
            }
            List<Id> eligibleProposalIds = new List<Id>();
            for (Proposal__c proposal : proposals) {
                eligibleProposalIds.add(proposal.Id);
                proposal.Invited_For_Post_Interview_Award__c = true;
            }
            update proposals;
            createPostInterviewEligibleNotifications(proposals);

            Map<Id, String> loginLinks = new Map<Id, String>();
            for (Id proposalId : eligibleProposalIds) {
                loginLinks.put(proposalId, loginLink());
            }
            System.enqueueJob(new EmailNotificationQueueable('POST_INTERVIEW_ELIGIBLE', eligibleProposalIds, loginLinks, 'Proposal_Eligible_For_Post_Interview'));
            return eligibleProposalIds.size();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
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
                AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
                AND Budget_Revision_Status__c = 'Submitted'
                AND Pre_Award_Docs_Verification_Status__c = 'Verified'
                AND Proposal_Status__c != 'Award'
            ];
            if (proposals.isEmpty()) {
                throw new AuraHandledException('None of the selected proposals can be moved: they need Budget Revision Status = Submitted, Pre-Award Docs Status = Verified, and must not already be at Award.');
            }
            List<Id> movedIds = new List<Id>();
            Map<Id, String> loginLinks = new Map<Id, String>();
            for (Proposal__c proposal : proposals) {
                proposal.Proposal_Status__c = 'Award';
                movedIds.add(proposal.Id);
                loginLinks.put(proposal.Id, loginLink());
            }
            update proposals;
            System.enqueueJob(new EmailNotificationQueueable('PRE_AWARD_DOCS_VERIFIED', movedIds, loginLinks, 'Proposal_Pre_Award_Docs_Verified'));
            return movedIds.size();
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    private static String loginLink() {
        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c) ? reactSiteLink.URL_Value__c.trim() : '';
        while (baseUrl.endsWith('/')) {
            baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
        }
        return baseUrl + '/login';
    }

    // One portal Notification__c per applicant (every Collaborative Grants applicant association) alongside the email above.
    private static void createPostInterviewEligibleNotifications(List<Proposal__c> proposals) {
        Map<Id, String> applicationIdByProposal = new Map<Id, String>();
        for (Proposal__c proposal : proposals) {
            applicationIdByProposal.put(proposal.Id, proposal.Proposal_Id__c);
        }
        List<Notification__c> notificationsToInsert = new List<Notification__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Proposal__c, Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :applicationIdByProposal.keySet()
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

    // Committee Review > "Move to Chair/Co-Chair" button. The Committee Evaluation screen's "Eligible for Chair/Co-Chair" decision only marks the
    // proposal (Recommended_for_Chair_Co_Chair_Stage__c = 'Yes'); this is the manual move. Each proposal is handled on its own, so one that is
    // not ready is reported back without blocking the others.
    @AuraEnabled
    public static BulkMoveResult bulkMoveToChairCoChair(List<Id> proposalIds) {
        BulkMoveResult result = new BulkMoveResult();
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, Recommended_for_Chair_Co_Chair_Stage__c
            FROM Proposal__c
            WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
        ]);
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id pid : proposalIds) {
            Proposal__c p = proposals.get(pid);
            if (p == null) {
                result.errors.add(pid + ': Collaborative proposal not found or access denied.');
                continue;
            }
            String label = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            if (p.Proposal_Status__c != 'Committee Review') {
                result.errors.add(label + ': no longer at Committee Review.');
            } else if (p.Recommended_for_Chair_Co_Chair_Stage__c != 'Yes') {
                result.errors.add(label + ': not marked Eligible for Chair/Co-Chair yet.');
            } else {
                toUpdate.add(new Proposal__c(Id = pid, Proposal_Status__c = 'Chair/Co-Chair'));
            }
        }
        if (!toUpdate.isEmpty()) {
            Database.SaveResult[] saved = Database.update(toUpdate, false);
            for (Integer i = 0; i < saved.size(); i++) {
                if (saved[i].isSuccess()) {
                    result.movedCount++;
                } else {
                    result.errors.add(toUpdate[i].Id + ': ' + saved[i].getErrors()[0].getMessage());
                }
            }
        }
        return result;
    }

    // Chair/Co-Chair > "Move to Peer Review" button. The Chair/Co-Chair Evaluation screen's "Eligible for Peer Review" decision only marks the
    // proposal (GT_Chair_Co_Chair_Decision__c = 'Eligible for Interview'); this is the manual move.
    @AuraEnabled
    public static BulkMoveResult bulkMoveToPeerReviewFromChair(List<Id> proposalIds) {
        BulkMoveResult result = new BulkMoveResult();
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, GT_Chair_Co_Chair_Decision__c
            FROM Proposal__c
            WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
        ]);
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id pid : proposalIds) {
            Proposal__c p = proposals.get(pid);
            if (p == null) {
                result.errors.add(pid + ': Collaborative proposal not found or access denied.');
                continue;
            }
            String label = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            if (p.Proposal_Status__c != 'Chair/Co-Chair') {
                result.errors.add(label + ': no longer at Chair/Co-Chair.');
            } else if (p.GT_Chair_Co_Chair_Decision__c != 'Eligible for Interview') {
                result.errors.add(label + ': not marked Eligible for Peer Review yet.');
            } else {
                toUpdate.add(new Proposal__c(Id = pid, Proposal_Status__c = 'Peer Review'));
            }
        }
        if (!toUpdate.isEmpty()) {
            Database.SaveResult[] saved = Database.update(toUpdate, false);
            for (Integer i = 0; i < saved.size(); i++) {
                if (saved[i].isSuccess()) {
                    result.movedCount++;
                } else {
                    result.errors.add(toUpdate[i].Id + ': ' + saved[i].getErrors()[0].getMessage());
                }
            }
        }
        return result;
    }

    // Peer Review > "Move to Interview" button. The Peer Evaluation screen's "Eligible for Interview" decision only marks the proposal
    // (Recommended_for_Committee_Review__c = 'Yes'); this is the manual move to Interview > Schedule Interview.
    @AuraEnabled
    public static BulkMoveResult bulkMoveToInterview(List<Id> proposalIds) {
        BulkMoveResult result = new BulkMoveResult();
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, Recommended_for_Committee_Review__c
            FROM Proposal__c
            WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
        ]);
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        for (Id pid : proposalIds) {
            Proposal__c p = proposals.get(pid);
            if (p == null) {
                result.errors.add(pid + ': Collaborative proposal not found or access denied.');
                continue;
            }
            String label = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            if (p.Proposal_Status__c != 'Peer Review') {
                result.errors.add(label + ': no longer at Peer Review.');
            } else if (p.Recommended_for_Committee_Review__c != 'Yes') {
                result.errors.add(label + ': not marked Eligible for Interview yet.');
            } else {
                toUpdate.add(new Proposal__c(Id = pid, Proposal_Status__c = 'Interview', Interview_Stage__c = 'Schedule Interview'));
            }
        }
        if (!toUpdate.isEmpty()) {
            Database.SaveResult[] saved = Database.update(toUpdate, false);
            for (Integer i = 0; i < saved.size(); i++) {
                if (saved[i].isSuccess()) {
                    result.movedCount++;
                } else {
                    result.errors.add(toUpdate[i].Id + ': ' + saved[i].getErrors()[0].getMessage());
                }
            }
        }
        return result;
    }

    public class BulkMoveResult {
        @AuraEnabled public Integer movedCount = 0;
        @AuraEnabled public List<String> errors = new List<String>();
    }

    // FA Eligibility > "Eligible by Both GTs" > "Move to Committee Review" button. Replaces the old automatic move
    // (CollaborativeProposalTriggerHandler.advanceToCommitteeReviewOnFullEligible no longer moves anything): when the Grants Team
    // marks a proposal Eligible nothing moves by itself. This sets Proposal_Status__c to 'Committee Review', and that status change runs the
    // existing automation (CollaborativeProposalTriggerHandler.createCommitteeRecordsOnCommitteeReview creates the Proposal_Committee__c records).
    // Allowed when the proposal is Eligible (Eligible_For_Full__c), or when every Grants Team member has submitted and the logged-in member's
    // own verdict is Eligible. Only a Grants Team member of the proposal who has not declared a conflict can do it, and each proposal is
    // handled on its own so one failure does not block the others.
    @AuraEnabled
    public static BulkMoveResult bulkMoveToCommitteeReview(List<Id> proposalIds) {
        BulkMoveResult result = new BulkMoveResult();
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, Eligible_For_Full__c
            FROM Proposal__c
            WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
        ]);
        Set<Id> memberOf = new Set<Id>();
        Set<Id> myEligible = new Set<Id>();
        for (Grants_Team_Response__c r : [
            SELECT Proposal__c, Eligible_For_Full__c FROM Grants_Team_Response__c
            WHERE Proposal__c IN :proposals.keySet()
            AND Grants_Team_Members__r.User__c = :UserInfo.getUserId()
            AND Eligible_For_Full__c != 'Conflict'
        ]) {
            memberOf.add(r.Proposal__c);
            if (r.Eligible_For_Full__c == 'Eligible') {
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
                result.errors.add(pid + ': Collaborative proposal not found or access denied.');
                continue;
            }
            String label = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            if (p.Proposal_Status__c != 'Peer_Eligibility_Check') {
                result.errors.add(label + ': no longer at FA Eligibility.');
            } else if (p.Eligible_For_Full__c != 'Eligible' && !(myEligible.contains(pid) && !notAllSubmitted.contains(pid))) {
                result.errors.add(label + ': needs the proposal to be Eligible, or every Grants Team member to have submitted with your verdict Eligible.');
            } else if (!memberOf.contains(pid)) {
                result.errors.add(label + ': only a Grants Team member of this proposal (without a conflict) can move it.');
            } else {
                toUpdate.add(new Proposal__c(Id = pid, Proposal_Status__c = 'Committee Review'));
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
                   Proposal__r.RecordType.DeveloperName,
                   Proposal__r.Yearly_Scheme__r.Name,
                   Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name,
                   Proposal__r.Yearly_Scheme__r.Prelim_Grants_Responses_Required__c,
                   Proposal__r.Yearly_Scheme__r.Full_Grants_Responses_Required__c
            FROM Grants_Team_Response__c
            WHERE Grants_Team_Members__c IN :memberIds
            AND Proposal__c != NULL
            AND Proposal__r.RecordType.DeveloperName IN :COLLABORATIVE_GRANTS_RECORD_TYPES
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

        // Interview tab (Committee Pack / Interview Decision): each proposal's most recently scheduled interview.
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

        // FA Eligibility sub-tabs: how many members have submitted a verdict (Conflict is not counted) and
        // whether any OTHER member said Eligible, per proposal and stage.
        Set<Id> myResponseIds = new Set<Id>();
        Map<Id, String> stageByProposal = new Map<Id, String>();
        for (Grants_Team_Response__c resp : responses) {
            myResponseIds.add(resp.Id);
            stageByProposal.put(resp.Proposal__c, resp.Proposal__r.Application_Stages__c);
        }
        Map<Id, Integer> submittedCountByProposal = new Map<Id, Integer>();
        Set<Id> proposalsEligibleFromOthers = new Set<Id>();
        Set<Id> proposalsWithPendingResponses = new Set<Id>();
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
            // Proposals where at least one Grants Team response is not submitted yet (Move to Committee Review waits for everyone).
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
            row.gtCommitteeEvaluationResponse = resp.Proposal__r.GT_Committee_Evaluation_Response__c;
            row.gtChairCoChairDecision = resp.Proposal__r.GT_Chair_Co_Chair_Decision__c;
            // FA Eligibility sub-tabs (same idea as the Fellowship Applications Eligibility Check screen)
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
            row.eligibleForPostInterviewPreAward = resp.Proposal__r.Eligible_For_Post_Interview_Pre_Award__c == 'Approved';
            row.postAwardDecision = resp.Proposal__r.Eligible_For_Post_Interview_Pre_Award__c;
            row.budgetRevisionStatus = resp.Proposal__r.Budget_Revision_Status__c;
            row.dcmAssignmentStatus = resp.Proposal__r.DCM_Assignment_Status__c;
            row.movedToInterviewDecision = resp.Proposal__r.Moved_To_Interview_Decision__c == true;
            row.committeeAvgScore = resp.Proposal__r.Committee_Overall_Interview_Score__c;
            row.interviewStartDateTime = interviewStartByProposal.get(resp.Proposal__c);
            row.interviewRecordStatus = interviewRecordStatusByProposal.get(resp.Proposal__c);
            row.allCommitteeRatingSubmitted = resp.Proposal__r.All_Committee_Rating_Submitted__c == true;
            results.add(row);
        }
        return results;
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
        // FA Eligibility sub-tabs: Grants Team members who submitted Eligible / Not Eligible (Conflict not counted),
        // whether another member said Eligible, whether every member has submitted, and how many responses the scheme requires.
        @AuraEnabled public Integer submittedNonConflictCount = 0;
        @AuraEnabled public Boolean eligibleFromOthers = false;
        @AuraEnabled public Boolean allMembersSubmitted = false;
        @AuraEnabled public Integer requiredResponses = 2;
        @AuraEnabled public String interviewStatus;
        @AuraEnabled public String preInterviewDocumentationVerified;
        @AuraEnabled public String preAwardDocsVerificationStatus;
        @AuraEnabled public Boolean eligibleForPostInterviewPreAward;
        @AuraEnabled public String postAwardDecision;
        @AuraEnabled public String budgetRevisionStatus;
        @AuraEnabled public String dcmAssignmentStatus;
        // Committee Pack -> Interview Decision: true once the Grants Team has moved the proposal (Proposal__c.Moved_To_Interview_Decision__c)
        @AuraEnabled public Boolean movedToInterviewDecision = false;
        @AuraEnabled public Decimal committeeAvgScore;
        @AuraEnabled public Datetime interviewStartDateTime;
        // Interview__c.Status__c of that same interview (Interview Scheduled sub-tab "Status" column)
        @AuraEnabled public String interviewRecordStatus;
        // Interview Decision sub-tab "Non-Conflicted Rating" column (Proposal__c.All_Committee_Rating_Submitted__c)
        @AuraEnabled public Boolean allCommitteeRatingSubmitted = false;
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
        // Committee Review tab "GT Committee Evaluation Response" column (Proposal__c.GT_Committee_Evaluation_Response__c)
        @AuraEnabled public String gtCommitteeEvaluationResponse;
        // Chair/Co-Chair tab: Proposal__c.GT_Chair_Co_Chair_Decision__c ('Eligible for Interview' is the mark for Eligible for Peer Review)
        @AuraEnabled public String gtChairCoChairDecision;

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
}