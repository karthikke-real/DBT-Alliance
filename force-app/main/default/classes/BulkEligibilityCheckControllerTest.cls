@IsTest
private class BulkEligibilityCheckControllerTest {

    @TestSetup
    static void setupTestData() {
        Scheme__c scheme = new Scheme__c();
        insert scheme;

        Scheme_Items__c schemeItem = new Scheme_Items__c(
            Scheme__c = scheme.Id
        );
        insert schemeItem;

        // Yearly scheme with active = true so it passes Reason_Required_When_Inactive validation
        Yearly_Schemes__c yearlySchemeWithMember = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        Yearly_Schemes__c yearlySchemeNoMember = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert new List<Yearly_Schemes__c>{ yearlySchemeWithMember, yearlySchemeNoMember };

        Contact applicantContact = new Contact(
            FirstName = 'Test',
            LastName = 'Applicant',
            Email = 'applicant@example.com'
        );
        insert applicantContact;

        Proposal__c proposalWithMember = new Proposal__c(
            Yearly_Scheme__c = yearlySchemeWithMember.Id,
            Project_Title__c = 'Proposal With Member'
        );
        Proposal__c proposalNoMember = new Proposal__c(
            Yearly_Scheme__c = yearlySchemeNoMember.Id,
            Project_Title__c = 'Proposal No Member'
        );
        Proposal__c proposalNoScheme = new Proposal__c(
            Project_Title__c = 'Proposal No Scheme'
        );
        insert new List<Proposal__c>{ proposalWithMember, proposalNoMember, proposalNoScheme };

        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposalWithMember.Id,
            Contact__c = applicantContact.Id
        );
        insert apa;

        List<User> grantsManagers = [
            SELECT Id, Name
            FROM User
            WHERE UserRole.Name LIKE '%Grant%'
            AND IsActive = TRUE
            LIMIT 1
        ];
        Id memberUserId = !grantsManagers.isEmpty() ? grantsManagers[0].Id : UserInfo.getUserId();
        String memberName = !grantsManagers.isEmpty() ? grantsManagers[0].Name : UserInfo.getName();

