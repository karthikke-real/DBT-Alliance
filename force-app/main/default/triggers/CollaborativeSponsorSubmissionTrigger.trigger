trigger CollaborativeSponsorSubmissionTrigger on Proposal__c (before update) {
    Set<Id> ids = new Set<Id>();
    for (Proposal__c row : Trigger.new) if ((row.Proposal_Status__c == 'Submitted' && Trigger.oldMap.get(row.Id).Proposal_Status__c != 'Submitted') || (row.Peer_Application_Stage__c == 'Final Submit' && Trigger.oldMap.get(row.Id).Peer_Application_Stage__c != 'Final Submit')) ids.add(row.Id);
    Map<Id,CollaborativeSponsorRules.State> states = CollaborativeSponsorRules.evaluate(ids);
    for (Proposal__c row : Trigger.new) if (states.containsKey(row.Id) && !states.get(row.Id).complete) row.addError(String.join(states.get(row.Id).issues,' '));
}