public with sharing class RMGrantTeamResponseItemsController {

    private static final String VERDICT_CONFLICT = 'Conflict';
    private static final String VERDICT_ELIGIBLE = 'Eligible';
    private static final String VERDICT_NOT_ELIGIBLE = 'Not Eligible';
    private static final Integer MIN_ELIGIBLE_RESPONSES = 2;

    // True when this response's Pre-check question (already saved by the caller) is answered 'No'.
    private static Boolean hasPrecheckConflict(Id responseId) {
        for (Grants_Team_Response_Item__c item : [
            SELECT Answer__c, Eligibility_Check_List__r.Section__c
            FROM Grants_Team_Response_Item__c
            WHERE Grants_Team_Response__c = :responseId
        ]) {
            if (GrantTeamResponseItemsV2Controller.isPrecheckSection(item.Eligibility_Check_List__r?.Section__c)
                && 'No'.equalsIgnoreCase(item.Answer__c)) {
                return true;
            }
        }
        return false;
    }

    // Verdict of one member's saved answers: Conflict (Pre-check 'No'), else the "Your recommendation"
    // answer (Eligible / anything else = Not Eligible); without that question, any Yes/No 'No' = Not Eligible.
    private static String computeVerdict(Id responseId) {
        if (hasPrecheckConflict(responseId)) {
            return VERDICT_CONFLICT;
        }
        Boolean anyBooleanNo = false;
        for (Grants_Team_Response_Item__c item : [
            SELECT Answer__c, Type__c, Question__c
            FROM Grants_Team_Response_Item__c
            WHERE Grants_Team_Response__c = :responseId
        ]) {
            // "Your recommendation" decides: 'Eligible' = Eligible, any other option (Not eligible,
            // Return for correction, Refer to Grants Manager) = Not Eligible.
            if (item.Question__c != null && item.Question__c.toLowerCase().contains('your recommendation')
                && String.isNotBlank(item.Answer__c)) {
                return 'Eligible'.equalsIgnoreCase(item.Answer__c.trim()) ? VERDICT_ELIGIBLE : VERDICT_NOT_ELIGIBLE;
            }
            if (item.Type__c == 'Boolean' && 'No'.equalsIgnoreCase(item.Answer__c)) {
                anyBooleanNo = true;
            }
        }
        // No recommendation question on this checklist: fall back to any Yes/No 'No'.
        return anyBooleanNo ? VERDICT_NOT_ELIGIBLE : VERDICT_ELIGIBLE;
    }

    // Proposal.Eligible__c = at least 2 submitted members say Eligible and no submitted member says
    // Not Eligible (Conflict members are ignored). Recomputed on every submission.
    private static void refreshProposalEligible(Id proposalId) {
        Integer eligible = 0;
        Integer notEligible = 0;
        for (Grants_Team_Response__c r : [
            SELECT Eligible_For_Prelim__c FROM Grants_Team_Response__c
            WHERE Proposal__c = :proposalId AND Status__c = 'Submitted'
        ]) {
            if (r.Eligible_For_Prelim__c == VERDICT_ELIGIBLE) {
                eligible++;
            } else if (r.Eligible_For_Prelim__c == VERDICT_NOT_ELIGIBLE) {
                notEligible++;
            }
        }
        Boolean value = eligible >= MIN_ELIGIBLE_RESPONSES && notEligible == 0;
        Proposal__c current = [SELECT Eligible__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
        if (current.Eligible__c != value) {
            update new Proposal__c(Id = proposalId, Eligible__c = value);
        }
    }

    public class BulkMoveResult {
        @AuraEnabled public Integer movedCount = 0;
        @AuraEnabled public List<String> errors = new List<String>();
    }

    // Bulk "Move to Committee Review" for proposals whose Eligible__c is true. Each proposal is
    // handled on its own so one failure does not block the rest.
    @AuraEnabled
    public static BulkMoveResult bulkMoveToCommitteeReview(List<Id> proposalIds) {
        BulkMoveResult result = new BulkMoveResult();
        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, Eligible__c
            FROM Proposal__c
            WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :RMProposalStageService.RM_RECORD_TYPES
        ]);
        Set<Id> memberOf = new Set<Id>();
        for (Grants_Team_Response__c r : [
            SELECT Proposal__c FROM Grants_Team_Response__c
            WHERE Proposal__c IN :proposals.keySet()
            AND Grants_Team_Members__r.User__c = :UserInfo.getUserId()
            AND Eligible_For_Prelim__c != :VERDICT_CONFLICT
        ]) {
            memberOf.add(r.Proposal__c);
        }
        Set<Id> ready = new Set<Id>();
        for (Id pid : proposalIds) {
            Proposal__c p = proposals.get(pid);
            if (p == null) {
                result.errors.add(pid + ': RM proposal not found or access denied.');
                continue;
            }
            String label = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            if (p.Proposal_Status__c != RMProposalStageService.STATUS_ELIGIBILITY_CHECK) {
                result.errors.add(label + ': no longer at Eligibility Check.');
            } else if (p.Eligible__c != true) {
                result.errors.add(label + ': not marked Eligible by two Grants Team members.');
            } else if (!memberOf.contains(pid)) {
                result.errors.add(label + ': only a Grants Team member of this proposal (without a conflict) can move it.');
            } else {
                ready.add(pid);
            }
        }
        if (ready.isEmpty()) {
            return result;
        }

        // Committee members are copied onto ALL ready proposals in a single insert, so each member
        // gets ONE assignment email listing every proposal (not one email per proposal). The clone
        // happens before the status change, as in RMProposalStageService.setStatus.
        Savepoint sp = Database.setSavepoint();
        try {
            RMProposalStageService.cloneCommitteeMembers(ready);
            List<Proposal__c> toUpdate = new List<Proposal__c>();
            for (Id pid : ready) {
                toUpdate.add(new Proposal__c(Id = pid, Proposal_Status__c = RMProposalStageService.STATUS_COMMITTEE_REVIEW));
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
        } catch (Exception e) {
            Database.rollback(sp);
            result.errors.add('Unable to move the selected proposals: ' + e.getMessage());
        }
        return result;
    }

    // Not cacheable: called imperatively right after the modal reopens post-save, and a cached
    // pre-save response would show stale answers.
    // Unlike GrantTeamResponseItemsController, no Prelims/Full stage is involved - the member's
    // whole checklist is returned, and "submitted" is simply the response's own Status__c.
    @AuraEnabled
    public static ResponseWrapper getGrantTeamResponseItems(Id proposalId) {
        try {
            Proposal__c proposal = RMProposalStageService.getRMProposal(proposalId);

            List<Grants_Team_Response__c> responses = [
                SELECT Id, Status__c, Eligible_For_Prelim__c
                FROM Grants_Team_Response__c
                WHERE Proposal__c = :proposalId
                AND Grants_Team_Members__r.User__c = :UserInfo.getUserId()
                LIMIT 1
            ];
            if (responses.isEmpty()) {
                return new ResponseWrapper(null, new List<Grants_Team_Response_Item__c>(), false);
            }

            List<Grants_Team_Response_Item__c> items = [
                SELECT Id, Question__c, Name, Type__c, Answer__c, Stage__c,
                       Eligibility_Check_List__r.Section__c, Eligibility_Check_List__r.Is_Mandatory__c,
                       Eligibility_Check_List__r.Response_Options__c, Eligibility_Check_List__r.Sort_Order__c
                FROM Grants_Team_Response_Item__c
                WHERE Grants_Team_Response__c = :responses[0].Id
                ORDER BY Name
            ];

            Boolean isSubmitted = responses[0].Status__c == 'Submitted'
                || proposal.Proposal_Status__c != RMProposalStageService.STATUS_ELIGIBILITY_CHECK;
            ResponseWrapper wrapper = new ResponseWrapper(responses[0].Id, items, isSubmitted);
            wrapper.isConflict = responses[0].Status__c == 'Submitted' && VERDICT_CONFLICT.equals(responses[0].Eligible_For_Prelim__c);
            // Reject / Move to Committee Review are manual: offered only once EVERY Grants Team member
            // of this proposal has submitted (a Conflict counts as submitted).
            Boolean atEligibilityCheck = proposal.Proposal_Status__c == RMProposalStageService.STATUS_ELIGIBILITY_CHECK;
            wrapper.pendingCount = atEligibilityCheck ? countPendingResponses(proposalId) : 0;
            wrapper.canDecide = atEligibilityCheck
                && responses[0].Status__c == 'Submitted'
                && !wrapper.isConflict
                && wrapper.pendingCount == 0;
            return wrapper;
        } catch (QueryException e) {
            throw new AuraHandledException('Error fetching grant team response items: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static void saveGrantTeamResponseItems(
        List<Grants_Team_Response_Item__c> items,
        Id responseId,
        Id proposalId
    ) {
        try {
            if (items == null || items.isEmpty()) {
                throw new AuraHandledException('No response items to save.');
            }
            Grants_Team_Response__c response = getOwnOpenResponse(responseId, proposalId);

            List<Grants_Team_Response_Item__c> toUpdate = new List<Grants_Team_Response_Item__c>();
            for (Grants_Team_Response_Item__c item : items) {
                toUpdate.add(new Grants_Team_Response_Item__c(Id = item.Id, Answer__c = item.Answer__c));
            }
            update toUpdate;

            // 'No' on the Pre-check question = conflict of interest: the response is submitted with the
            // verdict 'Conflict'; that member cannot take the Reject / Move to Committee Review decision.
            // Otherwise the verdict is 'Not Eligible' when any Yes/No (Boolean) answer is 'No', else 'Eligible'.
            Grants_Team_Response__c submitted = new Grants_Team_Response__c(Id = response.Id, Status__c = 'Submitted');
            submitted.Eligible_For_Prelim__c = computeVerdict(response.Id);
            update submitted;
            refreshProposalEligible(proposalId);
            // No automatic decision: the proposal stays at Eligibility Check until a Grants Team member
            // manually chooses Reject or Move to Committee Review (see below). Writing the verdict does
            // not move the stage: GrantsTeamResponseHandler skips RM record types.
        } catch (DmlException e) {
            throw new AuraHandledException('Error saving grant team response items: ' + e.getDmlMessage(0));
        }
    }

    // "Save Draft" - stores the answers entered so far (no required-question validation) and marks
    // the response as Draft. It stays open (not Submitted), so it can be edited and submitted later,
    // and it does not count towards decideEligibility.
    @AuraEnabled
    public static void saveDraftGrantTeamResponseItems(List<Grants_Team_Response_Item__c> items, Id responseId, Id proposalId) {
        try {
            Grants_Team_Response__c response = getOwnOpenResponse(responseId, proposalId);

            if (items != null && !items.isEmpty()) {
                List<Grants_Team_Response_Item__c> toUpdate = new List<Grants_Team_Response_Item__c>();
                for (Grants_Team_Response_Item__c item : items) {
                    toUpdate.add(new Grants_Team_Response_Item__c(Id = item.Id, Answer__c = item.Answer__c));
                }
                update toUpdate;
            }
            update new Grants_Team_Response__c(Id = response.Id, Status__c = 'Draft');
        } catch (DmlException e) {
            throw new AuraHandledException('Error saving draft: ' + e.getDmlMessage(0));
        }
    }

    // Manual decision 1: Reject the PROPOSAL (reason required). Any Grants Team member of the proposal
    // may do it once everyone has submitted.
    @AuraEnabled
    public static void rejectProposal(Id proposalId, String reasonForRejection) {
        if (String.isBlank(reasonForRejection)) {
            throw new AuraHandledException('Reason for Rejection is required.');
        }
        assertCanDecide(proposalId);
        RMProposalStageService.setStatus(proposalId, RMProposalStageService.STATUS_REJECTED, reasonForRejection);
    }

    // Manual decision 2: Move the proposal to Committee Review (committee members are copied onto it
    // by RMProposalStageService.setStatus).
    @AuraEnabled
    public static void moveToCommitteeReview(Id proposalId) {
        assertCanDecide(proposalId);
        RMProposalStageService.setStatus(proposalId, RMProposalStageService.STATUS_COMMITTEE_REVIEW, null);
    }

    private static Integer countPendingResponses(Id proposalId) {
        return [
            SELECT COUNT() FROM Grants_Team_Response__c
            WHERE Proposal__c = :proposalId AND Status__c != 'Submitted'
        ];
    }

    // The proposal must be at Eligibility Check, the caller must be one of its Grants Team members who
    // has submitted their own (non-Conflict) response, and no other member may still be pending.
    private static void assertCanDecide(Id proposalId) {
        Proposal__c proposal = RMProposalStageService.getRMProposal(proposalId);
        if (proposal.Proposal_Status__c != RMProposalStageService.STATUS_ELIGIBILITY_CHECK) {
            throw new AuraHandledException('This proposal is no longer at Eligibility Check.');
        }
        List<Grants_Team_Response__c> own = [
            SELECT Id, Status__c, Eligible_For_Prelim__c
            FROM Grants_Team_Response__c
            WHERE Proposal__c = :proposalId
            AND Grants_Team_Members__r.User__c = :UserInfo.getUserId()
            LIMIT 1
        ];
        if (own.isEmpty()) {
            throw new AuraHandledException('Only a Grants Team member of this proposal can take this decision.');
        }
        if (own[0].Status__c != 'Submitted') {
            throw new AuraHandledException('Submit your own response first.');
        }
        if (VERDICT_CONFLICT.equals(own[0].Eligible_For_Prelim__c)) {
            throw new AuraHandledException('You declared a conflict of interest, so you cannot take this decision.');
        }
        Integer pending = countPendingResponses(proposalId);
        if (pending > 0) {
            throw new AuraHandledException(pending + ' Grants Team member(s) have not submitted their response yet.');
        }
    }

    // The response must belong to the running user, to this proposal, and the proposal must still
    // be at Eligibility Check.
    private static Grants_Team_Response__c getOwnOpenResponse(Id responseId, Id proposalId) {
        if (responseId == null) {
            throw new AuraHandledException('No response record found - please reopen this screen and try again.');
        }
        Proposal__c proposal = RMProposalStageService.getRMProposal(proposalId);
        if (proposal.Proposal_Status__c != RMProposalStageService.STATUS_ELIGIBILITY_CHECK) {
            throw new AuraHandledException('This proposal is no longer at Eligibility Check.');
        }
        List<Grants_Team_Response__c> responses = [
            SELECT Id, Status__c
            FROM Grants_Team_Response__c
            WHERE Id = :responseId
            AND Proposal__c = :proposalId
            AND Grants_Team_Members__r.User__c = :UserInfo.getUserId()
            LIMIT 1
        ];
        if (responses.isEmpty()) {
            throw new AuraHandledException('Response not found or access denied.');
        }
        if (responses[0].Status__c == 'Submitted') {
            throw new AuraHandledException('Your response has already been submitted.');
        }
        return responses[0];
    }

    public class ResponseWrapper {
        @AuraEnabled public Id responseId;
        @AuraEnabled public List<Grants_Team_Response_Item__c> items;
        @AuraEnabled public Boolean isSubmitted;
        @AuraEnabled public Boolean canDecide = false;     // all members submitted: Reject / Move to Committee Review allowed
        @AuraEnabled public Integer pendingCount = 0;      // members who have not submitted yet
        @AuraEnabled public Boolean isConflict = false;   // Pre-check answered No and submitted: verdict 'Conflict'

        public ResponseWrapper(Id responseId, List<Grants_Team_Response_Item__c> items, Boolean isSubmitted) {
            this.responseId = responseId;
            this.items = items;
            this.isSubmitted = isSubmitted;
        }
    }
}