        Grants_Team_Members__c member = new Grants_Team_Members__c(
            Name = memberName,
            Yearly_Scheme__c = yearlySchemeWithMember.Id,
            User__c = memberUserId
        );
        insert member;
    }

    @IsTest
    static void getSchemeGroups_requiresSelection() {
        Boolean nullExceptionThrown = false;
        try {
            BulkEligibilityCheckController.getSchemeGroups(null);
        } catch (AuraHandledException ex) {
            nullExceptionThrown = true;
        }
        Assert.isTrue(nullExceptionThrown, 'Expected error when null proposalIds passed.');

        Boolean emptyExceptionThrown = false;
        try {
            BulkEligibilityCheckController.getSchemeGroups(new List<Id>());
        } catch (AuraHandledException ex) {
            emptyExceptionThrown = true;
        }
        Assert.isTrue(emptyExceptionThrown, 'Expected error when empty proposalIds passed.');
    }

    @IsTest
    static void sendNotifications_requiresSelection() {
        Boolean nullExceptionThrown = false;
        try {
            BulkEligibilityCheckController.sendNotifications(null);
        } catch (AuraHandledException ex) {
            nullExceptionThrown = true;
        }
        Assert.isTrue(nullExceptionThrown, 'Expected error when null proposalIds passed.');

        Boolean emptyExceptionThrown = false;
        try {
            BulkEligibilityCheckController.sendNotifications(new List<Id>());
        } catch (AuraHandledException ex) {
            emptyExceptionThrown = true;
        }
        Assert.isTrue(emptyExceptionThrown, 'Expected error when empty proposalIds passed.');
    }

    @IsTest
    static void getSchemeGroups_groupsMembersByScheme() {
        Proposal__c proposal = [
            SELECT Id, Yearly_Scheme__c
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal With Member'
            LIMIT 1
        ];

        Test.startTest();
        List<BulkEligibilityCheckController.SchemeGroup> groups =
            BulkEligibilityCheckController.getSchemeGroups(new List<Id>{ proposal.Id });
        Test.stopTest();

        Assert.areEqual(1, groups.size(), 'Expected one scheme group.');
        Assert.areEqual(proposal.Yearly_Scheme__c, groups[0].schemeId);
        Assert.areEqual(1, groups[0].proposalCount);
        Assert.areEqual(1, groups[0].members.size(), 'Expected one Grant Team Member.');
        Assert.isNotNull(groups[0].members[0].userId);
        Assert.areEqual(1, groups[0].proposals.size(), 'Expected one Proposal.');
        Assert.areEqual(proposal.Id, groups[0].proposals[0].proposalId);
        Assert.isNotNull(groups[0].proposals[0].submittedBy, 'Expected submittedBy contact name to be populated.');
    }

    @IsTest
    static void getSchemeGroups_emptyWhenProposalHasNoScheme() {
        Proposal__c proposal = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal No Scheme'
            LIMIT 1
        ];

        Test.startTest();
        List<BulkEligibilityCheckController.SchemeGroup> groups =
            BulkEligibilityCheckController.getSchemeGroups(new List<Id>{ proposal.Id });
        Test.stopTest();

        Assert.isNotNull(groups, 'Expected result to be non-null.');
        Assert.areEqual(0, groups.size(), 'Expected empty groups when proposal has no yearly scheme.');
    }

    @IsTest
    static void sendNotifications_noMembersThrows() {
        Proposal__c proposal = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal No Member'
            LIMIT 1
        ];

        Boolean exceptionThrown = false;
        try {
            Test.startTest();
            BulkEligibilityCheckController.sendNotifications(new List<Id>{ proposal.Id });
            Test.stopTest();
        } catch (AuraHandledException ex) {
            exceptionThrown = true;
        }

        Assert.isTrue(exceptionThrown, 'Expected error when no Grant Team Members exist for the scheme.');
    }

    @IsTest
    static void sendNotifications_noSchemeThrows() {
        Proposal__c proposal = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal No Scheme'
            LIMIT 1
        ];

        Boolean exceptionThrown = false;
        try {
            Test.startTest();
            BulkEligibilityCheckController.sendNotifications(new List<Id>{ proposal.Id });
            Test.stopTest();
        } catch (AuraHandledException ex) {
            exceptionThrown = true;
        }

        Assert.isTrue(exceptionThrown, 'Expected error when proposal has no yearly scheme.');
    }

    @IsTest
    static void sendNotifications_sendsToGrantTeamMembers() {
        Proposal__c proposal = [
            SELECT Id, Yearly_Scheme__c
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal With Member'
            LIMIT 1
        ];
        Grants_Team_Members__c member = [
            SELECT Id, User__c
            FROM Grants_Team_Members__c
            WHERE Yearly_Scheme__c = :proposal.Yearly_Scheme__c
            LIMIT 1
        ];

        Test.startTest();
        BulkEligibilityCheckController.sendNotifications(new List<Id>{ proposal.Id });
        Test.stopTest();

        List<Eligibility_Check_Assignment__c> assignments = [
            SELECT Proposal__c, Grant_Team_Member__c, Yearly_Scheme__c, Status__c, OwnerId
            FROM Eligibility_Check_Assignment__c
            WHERE Proposal__c = :proposal.Id
        ];
        Assert.areEqual(1, assignments.size(), 'Expected one Eligibility Check Assignment to be created.');
        Assert.areEqual(member.User__c, assignments[0].Grant_Team_Member__c);
        Assert.areEqual(proposal.Yearly_Scheme__c, assignments[0].Yearly_Scheme__c);
        Assert.areEqual('Pending', assignments[0].Status__c);
        Assert.areEqual(member.User__c, assignments[0].OwnerId);
    }

    @IsTest
    static void sendNotifications_doesNotDuplicateAssignmentsOnResend() {
        Proposal__c proposal = [
            SELECT Id, Yearly_Scheme__c
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal With Member'
            LIMIT 1
        ];
        Grants_Team_Members__c member = [
            SELECT Id, User__c
            FROM Grants_Team_Members__c
            WHERE Yearly_Scheme__c = :proposal.Yearly_Scheme__c
            LIMIT 1
        ];

        Test.startTest();
        BulkEligibilityCheckController.sendNotifications(new List<Id>{ proposal.Id });
        BulkEligibilityCheckController.sendNotifications(new List<Id>{ proposal.Id });
        Test.stopTest();

        List<Eligibility_Check_Assignment__c> assignments = [
            SELECT Id
            FROM Eligibility_Check_Assignment__c
            WHERE Proposal__c = :proposal.Id
            AND Grant_Team_Member__c = :member.User__c
        ];
        Assert.areEqual(
            1,
            assignments.size(),
            'Expected only one Eligibility Check Assignment for the same Proposal/member pair after resending.'
        );
    }
}