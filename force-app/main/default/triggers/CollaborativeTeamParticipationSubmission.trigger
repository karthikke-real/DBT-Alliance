trigger CollaborativeTeamParticipationSubmission on Proposal__c (before update) {
    Set<Id> proposals=new Set<Id>();
    for(Proposal__c row:Trigger.new) {
        Proposal__c old=Trigger.oldMap.get(row.Id);
        if((row.Proposal_Status__c=='Submitted' && old.Proposal_Status__c!='Submitted') || (row.Peer_Application_Stage__c=='Final Submit' && old.Peer_Application_Stage__c!='Final Submit')) proposals.add(row.Id);
    }
    if(!proposals.isEmpty()) {
        Set<Id> blocked=CollaborativeTeamParticipation.pendingProposals(proposals);
        for(Proposal__c row:Trigger.new) if(blocked.contains(row.Id)) row.addError('Every Team PI or Co-Investigator must confirm interest and pass eligibility before submission. Review Research Team and remove or replace declined or ineligible investigators.');
    }
}