@IsTest
private class AssignGrantsMembersForYearlySchemeTest {

    @TestSetup
    static void setupUsers() {
        List<UserRole> grantRoles = [SELECT Id FROM UserRole WHERE Name LIKE '%Grant%' LIMIT 1];
        UserRole grantRole;
        if (grantRoles.isEmpty()) {
            grantRole = new UserRole(
                Name = 'Grant Test Role',
                DeveloperName = 'Grant_Test_Role'
            );
            insert grantRole;
        } else {
            grantRole = grantRoles[0];
        }

        Id profileId = UserInfo.getProfileId();
        String unique = String.valueOf(Datetime.now().getTime());
        insert new List<User>{
            new User(
                LastName = 'GrantCoverageManager',
                Alias = 'grcov',
                Email = 'grant.coverage.' + unique + '@example.invalid',
                Username = 'grant.coverage.' + unique + '@example.invalid',
                TimeZoneSidKey = 'America/Los_Angeles',
                LocaleSidKey = 'en_US',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US',
                ProfileId = profileId,
                UserRoleId = grantRole.Id
            ),
            new User(
                LastName = 'NoGrantCoverageUser',
                Alias = 'ngcov',
                Email = 'nongrant.coverage.' + unique + '@example.invalid',
                Username = 'nongrant.coverage.' + unique + '@example.invalid',
                TimeZoneSidKey = 'America/Los_Angeles',
                LocaleSidKey = 'en_US',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US',
                ProfileId = profileId
            )
        };
    }

    private static User getManagerUser() {
        return [SELECT Id, Name FROM User WHERE LastName = 'GrantCoverageManager' LIMIT 1];
    }

    private static User getNonManagerUser() {
        return [SELECT Id FROM User WHERE LastName = 'NoGrantCoverageUser' LIMIT 1];
    }

    private static Yearly_Schemes__c createScheme() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        return scheme;
    }

    @IsTest
    static void getGrantsManagerUsers_returnsList() {
        User manager = getManagerUser();
        Yearly_Schemes__c scheme = createScheme();
        Test.startTest();
        List<AssignGrantsMembersForYearlyScheme.GrantsManagerUser> users =
            AssignGrantsMembersForYearlyScheme.getGrantsManagerUsers(scheme.Id);
        Test.stopTest();

        System.assertNotEquals(null, users, 'Expected a non-null user list.');
        Boolean managerFound = false;
        for (AssignGrantsMembersForYearlyScheme.GrantsManagerUser user : users) {
            if (user.id == manager.Id) {
                managerFound = true;
                System.assertEquals(false, user.isAlreadyAdded);
            }
        }
        System.assertEquals(true, managerFound, 'The test Grants Manager should be returned.');

        insert new Grants_Team_Members__c(
            Name = manager.Name,
            Yearly_Scheme__c = scheme.Id,
            User__c = manager.Id
        );
        users = AssignGrantsMembersForYearlyScheme.getGrantsManagerUsers(scheme.Id);
        for (AssignGrantsMembersForYearlyScheme.GrantsManagerUser user : users) {
            if (user.id == manager.Id) {
                System.assertEquals(true, user.isAlreadyAdded);
            }
        }

        System.assert(
            AssignGrantsMembersForYearlyScheme.getGrantsManagerUsers(null).size() > 0,
            'The null scheme path should still return manager users.'
        );
    }

    @IsTest
    static void addGrantsTeamMembers_requiresSelection() {
        Yearly_Schemes__c yearlyScheme = createScheme();

        Integer exceptions = 0;
        try {
            AssignGrantsMembersForYearlyScheme.addGrantsTeamMembers(
                yearlyScheme.Id,
                null
            );
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            AssignGrantsMembersForYearlyScheme.addGrantsTeamMembers(
                yearlyScheme.Id,
                new List<Id>()
            );
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        System.assertEquals(2, exceptions, 'Null and empty user selections should be rejected.');
    }

    @IsTest
    static void addGrantsTeamMembers_requiresYearlySchemeId() {
        Boolean exceptionThrown = false;
        try {
            AssignGrantsMembersForYearlyScheme.addGrantsTeamMembers(
                null,
                new List<Id>{ UserInfo.getUserId() }
            );
        } catch (AuraHandledException ex) {
            exceptionThrown = true;
        }

        System.assertEquals(true, exceptionThrown, 'Expected error when Yearly Scheme Id is missing.');
    }

    @IsTest
    static void addGrantsTeamMembers_createsRecordsWhenRoleMatches() {
        Yearly_Schemes__c yearlyScheme = createScheme();
        User grantsManager = getManagerUser();

        Test.startTest();
        Integer createdCount = AssignGrantsMembersForYearlyScheme.addGrantsTeamMembers(
            yearlyScheme.Id,
            new List<Id>{ grantsManager.Id }
        );
        Test.stopTest();

        System.assertEquals(1, createdCount, 'Expected one team member to be created.');

        List<Grants_Team_Members__c> members = [
            SELECT Id, Name, Yearly_Scheme__c, OwnerId, User__c
            FROM Grants_Team_Members__c
            WHERE Yearly_Scheme__c = :yearlyScheme.Id
        ];
        System.assertEquals(1, members.size(), 'Expected one Grants_Team_Members__c record.');
        System.assertEquals(grantsManager.Id, members[0].User__c);
        System.assertEquals(grantsManager.Name, members[0].Name);

        Boolean duplicateRejected = false;
        try {
            AssignGrantsMembersForYearlyScheme.addGrantsTeamMembers(
                yearlyScheme.Id,
                new List<Id>{ grantsManager.Id }
            );
        } catch (AuraHandledException ex) {
            duplicateRejected = true;
        }
        System.assertEquals(true, duplicateRejected);
    }

    @IsTest
    static void addGrantsTeamMembers_rejectsUnqualifiedUsers() {
        Yearly_Schemes__c scheme = createScheme();
        Boolean rejected = false;
        try {
            AssignGrantsMembersForYearlyScheme.addGrantsTeamMembers(
                scheme.Id,
                new List<Id>{ getNonManagerUser().Id }
            );
        } catch (AuraHandledException ex) {
            rejected = true;
        }
        System.assertEquals(true, rejected);
    }
}