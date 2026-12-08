// Clone of the Collaborative-Grants-specific pieces of ProposalTriggerHandler, kept as its own
// class per instruction so fellowship-scheme automation (ProposalTriggerHandler itself) is never
// touched beyond the minimal RecordType skip added to advanceToEligibilityCheckOnSubmit.
public with sharing class CollaborativeProposalTriggerHandler {

    // Resolved once via Schema (no SOQL) rather than hardcoded Record Type Ids, which differ
    // per org/sandbox. Exposed so ProposalTriggerHandler.advanceToEligibilityCheckOnSubmit can
    // skip the same 3 Record Types instead of maintaining a second copy of this set.
    public static final Set<Id> COLLABORATIVE_GRANTS_RECORD_TYPE_IDS = resolveCollaborativeGrantsRecordTypeIds();

    private static Set<Id> resolveCollaborativeGrantsRecordTypeIds() {
        Set<String> developerNames = new Set<String>{
            'Career_Development_Grants_CDG',
            'Catalytic_Collaborative_Grants_CCG',
            'Multi_institutional_Collaborative_Grants_MCG'
        };
        Set<Id> recordTypeIds = new Set<Id>();
        Map<String, Schema.RecordTypeInfo> infosByDeveloperName =
            Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName();
        for (String developerName : developerNames) {
            Schema.RecordTypeInfo info = infosByDeveloperName.get(developerName);
            if (info != null) {
                recordTypeIds.add(info.getRecordTypeId());
            }
        }
        return recordTypeIds;
    }

    // Collaborative Grants (CDG/CCG/MCG) has a single Full-equivalent stage - no separate
    // Prelims/Full split like the fellowship schemes - so on submit it goes straight to
    // Peer_Eligibility_Check instead of 'Eligibility Check', with Peer_Application_Stage__c set
    // to 'Final Submit' so the Proposal is immediately visible on collaborativeApplicationsLWC's
    // existing "FA Eligibility" tab (same proposalStatus/peerApplicationStage combination that
    // tab already filters on - see isPeerEligibilityRow in collaborativeApplicationsLWC.js).
    public static void advanceToPeerEligibilityOnSubmit(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldProposalMap) {
        List<Proposal__c> proposalsToUpdate = new List<Proposal__c>();
        for (Proposal__c prop : newProposals) {
            Proposal__c oldProposal = oldProposalMap != null ? oldProposalMap.get(prop.Id) : null;
            if (prop.Proposal_Status__c == 'Submitted' &&
                oldProposal != null &&
                oldProposal.Proposal_Status__c == 'Draft' &&
                COLLABORATIVE_GRANTS_RECORD_TYPE_IDS.contains(prop.RecordTypeId)) {
                proposalsToUpdate.add(new Proposal__c(
                    Id = prop.Id,
                    Proposal_Status__c = 'Peer_Eligibility_Check',
                    Peer_Application_Stage__c = 'Final Submit'
                ));
            }
        }
        if (!proposalsToUpdate.isEmpty()) {
            update proposalsToUpdate;
        }
    }

    public static final String COLLABORATIVE_GRANTS_SCHEME_NAME = 'Collaborative Grants';

    // Ids (from the given proposals) whose Yearly Scheme -> Scheme Item -> Scheme is
    // 'Collaborative Grants'. Used by ProposalTriggerHandler to skip its fellowship-scheme
    // automation for these proposals, and by the methods below to run only for them.
    public static Set<Id> collaborativeGrantsIds(List<Proposal__c> proposals) {
        Set<Id> candidateIds = new Set<Id>();
        if (proposals != null) {
            for (Proposal__c prop : proposals) {
                if (prop != null && prop.Id != null) {
                    candidateIds.add(prop.Id);
                }
            }
        }
        Set<Id> result = new Set<Id>();
        if (candidateIds.isEmpty()) {
            return result;
        }
        for (Proposal__c prop : [
            SELECT Id FROM Proposal__c
            WHERE Id IN :candidateIds
            AND Yearly_Scheme__r.Scheme_Items__r.Scheme__r.Name = :COLLABORATIVE_GRANTS_SCHEME_NAME
        ]) {
            result.add(prop.Id);
        }
        return result;
    }

    // Collaborative Grants version of ProposalTriggerHandler.advanceToPeerReviewOnFullEligible
    // (before update): once Eligible_For_Full__c becomes 'Eligible' (2 Grants Team members marked
    // it eligible, or a manual edit) the proposal goes to 'Committee Review' instead of 'Peer Review'.
    public static void advanceToCommitteeReviewOnFullEligible(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        if (oldMap == null) {
            return;
        }
        List<Proposal__c> candidates = new List<Proposal__c>();
        for (Proposal__c prop : newProposals) {
            Proposal__c oldProp = oldMap.get(prop.Id);
            if (oldProp != null
                && prop.Eligible_For_Full__c == 'Eligible' && oldProp.Eligible_For_Full__c != 'Eligible'
                && prop.Proposal_Status__c != 'Committee Review' && prop.Proposal_Status__c != 'Rejected') {
                candidates.add(prop);
            }
        }
        Set<Id> collaborativeIds = collaborativeGrantsIds(candidates);
        for (Proposal__c prop : candidates) {
            if (collaborativeIds.contains(prop.Id)) {
                prop.Proposal_Status__c = 'Committee Review';
            }
        }
    }

    // Collaborative Grants version of ProposalTriggerHandler.cloneCommitteeMember (after update):
    // creates the Proposal_Committee__c records (Committee members and Chair / Co-chair - Type__c is
    // copied from Committee_Member__c) when the proposal is at 'Committee Review' instead of
    // 'Peer Review'. Existing proposal/member combinations are never duplicated.
    public static void createCommitteeRecordsOnCommitteeReview(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        List<Proposal__c> candidates = new List<Proposal__c>();
        for (Proposal__c prop : newProposals) {
            if (prop.Yearly_Scheme__c != null && prop.Proposal_Status__c == 'Committee Review') {
                candidates.add(prop);
            }
        }
        Set<Id> collaborativeIds = collaborativeGrantsIds(candidates);
        if (collaborativeIds.isEmpty()) {
            return;
        }
        Set<Id> yearlySchemeIds = new Set<Id>();
        for (Proposal__c prop : candidates) {
            if (collaborativeIds.contains(prop.Id)) {
                yearlySchemeIds.add(prop.Yearly_Scheme__c);
            }
        }
        List<Committee_Member__c> committeeMembers = [
            SELECT Id, Yearly_Schemes__c, Type__c FROM Committee_Member__c WHERE Yearly_Schemes__c IN :yearlySchemeIds
        ];
        if (committeeMembers.isEmpty()) {
            return;
        }
        Set<Id> committeeMemberIds = new Set<Id>();
        for (Committee_Member__c member : committeeMembers) {
            committeeMemberIds.add(member.Id);
        }
        Set<String> existingCombinations = new Set<String>();
        for (Proposal_Committee__c existing : [
            SELECT Proposal__c, Committee_Member__c FROM Proposal_Committee__c
            WHERE Proposal__c IN :collaborativeIds AND Committee_Member__c IN :committeeMemberIds
        ]) {
            existingCombinations.add(existing.Proposal__c + '-' + existing.Committee_Member__c);
        }
        List<Proposal_Committee__c> proposalCommittees = new List<Proposal_Committee__c>();
        for (Proposal__c prop : candidates) {
            if (!collaborativeIds.contains(prop.Id)) {
                continue;
            }
            for (Committee_Member__c member : committeeMembers) {
                if (member.Yearly_Schemes__c != prop.Yearly_Scheme__c) {
                    continue;
                }
                String combination = prop.Id + '-' + member.Id;
                if (!existingCombinations.contains(combination)) {
                    proposalCommittees.add(new Proposal_Committee__c(
                        Proposal__c = prop.Id,
                        Committee_Member__c = member.Id,
                        Status__c = 'Assigned',
                        Type__c = member.Type__c,
                        Application_Stages__c = prop.Application_Stages__c
                    ));
                    existingCombinations.add(combination);
                }
            }
        }
        if (!proposalCommittees.isEmpty()) {
            insert proposalCommittees;
        }
    }
}