public with sharing class RMGrantTeamResponseItemsController {

    // Not cacheable: called imperatively right after the modal reopens post-save, and a cached
    // pre-save response would show stale answers.
    // Unlike GrantTeamResponseItemsController, no Prelims/Full stage is involved - the member's
    // whole checklist is returned, and "submitted" is simply the response's own Status__c.
    @AuraEnabled
    public static ResponseWrapper getGrantTeamResponseItems(Id proposalId) {
        try {
            Proposal__c proposal = RMProposalStageService.getRMProposal(proposalId);

            List<Grants_Team_Response__c> responses = [
                SELECT Id, Status__c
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
            return new ResponseWrapper(responses[0].Id, items, isSubmitted);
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

            update new Grants_Team_Response__c(Id = response.Id, Status__c = 'Submitted');

            RMProposalStageService.decideEligibility(proposalId);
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

    // Manual "Reject" - this member's vote is recorded as Not Eligible (reason kept on the response)
    // and then counted with the other members' submissions by decideEligibility.
    @AuraEnabled
    public static void rejectGrantsTeamResponse(Id responseId, Id proposalId, String reasonForRejection) {
        try {
            if (String.isBlank(reasonForRejection)) {
                throw new AuraHandledException('Reason for Rejection is required.');
            }
            Grants_Team_Response__c response = getOwnOpenResponse(responseId, proposalId);

            update new Grants_Team_Response__c(
                Id = response.Id,
                Status__c = 'Submitted',
                Reason_for_Rejection_Prelim__c = reasonForRejection
            );

            RMProposalStageService.decideEligibility(proposalId);
        } catch (DmlException e) {
            throw new AuraHandledException('Error rejecting application: ' + e.getDmlMessage(0));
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

        public ResponseWrapper(Id responseId, List<Grants_Team_Response_Item__c> items, Boolean isSubmitted) {
            this.responseId = responseId;
            this.items = items;
            this.isSubmitted = isSubmitted;
        }
    }
}