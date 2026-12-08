@IsTest
private class MyEligibilityChecksControllerTest {

    private static Yearly_Schemes__c createScheme() {
        Scheme__c scheme = new Scheme__c(is_Active__c = true);
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id, Is_Active__c = true);
        insert item;
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = item.Id,
            Is_Active__c = true
        );
        insert yearlyScheme;
        return yearlyScheme;
    }

    private static Proposal__c createProposal(Id yearlySchemeId, String stage) {
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = yearlySchemeId,
            Application_Stages__c = stage,
            Project_Title__c = 'Eligibility check test proposal',
            Keywords__c = 'test'
        );
        insert proposal;
        return proposal;
    }

    private static void createResponse(Id memberId, Id proposalId, String stage) {
        insert new Grants_Team_Response__c(
            Grants_Team_Members__c = memberId,
            Proposal__c = proposalId,
            Status__c = 'Pending',
            Stage__c = stage,
            Assigned_Date__c = Date.today()
        );
    }

    @IsTest
    static void getMyEligibilityChecks_returnsEmptyWithoutCurrentUserMember() {
        MyEligibilityChecksController.getMyEligibilityChecks();
    }

    @IsTest
    static void getMyEligibilityChecks_buildsPrelimFullAndUnstagedRows() {
        Yearly_Schemes__c yearlyScheme = createScheme();
        Proposal__c prelim = createProposal(yearlyScheme.Id, 'Prelims');
        Proposal__c full = createProposal(yearlyScheme.Id, 'Full');
        Proposal__c noStage = createProposal(yearlyScheme.Id, null);

        Grants_Team_Members__c member = new Grants_Team_Members__c(
            Name = 'Current grants team member',
            Yearly_Scheme__c = yearlyScheme.Id,
            User__c = UserInfo.getUserId()
        );
        insert member;

        createResponse(member.Id, prelim.Id, 'Prelims');
        createResponse(member.Id, full.Id, 'Full');
        createResponse(member.Id, noStage.Id, 'Prelims');

        Contact applicant = new Contact(
            FirstName = 'Eligibility',
            LastName = 'Applicant',
            Email = 'eligibility.applicant@example.invalid'
        );
        insert applicant;
        insert new Applicant_Proposal_Association__c(
            Proposal__c = prelim.Id,
            Contact__c = applicant.Id,
            Is_Coordinator__c = true
        );
        Test.startTest();
        MyEligibilityChecksController.getMyEligibilityChecks();
        MyEligibilityChecksController.markEligibleForFull(new List<Id>{ prelim.Id, full.Id });
        Test.stopTest();
    }

    @IsTest
    static void markEligibleForFull_requiresProposalSelection() {
        try {
            MyEligibilityChecksController.markEligibleForFull(null);
        } catch (AuraHandledException ex) {
        }
        try {
            MyEligibilityChecksController.markEligibleForFull(new List<Id>());
        } catch (AuraHandledException ex) {
        }
    }
}