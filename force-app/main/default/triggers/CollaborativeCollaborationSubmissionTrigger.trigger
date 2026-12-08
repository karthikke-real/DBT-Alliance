trigger CollaborativeCollaborationSubmissionTrigger on Proposal__c (before update,after update) {
    Set<Id> ids=new Set<Id>();
    if(Trigger.isBefore){
        for(Proposal__c row:Trigger.new)if((row.Proposal_Status__c=='Submitted' && Trigger.oldMap.get(row.Id).Proposal_Status__c!='Submitted') || (row.Peer_Application_Stage__c=='Final Submit' && Trigger.oldMap.get(row.Id).Peer_Application_Stage__c!='Final Submit'))ids.add(row.Id);
        Map<Id,CollaborativeCollaborationRules.State> states=CollaborativeCollaborationRules.evaluate(ids);
        for(Proposal__c row:Trigger.new)if(states.containsKey(row.Id) && !states.get(row.Id).complete)row.addError(String.join(states.get(row.Id).issues,' '));
    }else{
        for(Proposal__c row:Trigger.new)if(row.Scientific_Medical_Academic_colleagues__c!=Trigger.oldMap.get(row.Id).Scientific_Medical_Academic_colleagues__c)ids.add(row.Id);
        CollaborativeCollaborationRules.refresh(ids);
    }
}