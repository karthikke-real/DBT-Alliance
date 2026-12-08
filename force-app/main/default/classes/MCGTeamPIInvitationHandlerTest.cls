@IsTest
private class MCGTeamPIInvitationHandlerTest {
    private static Applicant_Proposal_Association__c member(String role, Boolean notify, Decimal count) {
        return new Applicant_Proposal_Association__c(
            PI_Role__c = role, Type__c = 'Applicant', Notify_through_Email__c = notify,
            Re_Notify_Count__c = count,
            Contact__c = '003000000000001', Proposal__c = Proposal__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001'
        );
    }

    @IsTest static void initialInvitationAndExplicitReminderQualify() {
        Applicant_Proposal_Association__c current = member('Team PI', true, 0);
        System.assert(MCGTeamPIInvitationHandler.shouldQueue(current, null));
        System.assert(MCGTeamPIInvitationHandler.shouldQueue(current, member('Team PI', false, 0)));
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(current, member('Team PI', true, null)));
        current.Re_Notify_Count__c = 1;
        System.assert(MCGTeamPIInvitationHandler.shouldQueue(current, member('Team PI', true, 0)));
    }

    @IsTest static void excludedRecipientsAndOrdinaryEditsDoNotQualify() {
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(member('Team Lead PI', true, 0), null));
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(member(null, true, 0), null));
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(member('Team PI', false, 0), null));
        Applicant_Proposal_Association__c nominee = member('Team PI', true, 0);
        nominee.Type__c = 'Nominee';
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(nominee, null));
        Applicant_Proposal_Association__c missingContact = member('Team PI', true, 0);
        missingContact.Contact__c = null;
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(missingContact, null));
        Applicant_Proposal_Association__c missingProposal = member('Team PI', true, 0);
        missingProposal.Proposal__c = null;
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(missingProposal, null));
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(member('Team PI', true, 1), member('Team PI', true, 2)));
    }

    @IsTest static void coInvestigatorQualifiesForInvitation() {
        System.assert(MCGTeamPIInvitationHandler.shouldQueue(member('Co-Investigator', true, 0), null));
        System.assert(!MCGTeamPIInvitationHandler.shouldQueue(member('Co-Investigator', false, 0), null));
    }

    @IsTest static void noEligibleRowsDoNotEnqueue() {
        Integer beforeCount = Limits.getQueueableJobs();
        MCGTeamPIInvitationHandler.sendTeamPIInvitationEmails(
            new List<Applicant_Proposal_Association__c>{member('Team Lead PI', true, 0)}, null
        );
        System.assertEquals(beforeCount, Limits.getQueueableJobs());
    }
}