trigger CollaborativeCollaborationParticipantTrigger on Additional_Partcipant__c (after insert,after update,after delete,after undelete) {
    Set<Id> ids=new Set<Id>();
    if(Trigger.isInsert || Trigger.isUpdate || Trigger.isUndelete)for(Additional_Partcipant__c row:Trigger.new)if(row.Roles__c=='Collaborator' && row.Proposal__c!=null)ids.add(row.Proposal__c);
    if(Trigger.isUpdate || Trigger.isDelete)for(Additional_Partcipant__c row:Trigger.old)if(row.Roles__c=='Collaborator' && row.Proposal__c!=null)ids.add(row.Proposal__c);
    CollaborativeCollaborationRules.refresh(ids);
}