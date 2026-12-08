/**
 * Shared stage logic for the RM Schemes Applications flow (RM Fellowships [RMF], RM Grants [RMG],
 * RM Travel Bursaries [RMTB]).
 *
 * The existing Proposal/Grants Team Response triggers are NOT record-type aware and drive
 * Proposal_Status__c off Eligible_For_Prelim__c / Eligible_For_Full__c (which lead into the
 * reviewer-only 'Prelim Review' / 'Peer Review' statuses). RM has no reviewer stages, so none of
 * the RM Apex ever writes those fields - every RM status change is made here, explicitly.
 * Eligibility Check has no automatic outcome: once all Grants Team members have submitted, one of them
 * manually chooses Reject or Move to Committee Review (RMGrantTeamResponseItemsController).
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
    public static final String STATUS_COMMITTEE_REVIEW = 'Committee Review';
    public static final String STATUS_CHAIR_CO_CHAIR = 'Chair/Co-Chair';
    public static final String STATUS_COMMITTEE_SHORTLISTING = 'Committee Shortlisting';
    public static final String STATUS_REJECTED = 'Rejected';

    // Stages that move forward with a plain "Move to <next>" action. Eligibility Check (manual Reject / Move to Committee Review by a Grants Team member),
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
        cloneCommitteeMembers(new Set<Id>{ proposalId });
    }

    // Bulk version: ONE insert for every proposal, so the Proposal_Committee trigger fires once and
    // the committee assignment email goes out once per member (listing all their proposals) rather
    // than once per proposal.
    public static void cloneCommitteeMembers(Set<Id> proposalIds) {
        List<Proposal__c> proposals = [
            SELECT Id, Yearly_Scheme__c FROM Proposal__c
            WHERE Id IN :proposalIds AND Yearly_Scheme__c != null
        ];
        if (proposals.isEmpty()) {
            return;
        }
        Set<Id> schemeIds = new Set<Id>();
        for (Proposal__c p : proposals) {
            schemeIds.add(p.Yearly_Scheme__c);
        }
        Map<Id, List<Committee_Member__c>> membersByScheme = new Map<Id, List<Committee_Member__c>>();
        for (Committee_Member__c member : [
            SELECT Id, Type__c, Yearly_Schemes__c
            FROM Committee_Member__c
            WHERE Yearly_Schemes__c IN :schemeIds
        ]) {
            if (!membersByScheme.containsKey(member.Yearly_Schemes__c)) {
                membersByScheme.put(member.Yearly_Schemes__c, new List<Committee_Member__c>());
            }
            membersByScheme.get(member.Yearly_Schemes__c).add(member);
        }
        if (membersByScheme.isEmpty()) {
            return;
        }
        Set<String> alreadyOnProposal = new Set<String>();
        for (Proposal_Committee__c existing : [
            SELECT Proposal__c, Committee_Member__c
            FROM Proposal_Committee__c
            WHERE Proposal__c IN :proposalIds
        ]) {
            alreadyOnProposal.add(existing.Proposal__c + '|' + existing.Committee_Member__c);
        }
        List<Proposal_Committee__c> toInsert = new List<Proposal_Committee__c>();
        for (Proposal__c p : proposals) {
            for (Committee_Member__c member : membersByScheme.get(p.Yearly_Scheme__c) == null
                    ? new List<Committee_Member__c>() : membersByScheme.get(p.Yearly_Scheme__c)) {
                if (!alreadyOnProposal.contains(p.Id + '|' + member.Id)) {
                    toInsert.add(new Proposal_Committee__c(
                        Proposal__c = p.Id,
                        Committee_Member__c = member.Id,
                        Status__c = 'Assigned',
                        Type__c = member.Type__c
                    ));
                }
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
}