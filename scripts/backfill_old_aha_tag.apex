// Backfill Applicant_Host_Association__c.Old_AhaId__c on the AHAs created for Host Institution Transfer requests.
// Same rule as SaveServiceRequestHostParticipantAPI: the old AHA of a proposal is its AHA with Status__c = 'Active' and
// Added_at_Service_Request__c = false (the latest if there are several); every AHA of that proposal with
// Added_at_Service_Request__c = true and no Old_AhaId__c yet is tagged with it. An existing tag is never overwritten.
//
// Run:  sf apex run -o <org> -f scripts/backfill_old_aha_tag.apex
// Set DRY_RUN = false to save.
Boolean DRY_RUN = true;

Set<Id> proposalIds = new Set<Id>();
for (Service_Request__c sr : [
    SELECT Active_Grant__c FROM Service_Request__c
    WHERE Request_Type__c = 'Host Institution Transfer (HIT)' AND Active_Grant__c != null
]) {
    proposalIds.add(sr.Active_Grant__c);
}

// latest old AHA per proposal
Map<Id, Applicant_Host_Association__c> oldByProposal = new Map<Id, Applicant_Host_Association__c>();
for (Applicant_Host_Association__c aha : [
    SELECT Id, Name, Proposal__c, Host__r.Name
    FROM Applicant_Host_Association__c
    WHERE Proposal__c IN :proposalIds AND Status__c = 'Active' AND Added_at_Service_Request__c = false
    ORDER BY CreatedDate ASC
]) {
    oldByProposal.put(aha.Proposal__c, aha);   // ascending, so the latest one wins
}

List<Applicant_Host_Association__c> toUpdate = new List<Applicant_Host_Association__c>();
Integer noOld = 0;
for (Applicant_Host_Association__c aha : [
    SELECT Id, Name, Proposal__c, Proposal__r.Proposal_Id__c, Host__r.Name
    FROM Applicant_Host_Association__c
    WHERE Proposal__c IN :proposalIds AND Added_at_Service_Request__c = true AND Old_AhaId__c = null
    ORDER BY Proposal__c, CreatedDate
]) {
    Applicant_Host_Association__c old = oldByProposal.get(aha.Proposal__c);
    if (old == null) {
        noOld++;
        System.debug('SKIP  ' + aha.Name + ' (' + aha.Proposal__r.Proposal_Id__c + '): the proposal has no Active old AHA');
        continue;
    }
    System.debug('TAG   ' + aha.Name + ' [' + aha.Host__r.Name + '] (' + aha.Proposal__r.Proposal_Id__c + ')  <-  old ' + old.Name + ' [' + old.Host__r.Name + ']');
    toUpdate.add(new Applicant_Host_Association__c(Id = aha.Id, Old_AhaId__c = old.Id));
}

System.debug('Proposals with a Host Institution Transfer request: ' + proposalIds.size());
System.debug('New AHAs to tag: ' + toUpdate.size() + ', skipped (no old AHA): ' + noOld);
if (DRY_RUN) {
    System.debug('DRY RUN: nothing saved.');
} else if (!toUpdate.isEmpty()) {
    update toUpdate;
    System.debug('SAVED ' + toUpdate.size() + ' AHA(s).');
}
