trigger CollaborativeCollaborationDocumentTrigger on User_Documents__c (after insert,after update,after delete,after undelete) {
    Set<Id> participants=new Set<Id>();
    if(Trigger.isInsert || Trigger.isUpdate || Trigger.isUndelete)for(User_Documents__c row:Trigger.new)if(row.Additional_Partcipant__c!=null)participants.add(row.Additional_Partcipant__c);
    if(Trigger.isUpdate || Trigger.isDelete)for(User_Documents__c row:Trigger.old)if(row.Additional_Partcipant__c!=null)participants.add(row.Additional_Partcipant__c);
    Set<Id> proposals=new Set<Id>();
    if(!participants.isEmpty())for(Additional_Partcipant__c row:[SELECT Proposal__c FROM Additional_Partcipant__c WHERE Id IN :participants AND Roles__c='Collaborator'])if(row.Proposal__c!=null)proposals.add(row.Proposal__c);
    CollaborativeCollaborationRules.refresh(proposals);
}