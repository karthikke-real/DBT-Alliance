trigger CollaborativeTeamCompositionSubmission on Proposal__c (before update) {
    Set<Id> ids = new Set<Id>();
    for(Proposal__c row : Trigger.new) {
        Proposal__c old = Trigger.oldMap.get(row.Id);
        if((row.Proposal_Status__c == 'Submitted' && old.Proposal_Status__c != 'Submitted') || (row.Peer_Application_Stage__c == 'Final Submit' && old.Peer_Application_Stage__c != 'Final Submit')) ids.add(row.Id);
    }
    if(!ids.isEmpty()) {
        Map<Id,String> issues = CollaborativeTeamComposition.submissionIssues(ids);
        for(Proposal__c row : Trigger.new) if(issues.containsKey(row.Id)) row.addError(issues.get(row.Id));
    }
}