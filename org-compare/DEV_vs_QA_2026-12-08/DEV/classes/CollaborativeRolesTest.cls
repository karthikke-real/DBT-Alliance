@IsTest
private class CollaborativeRolesTest {
    @IsTest
    static void coInvestigatorIsTreatedAsTeamPI() {
        System.assert(CollaborativeRoles.isMember('Team PI'));
        System.assert(CollaborativeRoles.isMember('Co-Investigator'));
        System.assert(!CollaborativeRoles.isMember('Team Lead PI'));
        System.assert(!CollaborativeRoles.isMember(null));
        System.assert(CollaborativeRoles.isInvestigator('Team Lead PI'));
        System.assert(CollaborativeRoles.isInvestigator('Co-Investigator'));
        System.assert(!CollaborativeRoles.isInvestigator('Sponsor'));
        System.assert(!CollaborativeRoles.isInvestigator(null));
        System.assertEquals('Team PI', CollaborativeRoles.normalize('Co-Investigator'));
        System.assertEquals('Team PI', CollaborativeRoles.normalize('Team PI'));
        System.assertEquals('Team Lead PI', CollaborativeRoles.normalize('Team Lead PI'));
        System.assertEquals('All PIs', CollaborativeRoles.normalize('All PIs'));
    }
}