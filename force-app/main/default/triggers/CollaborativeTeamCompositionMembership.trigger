trigger CollaborativeTeamCompositionMembership on Applicant_Proposal_Association__c (before insert, before update) {
    CollaborativeTeamComposition.validateMembership(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
}