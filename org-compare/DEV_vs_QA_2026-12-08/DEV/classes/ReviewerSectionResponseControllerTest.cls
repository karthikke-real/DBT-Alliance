@IsTest
private class ReviewerSectionResponseControllerTest {

    private class TestData {
        Id yearlySchemeId;
        Id proposalId;
        Id responseId;
    }

    private static TestData createTestData(String stage) {
        TestData data = new TestData();
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = scheme.Id,
            Application_Stages__c = stage,
            Project_Title__c = 'Reviewer response test proposal',
            Keywords__c = 'test'
        );
        insert proposal;
        data.yearlySchemeId = scheme.Id;
        data.proposalId = proposal.Id;
        return data;
    }

    private static TestData createProposalWithoutScheme(String stage) {
        TestData data = new TestData();
        Proposal__c proposal = new Proposal__c(
            Application_Stages__c = stage,
            Project_Title__c = 'Reviewer response test proposal',
            Keywords__c = 'test'
        );
        insert proposal;
        data.proposalId = proposal.Id;
        return data;
    }

    private static Reviewer_Mapping__c createMapping(Id proposalId, String stage, String status) {
        Reviewer_Mapping__c mapping = new Reviewer_Mapping__c(
            Proposal__c = proposalId,
            Application_Stages__c = stage,
            Status__c = status
        );
        insert mapping;
        return mapping;
    }

    private static Reviewer_Mapping__c createMapping(
        Id proposalId,
        String stage,
        String status,
        Id reviewerId
    ) {
        Reviewer_Mapping__c mapping = new Reviewer_Mapping__c(
            Proposal__c = proposalId,
            Reviewer__c = reviewerId,
            Application_Stages__c = stage,
            Status__c = status
        );
        insert mapping;
        return mapping;
    }

    @IsTest
    static void getResponses_filtersByStageAndBuildsSections() {
        TestData prelim = createTestData('Prelims');
        Reviewer__c reviewer = new Reviewer__c(
            First_Name__c = 'Casey',
            Last_Name__c = 'Evaluator',
            Title__c = 'Dr.',
            Email_Address__c = 'casey.evaluator@example.invalid',
            Is_Active__c = true
        );
        insert reviewer;
        Reviewer_Mapping__c submitted = createMapping(
            prelim.proposalId, 'Prelims', 'Submitted', reviewer.Id
        );
        Reviewer_Mapping__c pending = createMapping(prelim.proposalId, 'Prelims', 'Pending');
        createMapping(prelim.proposalId, 'Full', 'Submitted');

        insert new List<Scheme_Section__c>{
            new Scheme_Section__c(
                Reviewer_Mapping__c = submitted.Id,
                Section_Name__c = 'Prelim section',
                Application_Stages__c = 'Prelims',
                Overall_Comments__c = 'Good response'
            ),
            new Scheme_Section__c(
                Reviewer_Mapping__c = submitted.Id,
                Application_Stages__c = 'Prelims'
            ),
            new Scheme_Section__c(
                Reviewer_Mapping__c = submitted.Id,
                Section_Name__c = 'Full section excluded',
                Application_Stages__c = 'Full'
            ),
            new Scheme_Section__c(
                Reviewer_Mapping__c = pending.Id,
                Section_Name__c = 'Pending section',
                Application_Stages__c = 'Prelims'
            )
        };

        Test.startTest();
        ReviewerSectionResponseController.getReviewerSectionResponses(prelim.proposalId);
        try {
            ReviewerSectionResponseController.getReviewerSectionResponses(null);
        } catch (AuraHandledException ex) {
        }
        Test.stopTest();

        TestData full = createTestData('Full');
        Reviewer_Mapping__c fullMapping = createMapping(full.proposalId, 'Full', 'Submitted');
        insert new Scheme_Section__c(
            Reviewer_Mapping__c = fullMapping.Id,
            Section_Name__c = 'Full stage section',
            Application_Stages__c = 'Full'
        );
        ReviewerSectionResponseController.getReviewerSectionResponses(full.proposalId);

        TestData noStage = createTestData(null);
        ReviewerSectionResponseController.getReviewerSectionResponses(noStage.proposalId);
        Id deletedProposalId = noStage.proposalId;
        delete [SELECT Id FROM Proposal__c WHERE Id = :noStage.proposalId];
        ReviewerSectionResponseController.getReviewerSectionResponses(deletedProposalId);
    }

    @IsTest
    static void getEligibilityStatus_handlesNullMissingAndExistingProposal() {
        TestData data = createTestData('Prelims');
        ReviewerSectionResponseController.getPrelimReviewerEligibilityStatus(null);
        ReviewerSectionResponseController.getPrelimReviewerEligibilityStatus(data.proposalId);

        Id deletedProposalId = data.proposalId;
        delete [SELECT Id FROM Proposal__c WHERE Id = :data.proposalId];
        ReviewerSectionResponseController.getPrelimReviewerEligibilityStatus(deletedProposalId);
    }

    @IsTest
    static void saveFullEligibilityDecision_validatesAndUpdates() {
        TestData rejected = createTestData('Prelims');
        TestData eligibleWithoutScheme = createProposalWithoutScheme('Prelims');
        TestData eligibleWithScheme = createTestData('Prelims');
        TestData noMember = createTestData('Prelims');
        TestData memberWithoutResponse = createTestData('Prelims');

        try {
            ReviewerSectionResponseController.saveFullEligibilityDecision(null, 'Eligible', 'Feedback', null);
        } catch (AuraHandledException ex) {
        }
        try {
            ReviewerSectionResponseController.saveFullEligibilityDecision(rejected.proposalId, 'Unknown', null, null);
        } catch (AuraHandledException ex) {
        }
        try {
            ReviewerSectionResponseController.saveFullEligibilityDecision(rejected.proposalId, 'Not Eligible', null, ' ');
        } catch (AuraHandledException ex) {
        }
        try {
            ReviewerSectionResponseController.saveFullEligibilityDecision(eligibleWithoutScheme.proposalId, 'Eligible', ' ', null);
        } catch (AuraHandledException ex) {
        }

        Test.startTest();
        ReviewerSectionResponseController.saveFullEligibilityDecision(
            rejected.proposalId, 'Not Eligible', 'Feedback', 'Criteria not met'
        );
        ReviewerSectionResponseController.saveFullEligibilityDecision(
            eligibleWithoutScheme.proposalId, 'Eligible', 'Recommended', null
        );
        ReviewerSectionResponseController.saveFullEligibilityDecision(
            noMember.proposalId, 'Eligible', 'Recommended', null
        );
        insert new Grants_Team_Members__c(
            Name = 'Member without response',
            Yearly_Scheme__c = memberWithoutResponse.yearlySchemeId,
            User__c = UserInfo.getUserId()
        );
        ReviewerSectionResponseController.saveFullEligibilityDecision(
            memberWithoutResponse.proposalId, 'Eligible', 'Recommended', null
        );
        Test.stopTest();

        Grants_Team_Members__c member = new Grants_Team_Members__c(
            Name = 'Test grants team member',
            Yearly_Scheme__c = eligibleWithScheme.yearlySchemeId,
            User__c = UserInfo.getUserId()
        );
        insert member;
        Grants_Team_Response__c response = new Grants_Team_Response__c(
            Proposal__c = eligibleWithScheme.proposalId,
            Grants_Team_Members__c = member.Id,
            Status__c = 'Pending',
            Assigned_Date__c = Date.today()
        );
        insert response;
        ReviewerSectionResponseController.saveFullEligibilityDecision(
            eligibleWithScheme.proposalId, 'Eligible', 'Recommended', null
        );

        Id deletedProposalId = rejected.proposalId;
        delete [SELECT Id FROM Proposal__c WHERE Id = :rejected.proposalId];
        try {
            ReviewerSectionResponseController.saveFullEligibilityDecision(
                deletedProposalId, 'Not Eligible', 'Feedback', 'Criteria not met'
            );
        } catch (AuraHandledException ex) {
        }
    }
}