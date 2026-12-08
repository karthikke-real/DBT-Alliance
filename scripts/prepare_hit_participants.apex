// Puts the Participants (PPA) of every proposal with a Host Institution Transfer request into the state the Accept expects:
//   - PPAs not added at a Service Request whose Contact belongs to the OLD host Account  -> Active
//   - PPAs added at a Service Request whose Contact belongs to the NEW host Account      -> Inactive
// Old host = Old_AhaId__c of the proposal's new AHA (Added_at_Service_Request__c = true); new host = that new AHA's Host.
// Only Status__c of PPAs changes. Every change is printed as  CHANGE <PPA Id> <old> -> <new>  so it can be undone.
//
// Run:  sf apex run -o <org> -f scripts/prepare_hit_participants.apex      (set DRY_RUN = false to save)
Boolean DRY_RUN = true;

Set<Id> proposalIds = new Set<Id>();
for (Service_Request__c sr : [
    SELECT Active_Grant__c FROM Service_Request__c
    WHERE Request_Type__c = 'Host Institution Transfer (HIT)' AND Active_Grant__c != null
]) {
    proposalIds.add(sr.Active_Grant__c);
}

// proposal -> {new host Account, old host Account}
Map<Id, Id> newHostByProposal = new Map<Id, Id>();
Map<Id, Id> oldAhaByProposal = new Map<Id, Id>();
for (Applicant_Host_Association__c aha : [
    SELECT Proposal__c, Host__c, Old_AhaId__c
    FROM Applicant_Host_Association__c
    WHERE Proposal__c IN :proposalIds AND Added_at_Service_Request__c = true AND Old_AhaId__c != null
    ORDER BY CreatedDate ASC
]) {
    newHostByProposal.put(aha.Proposal__c, aha.Host__c);   // ascending, so the latest wins
    oldAhaByProposal.put(aha.Proposal__c, aha.Old_AhaId__c);
}
Map<Id, Applicant_Host_Association__c> oldAhas = new Map<Id, Applicant_Host_Association__c>(
    [SELECT Id, Host__c FROM Applicant_Host_Association__c WHERE Id IN :oldAhaByProposal.values()]
);

List<Proposal_Participant_Association__c> toUpdate = new List<Proposal_Participant_Association__c>();
for (Proposal_Participant_Association__c ppa : [
    SELECT Id, Proposal__c, Proposal__r.Proposal_Id__c, Status__c, Added_at_Service_Request__c, Roles__c,
           Participant__r.Name, Participant__r.AccountId, Participant__r.Account.Name
    FROM Proposal_Participant_Association__c
    WHERE Proposal__c IN :proposalIds AND Participant__c != null
    ORDER BY Proposal__c, CreatedDate
]) {
    Id newHost = newHostByProposal.get(ppa.Proposal__c);
    Applicant_Host_Association__c oldAha = oldAhas.get(oldAhaByProposal.get(ppa.Proposal__c));
    Id oldHost = oldAha == null ? null : oldAha.Host__c;
    Id account = ppa.Participant__r.AccountId;
    String wanted;
    if (ppa.Added_at_Service_Request__c != true && account != null && account == oldHost) {
        wanted = 'Active';
    } else if (ppa.Added_at_Service_Request__c == true && account != null && account == newHost) {
        wanted = 'Inactive';
    }
    if (wanted != null && ppa.Status__c != wanted) {
        System.debug('CHANGE ' + ppa.Id + ' ' + ppa.Status__c + ' -> ' + wanted + '   ' + ppa.Proposal__r.Proposal_Id__c + ' ' + ppa.Roles__c + ' '
            + ppa.Participant__r.Name + ' [' + ppa.Participant__r.Account.Name + '] added=' + ppa.Added_at_Service_Request__c);
        toUpdate.add(new Proposal_Participant_Association__c(Id = ppa.Id, Status__c = wanted));
    }
}
System.debug('PPAs to change: ' + toUpdate.size());
if (DRY_RUN) {
    System.debug('DRY RUN: nothing saved.');
} else if (!toUpdate.isEmpty()) {
    update toUpdate;
    System.debug('SAVED ' + toUpdate.size() + ' PPA(s).');
}
