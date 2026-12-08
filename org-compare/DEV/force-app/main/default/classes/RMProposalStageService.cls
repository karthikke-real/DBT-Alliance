/**
 * Shared stage logic for the RM Schemes Applications flow (RM Fellowships [RMF], RM Grants [RMG],
 * RM Travel Bursaries [RMTB]).
 *
 * The existing Proposal/Grants Team Response triggers are NOT record-type aware and drive
 * Proposal_Status__c off Eligible_For_Prelim__c / Eligible_For_Full__c (which lead into the
 * reviewer-only 'Prelim Review' / 'Peer Review' statuses). RM has no reviewer stages, so none of
 * the RM Apex ever writes those fields - every RM status change is made here, explicitly.
 */
public with sharing class RMProposalStageService {

    public static final Set<String> RM_RECORD_TYPES = new Set<String>{
        'RM_Fellowships_RMF',
        'RM_Grants_RMG',
        'RM_Travel_Bursaries_RMTB'
    };

    // Scheme_Items__c (Sub-Scheme) names, same names ProposalDetailsAPI maps to the RM record types.
    public static final Set<String> RM_SCHEME_ITEM_NAMES = new Set<String>{
        'RM Fellowships [RMF]',
        'RM Grants [RMG]',
        'RM Travel Bursaries [RMTB]'
    };

    public static final String STATUS_ELIGIBILITY_CHECK = 'Eligibility Check';
    // The checklist question whose answer decides a member's verdict (matches Question__c on the item).
    private static final String RECOMMENDATION_QUESTION = 'Your recommendation';
    private static final String RECOMMENDATION_ELIGIBLE_VALUE = 'Eligible';
    public static final String STATUS_COMMITTEE_REVIEW = 'Committee Review';
    public static final String STATUS_CHAIR_CO_CHAIR = 'Chair/Co-Chair';
    public static final String STATUS_COMMITTEE_SHORTLISTING = 'Committee Shortlisting';
    public static final String STATUS_REJECTED = 'Rejected';

    // Stages that move forward with a plain "Move to <next>" action. Eligibility Check (consensus),
    // Committee Review and Chair/Co-Chair have their own decision screens instead.
    private static final Map<String, String> MANUAL_NEXT_STAGE = new Map<String, String>{
        'Committee Shortlisting' => 'Final Decision',
        'Final Decision' => 'Award',
        'Award' => 'Finance',
        'Finance' => 'Monitor',
        'Monitor' => 'Closure'
    };

    // Statuses from which a proposal can still be rejected.
    private static final Set<String> REJECTABLE_STATUSES = new Set<String>{
        'Committee Review',
        'Chair/Co-Chair',
        'Committee Shortlisting',
        'Final Decision'
    };

    private static final Integer DEFAULT_REQUIRED_RESPONSES = 2;

    public static Proposal__c getRMProposal(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }
        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Status__c, Yearly_Scheme__c,
                   Yearly_Scheme__r.Prelim_Grants_Responses_Required__c
            FROM Proposal__c
            WHERE Id = :proposalId
            AND RecordType.DeveloperName IN :RM_RECORD_TYPES
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            throw new AuraHandledException('RM proposal not found or access denied.');
        }
        return proposals[0];
    }

    public static void advance(Id proposalId, String expectedStatus) {
        Proposal__c proposal = getRMProposal(proposalId);
        if (proposal.Proposal_Status__c != expectedStatus) {
            throw new AuraHandledException(
                'This proposal is now at "' + proposal.Proposal_Status__c + '" - please refresh and try again.'
            );
        }
        String nextStage = MANUAL_NEXT_STAGE.get(proposal.Proposal_Status__c);
        if (nextStage == null) {
            throw new AuraHandledException('No manual stage move is available from "' + proposal.Proposal_Status__c + '".');
        }
        setStatus(proposal.Id, nextStage, null);
    }

    public static void reject(Id proposalId, String expectedStatus, String reason) {
        if (String.isBlank(reason)) {
            throw new AuraHandledException('Reason for Rejection is required.');
        }
        Proposal__c proposal = getRMProposal(proposalId);
        if (proposal.Proposal_Status__c != expectedStatus) {
            throw new AuraHandledException(
                'This proposal is now at "' + proposal.Proposal_Status__c + '" - please refresh and try again.'
            );
        }
        if (!REJECTABLE_STATUSES.contains(proposal.Proposal_Status__c)) {
            throw new AuraHandledException('A proposal at "' + proposal.Proposal_Status__c + '" cannot be rejected.');
        }
        setStatus(proposal.Id, STATUS_REJECTED, reason);
    }

    // Copies every Committee_Member__c of the proposal's Yearly Scheme onto the proposal as a
    // Proposal_Committee__c (status Assigned, Type from the member) - the RM equivalent of
    // ProposalTriggerHandler.cloneCommitteeMember, which only fires at 'Peer Review' (a status RM never
    // reaches) and is left untouched. Members already on the proposal are skipped, so it is safe to
    // call more than once.
    public static void cloneCommitteeMembers(Id proposalId) {
        List<Proposal__c> proposals = [SELECT Id, Yearly_Scheme__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
        if (proposals.isEmpty() || proposals[0].Yearly_Scheme__c == null) {
            return;
        }
        List<Committee_Member__c> members = [
            SELECT Id, Type__c
            FROM Committee_Member__c
            WHERE Yearly_Schemes__c = :proposals[0].Yearly_Scheme__c
        ];
        if (members.isEmpty()) {
            return;
        }
        Set<Id> alreadyOnProposal = new Set<Id>();
        for (Proposal_Committee__c existing : [
            SELECT Committee_Member__c
            FROM Proposal_Committee__c
            WHERE Proposal__c = :proposalId
        ]) {
            alreadyOnProposal.add(existing.Committee_Member__c);
        }
        List<Proposal_Committee__c> toInsert = new List<Proposal_Committee__c>();
        for (Committee_Member__c member : members) {
            if (!alreadyOnProposal.contains(member.Id)) {
                toInsert.add(new Proposal_Committee__c(
                    Proposal__c = proposalId,
                    Committee_Member__c = member.Id,
                    Status__c = 'Assigned',
                    Type__c = member.Type__c
                ));
            }
        }
        if (toInsert.isEmpty()) {
            return;
        }
        try {
            insert toInsert;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to add the committee members: ' + e.getDmlMessage(0));
        }
    }

    public static void setStatus(Id proposalId, String newStatus, String reasonForRejection) {
        // Cloned BEFORE the status change on purpose: the existing Proposal trigger emails every
        // Proposal_Committee__c member present at the moment the status becomes Committee Review.
        if (newStatus == STATUS_COMMITTEE_REVIEW) {
            cloneCommitteeMembers(proposalId);
        }
        Proposal__c toUpdate = new Proposal__c(Id = proposalId, Proposal_Status__c = newStatus);
        if (newStatus == STATUS_REJECTED) {
            toUpdate.Reason_for_Rejection__c = reasonForRejection;
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to update proposal status: ' + e.getDmlMessage(0));
        }
    }

    /**
     * Eligibility consensus - same "first N submitted responses decide" rule the standard flow uses,
     * but with no Prelims/Full stage and no reviewer hand-off: once N Grants Team members have
     * submitted, all N Eligible -> Committee Review, otherwise -> Rejected.
     * A member's verdict is "Not Eligible" when their "Your recommendation" answer is anything other
     * than "Eligible", or when they used Reject (which stores their reason in
     * Reason_for_Rejection_Prelim__c). Checklists with no "Your recommendation" question (the older
     * Yes/No checklists) keep the previous rule: any Boolean answer of "No".
     */
    public static void decideEligibility(Id proposalId) {
        Proposal__c proposal = getRMProposal(proposalId);
        if (proposal.Proposal_Status__c != STATUS_ELIGIBILITY_CHECK) {
            return;
        }

        Decimal configured = proposal.Yearly_Scheme__r != null
            ? proposal.Yearly_Scheme__r.Prelim_Grants_Responses_Required__c
            : null;
        Integer required = configured != null ? Integer.valueOf(configured) : DEFAULT_REQUIRED_RESPONSES;

        List<Grants_Team_Response__c> submitted = [
            SELECT Id, Reason_for_Rejection_Prelim__c
            FROM Grants_Team_Response__c
            WHERE Proposal__c = :proposalId
            AND Status__c = 'Submitted'
            ORDER BY LastModifiedDate ASC, Id ASC
        ];
        if (submitted.size() < required) {
            return;
        }

        List<Grants_Team_Response__c> deciding = new List<Grants_Team_Response__c>();
        for (Integer i = 0; i < required; i++) {
            deciding.add(submitted[i]);
        }
        Set<Id> decidingIds = new Map<Id, Grants_Team_Response__c>(deciding).keySet();

        Set<Id> notEligibleIds = new Set<Id>();
        Set<Id> hasRecommendationIds = new Set<Id>();
        for (Grants_Team_Response_Item__c item : [
            SELECT Grants_Team_Response__c, Question__c, Type__c, Answer__c
            FROM Grants_Team_Response_Item__c
            WHERE Grants_Team_Response__c IN :decidingIds
        ]) {
            if (RECOMMENDATION_QUESTION.equalsIgnoreCase(item.Question__c)) {
                hasRecommendationIds.add(item.Grants_Team_Response__c);
                if (!RECOMMENDATION_ELIGIBLE_VALUE.equalsIgnoreCase(item.Answer__c)) {
                    notEligibleIds.add(item.Grants_Team_Response__c);
                }
            }
        }
        // Older checklists have no recommendation question - fall back to "any Boolean answered No".
        for (Grants_Team_Response_Item__c item : [
            SELECT Grants_Team_Response__c
            FROM Grants_Team_Response_Item__c
            WHERE Grants_Team_Response__c IN :decidingIds
            AND Grants_Team_Response__c NOT IN :hasRecommendationIds
            AND Type__c = 'Boolean'
            AND Answer__c = 'No'
        ]) {
            notEligibleIds.add(item.Grants_Team_Response__c);
        }

        String rejectionReason;
        for (Grants_Team_Response__c resp : deciding) {
            if (String.isNotBlank(resp.Reason_for_Rejection_Prelim__c)) {
                notEligibleIds.add(resp.Id);
                if (rejectionReason == null) {
                    rejectionReason = resp.Reason_for_Rejection_Prelim__c;
                }
            }
        }

        if (notEligibleIds.isEmpty()) {
            setStatus(proposalId, STATUS_COMMITTEE_REVIEW, null);
        } else {
            setStatus(
                proposalId,
                STATUS_REJECTED,
                rejectionReason != null ? rejectionReason : 'Rejected based on Grants Team eligibility check.'
            );
        }
    }
}