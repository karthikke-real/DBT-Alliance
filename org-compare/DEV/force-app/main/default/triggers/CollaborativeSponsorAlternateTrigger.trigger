trigger CollaborativeSponsorAlternateTrigger on Additional_Partcipant__c (after insert, after update, after delete, after undelete) {
    Set<Id> proposals = new Set<Id>();
    if (Trigger.new != null) for (Additional_Partcipant__c row : Trigger.new) if (row.Roles__c == 'Alternate PI' && row.Proposal__c != null) proposals.add(row.Proposal__c);
    if (Trigger.old != null) for (Additional_Partcipant__c row : Trigger.old) if (row.Roles__c == 'Alternate PI' && row.Proposal__c != null) proposals.add(row.Proposal__c);
    CollaborativeSponsorRules.refresh(proposals);
}