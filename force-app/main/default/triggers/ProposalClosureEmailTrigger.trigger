// Applicant email when a proposal is moved to Closure. See ProposalClosureEmailNotifier.
trigger ProposalClosureEmailTrigger on Proposal__c (after insert, after update) {
    ProposalClosureEmailNotifier.handle(Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
}