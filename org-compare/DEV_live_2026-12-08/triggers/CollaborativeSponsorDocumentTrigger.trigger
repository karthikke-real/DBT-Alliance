trigger CollaborativeSponsorDocumentTrigger on Proposal_Participant_Association__c (after insert, after update, after delete, after undelete) {
    Set<Id> proposals = new Set<Id>();
    if (Trigger.new != null) for (Proposal_Participant_Association__c row : Trigger.new) if (row.Roles__c == 'Sponsor' && row.Proposal__c != null) proposals.add(row.Proposal__c);
    if (Trigger.old != null) for (Proposal_Participant_Association__c row : Trigger.old) if (row.Roles__c == 'Sponsor' && row.Proposal__c != null) proposals.add(row.Proposal__c);
    CollaborativeSponsorRules.refresh(proposals);
    if (Trigger.isAfter && (Trigger.isInsert || Trigger.isUpdate)) CollaborativeSponsorDocumentNotifier.createNotifications(Trigger.new, Trigger.oldMap);
}