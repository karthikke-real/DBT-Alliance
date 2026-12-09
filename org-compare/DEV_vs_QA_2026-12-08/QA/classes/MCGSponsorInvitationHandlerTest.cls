@IsTest
private class MCGSponsorInvitationHandlerTest {
    private static Proposal_Participant_Association__c sponsor(Boolean notify, Decimal count) {
        return new Proposal_Participant_Association__c(
            Roles__c = 'Sponsor', Participant__c = '003000000000001',
            Proposal__c = Proposal__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001',
            Notify_through_Email__c = notify, Re_Notify_Count__c = count
        );
    }
    @IsTest static void initialAndReminderRequestsQualify() {
        System.assert(MCGSponsorInvitationHandler.shouldQueue(sponsor(true, 0), null));
        System.assert(MCGSponsorInvitationHandler.shouldQueue(sponsor(true, 0), sponsor(false, 0)));
        System.assert(MCGSponsorInvitationHandler.shouldQueue(sponsor(true, 1), sponsor(true, 0)));
    }
    @IsTest static void ordinaryEditsAndOtherRecipientsDoNotQualify() {
        System.assert(!MCGSponsorInvitationHandler.shouldQueue(sponsor(false, 0), null));
        System.assert(!MCGSponsorInvitationHandler.shouldQueue(sponsor(true, 0), sponsor(true, null)));
        System.assert(!MCGSponsorInvitationHandler.shouldQueue(sponsor(true, 1), sponsor(true, 2)));
        Proposal_Participant_Association__c other = sponsor(true, 0);
        other.Roles__c = 'Supervisor';
        System.assert(!MCGSponsorInvitationHandler.shouldQueue(other, null));
        other = sponsor(true, 0);
        other.Participant__c = null;
        System.assert(!MCGSponsorInvitationHandler.shouldQueue(other, null));
    }
    @IsTest static void allThreeSchemesAreExcludedFromGenericSending() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        List<Proposal__c> proposals = new List<Proposal__c>();
        for (String scheme : new List<String>{
            'Multi_institutional_Collaborative_Grants_MCG',
            'Catalytic_Collaborative_Grants_CCG',
            'Career_Development_Grants_CDG',
            'Early_Career_Fellowship_Basic_ECF'
        }) {
            proposals.add(new Proposal__c(
                RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId(),
                Proposal_Status__c = 'Draft', Application_Stages__c = 'Full', Yearly_Scheme__c = year.Id
            ));
        }
        insert proposals;
        List<Proposal_Participant_Association__c> rows = new List<Proposal_Participant_Association__c>();
        for (Proposal__c proposal : proposals) rows.add(new Proposal_Participant_Association__c(Proposal__c = proposal.Id, Roles__c = 'Sponsor'));
        Proposal_Participant_Association__c otherRole = new Proposal_Participant_Association__c(Proposal__c = proposals[0].Id, Roles__c = 'Supervisor');
        rows.add(otherRole);
        List<Proposal_Participant_Association__c> filtered = MCGSponsorInvitationHandler.excludingManagedSponsors(rows);
        System.assertEquals(2, filtered.size());
        System.assertEquals(proposals[3].Id, filtered[0].Proposal__c, 'Other schemes retain their existing sending path.');
        System.assertEquals('Supervisor', filtered[1].Roles__c, 'Other roles remain untouched.');
    }
}