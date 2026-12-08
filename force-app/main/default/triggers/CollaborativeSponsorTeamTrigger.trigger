trigger CollaborativeSponsorTeamTrigger on Applicant_Proposal_Association__c (after insert, after update, after delete, after undelete) {
    Set<Id> proposals = new Set<Id>();
    if (Trigger.new != null) for (Applicant_Proposal_Association__c row : Trigger.new) if (row.Proposal__c != null) proposals.add(row.Proposal__c);
    if (Trigger.old != null) for (Applicant_Proposal_Association__c row : Trigger.old) if (row.Proposal__c != null) proposals.add(row.Proposal__c);
    CollaborativeSponsorRules.refresh(proposals);
}