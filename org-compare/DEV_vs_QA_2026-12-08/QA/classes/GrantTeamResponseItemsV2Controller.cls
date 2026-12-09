// Clone of GrantTeamResponseItemsController for grantsManagerResponseItemsV2 - kept as its own
// class (not a shared/extended method) because the eligibility rule in saveGrantTeamResponseItems
// below genuinely diverges from v1, rather than just adding extra fields to the response. Cloning
// here means fellowship schemes (still on v1/GrantTeamResponseItemsController) are completely
// unaffected by this change.
public with sharing class GrantTeamResponseItemsV2Controller {

    // The single Picklist question whose answer now drives the member's Eligible/Not Eligible
    // verdict for this checklist (replaces the old "any Boolean answered No" rule) - matches
    // Question__c, the snapshot of Eligibility_Check_List__r.Display_Question__c copied onto
    // Grants_Team_Response_Item__c at creation (see ProposalTriggerHandler.createGrantsTeamResponses).
    private static final String RECOMMENDATION_QUESTION = 'Your recommendation';
    private static final String RECOMMENDATION_ELIGIBLE_VALUE = 'Eligible';

    // The "0. Pre-check" section (conflict of interest) is answered first. A 'No' there means the
    // member has a conflict: the rest of the checklist is skipped and the response is submitted
    // with the verdict 'Conflict', which GrantsTeamResponseHandler ignores (it only counts
    // Eligible / Not Eligible), so a conflicted member never counts towards the decision.
    private static final String VERDICT_CONFLICT = 'Conflict';

    public static Boolean isPrecheckSection(String sectionName) {
        if (String.isBlank(sectionName)) {
            return false;
        }
        String s = sectionName.trim().toLowerCase();
        return s.startsWith('0.') || s.replace('-', '').replace(' ', '').contains('precheck');
    }

    // Not cacheable: called imperatively (not via @wire) from grantsManagerResponseItemsV2.js,
    // right after the modal reopens post-save - a cacheable method here can serve the LDS
    // client cache's stale pre-save response instead of hitting the server, which is exactly
    // why the saved answer wasn't showing until a full page refresh.
    @AuraEnabled
    public static ResponseWrapper getGrantTeamResponseItems(Id proposalId) {
        try {
            if (proposalId == null) {
                throw new AuraHandledException('Proposal Id is required.');
            }

            Id currentUserId = UserInfo.getUserId();

            List<Proposal__c> proposals = [
                SELECT Id, Application_Stages__c, Yearly_Scheme__c
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];
            if (proposals.isEmpty()) {
                throw new AuraHandledException('Proposal not found or access denied.');
            }

            String stage = proposals[0].Application_Stages__c;
            Id yearlySchemeId = proposals[0].Yearly_Scheme__c;

            // Grants Team Members are no longer split by Application_Stages__c - one member
            // record per user per scheme now holds a single Grants_Team_Response__c that spans
            // both stages, so there is no stage to match here anymore.
            List<Grants_Team_Members__c> members = [
                SELECT Id
                FROM Grants_Team_Members__c
                WHERE User__c = :currentUserId
                AND Yearly_Scheme__c = :yearlySchemeId
                LIMIT 1
            ];
            if (members.isEmpty()) {
                return new ResponseWrapper(null, new List<Grants_Team_Response_Item__c>(), false);
            }

            List<Grants_Team_Response__c> responses = [
                SELECT Id, Status__c, Eligible_For_Prelim__c, Eligible_For_Full__c
                FROM Grants_Team_Response__c
                WHERE Proposal__c = :proposalId
                AND Grants_Team_Members__c = :members[0].Id
                LIMIT 1
            ];
            if (responses.isEmpty()) {
                return new ResponseWrapper(null, new List<Grants_Team_Response_Item__c>(), false);
            }

            // The response itself now spans both stages, so "submitted" for the Proposal's
            // current stage means every item belonging to THAT stage has been answered - not
            // the response's overall Status__c, which only reflects whichever stage was
            // completed most recently and would otherwise wrongly lock out the other stage's
            // still-unanswered items (or wrongly unlock an already-answered stage).
            List<Grants_Team_Response_Item__c> items = [
                SELECT Id, Question__c, Name, Type__c, Answer__c, Stage__c,
                       Eligibility_Check_List__r.Section__c, Eligibility_Check_List__r.Is_Mandatory__c,
                       Eligibility_Check_List__r.Response_Options__c, Eligibility_Check_List__r.Sort_Order__c
                FROM Grants_Team_Response_Item__c
                WHERE Grants_Team_Response__c = :responses[0].Id
                AND Stage__c = :stage
                ORDER BY Name
            ];

            // A response saved via "Save Draft" (Status__c = 'Draft') is never treated as
            // submitted, even if every item happens to be answered - it stays editable until
            // the member does a real Save Responses.
            Boolean isSubmitted = !items.isEmpty() && responses[0].Status__c != 'Draft';
            for (Grants_Team_Response_Item__c item : items) {
                if (String.isBlank(item.Answer__c)) {
                    isSubmitted = false;
                    break;
                }
            }

            // A conflict submission leaves every item after the Pre-check unanswered, so it is
            // recognised by this stage's verdict instead - and it is final (read-only) too.
            String stageVerdict = stage == 'Full' ? responses[0].Eligible_For_Full__c : responses[0].Eligible_For_Prelim__c;
            Boolean isConflict = VERDICT_CONFLICT.equals(stageVerdict) && responses[0].Status__c != 'Draft';
            if (isConflict) {
                isSubmitted = true;
            }
            ResponseWrapper wrapper = new ResponseWrapper(responses[0].Id, items, isSubmitted);
            wrapper.isConflict = isConflict;
            return wrapper;
        } catch (Exception e) {
            throw new AuraHandledException('Error fetching grant team response items: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static void saveGrantTeamResponseItems(List<Grants_Team_Response_Item__c> items, Id responseId) {
        try {
            if (items == null || items.isEmpty()) {
                throw new AuraHandledException('No response items to save.');
            }

            List<Grants_Team_Response_Item__c> toUpdate = new List<Grants_Team_Response_Item__c>();
            for (Grants_Team_Response_Item__c item : items) {
                toUpdate.add(new Grants_Team_Response_Item__c(
                    Id = item.Id,
                    Answer__c = item.Answer__c
                ));
            }
            update toUpdate;

            if (responseId == null) {
                return;
            }

            // Eligibility is now driven by the single "Your recommendation" question's answer,
            // not by scanning every Boolean item for a "No" (that rule doesn't generalize to the
            // new Picklist-heavy checklist, where most questions have no Yes/No answer at all).
            // Any value other than the literal 'Eligible' (Not eligible, Return for correction,
            // Discuss at screening, Refer to Grants Manager, or simply not yet answered) counts
            // as Not Eligible - per explicit instruction: "if eligible then eligible, if not then
            // not eligible".
            String recommendationAnswer;
            for (Grants_Team_Response_Item__c item : items) {
                if (RECOMMENDATION_QUESTION.equalsIgnoreCase(item.Question__c)) {
                    recommendationAnswer = item.Answer__c;
                    break;
                }
            }

            // The response no longer carries its own Stage__c (it spans both stages) - the
            // stage these items belong to is read straight off the items being saved instead,
            // which is always exactly one stage since getGrantTeamResponseItems only ever
            // returns one stage's items at a time.
            String stage = items[0].Stage__c;

            Grants_Team_Response__c response = new Grants_Team_Response__c(Id = responseId);
            response.Status__c = 'Submitted';

            String eligibility = RECOMMENDATION_ELIGIBLE_VALUE.equalsIgnoreCase(recommendationAnswer)
                ? 'Eligible'
                : 'Not Eligible';
            // Conflict of interest declared in the Pre-check: the recommendation is not needed
            // (the later sections were skipped) and the member does not vote.
            if (hasPrecheckConflict(responseId, stage)) {
                eligibility = VERDICT_CONFLICT;
            }
            if (stage == 'Prelims') {
                response.Eligible_For_Prelim__c = eligibility;
                response.Status_Prelim__c = 'Submitted';
            } else if (stage == 'Full') {
                response.Eligible_For_Full__c = eligibility;
                response.Status_Full__c = 'Submitted';
            }

            update response;
        } catch (Exception e) {
            throw new AuraHandledException('Error saving grant team response items: ' + e.getMessage());
        }
    }

    // True when this response's Pre-check question (already saved by the caller) is answered 'No'.
    private static Boolean hasPrecheckConflict(Id responseId, String stage) {
        for (Grants_Team_Response_Item__c item : [
            SELECT Answer__c, Eligibility_Check_List__r.Section__c
            FROM Grants_Team_Response_Item__c
            WHERE Grants_Team_Response__c = :responseId
            AND Stage__c = :stage
        ]) {
            if (isPrecheckSection(item.Eligibility_Check_List__r?.Section__c) && 'No'.equalsIgnoreCase(item.Answer__c)) {
                return true;
            }
        }
        return false;
    }

    // "Save Draft" - stores whatever answers the member has entered so far on the
    // Grants_Team_Response_Item__c records and sets ONLY Status__c = 'Draft' on the
    // Grants_Team_Response__c (no eligibility verdict, stage status or any other field).
    // No required-question validation, since the checklist is expected to be incomplete.
    @AuraEnabled
    public static void saveDraftGrantTeamResponseItems(List<Grants_Team_Response_Item__c> items, Id responseId) {
        try {
            if (responseId == null) {
                throw new AuraHandledException('No response record found - please reopen this screen and try again.');
            }
            if (items != null && !items.isEmpty()) {
                List<Grants_Team_Response_Item__c> toUpdate = new List<Grants_Team_Response_Item__c>();
                for (Grants_Team_Response_Item__c item : items) {
                    toUpdate.add(new Grants_Team_Response_Item__c(
                        Id = item.Id,
                        Answer__c = item.Answer__c
                    ));
                }
                update toUpdate;
            }
            update new Grants_Team_Response__c(Id = responseId, Status__c = 'Draft');
        } catch (Exception e) {
            throw new AuraHandledException('Error saving draft: ' + e.getMessage());
        }
    }

    // Manual "Reject" - independent of the checklist answers (and usable whether or not the
    // checklist was already saved). Sets the stage-specific reason field
    // (Reason_for_Rejection_Prelim__c / Reason_for_Rejection_Full__c - split per stage since one
    // Grants_Team_Response__c record spans both stages) and flips that same stage's
    // Eligible_For_Prelim__c / Eligible_For_Full__c to 'Not Eligible' - the same per-member field
    // saveGrantTeamResponseItems sets - so the existing downstream automation
    // (GrantsTeamResponseHandler's "first N responses decide" consensus, which then advances
    // Proposal_Status__c to 'Rejected' via ProposalTriggerHandler) picks it up exactly the same
    // way, with no separate logic needed here.
    @AuraEnabled
    public static void rejectGrantsTeamResponse(Id responseId, Id proposalId, String reasonForRejection) {
        try {
            if (responseId == null) {
                throw new AuraHandledException('No response record to reject - please reopen this screen and try again.');
            }
            if (String.isBlank(reasonForRejection)) {
                throw new AuraHandledException('Reason for Rejection is required.');
            }
            if (proposalId == null) {
                throw new AuraHandledException('Proposal Id is required.');
            }

            List<Proposal__c> proposals = [
                SELECT Id, Application_Stages__c
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];
            if (proposals.isEmpty()) {
                throw new AuraHandledException('Proposal not found or access denied.');
            }
            String stage = proposals[0].Application_Stages__c;

            Grants_Team_Response__c response = new Grants_Team_Response__c(
                Id = responseId,
                Status__c = 'Submitted'
            );
            if (stage == 'Prelims') {
                response.Eligible_For_Prelim__c = 'Not Eligible';
                response.Status_Prelim__c = 'Submitted';
                response.Reason_for_Rejection_Prelim__c = reasonForRejection;
            } else if (stage == 'Full') {
                response.Eligible_For_Full__c = 'Not Eligible';
                response.Status_Full__c = 'Submitted';
                response.Reason_for_Rejection_Full__c = reasonForRejection;
            }
            update response;
        } catch (Exception e) {
            throw new AuraHandledException('Error rejecting application: ' + e.getMessage());
        }
    }

    public class ResponseWrapper {
        @AuraEnabled public Id responseId;
        @AuraEnabled public List<Grants_Team_Response_Item__c> items;
        @AuraEnabled public Boolean isSubmitted;
        @AuraEnabled public Boolean isConflict = false;   // Pre-check answered No and submitted: verdict 'Conflict'

        public ResponseWrapper(Id responseId, List<Grants_Team_Response_Item__c> items, Boolean isSubmitted) {
            this.responseId = responseId;
            this.items = items;
            this.isSubmitted = isSubmitted;
        }
    }
}