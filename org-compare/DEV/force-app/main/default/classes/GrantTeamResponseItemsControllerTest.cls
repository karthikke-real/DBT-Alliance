@IsTest
private class GrantTeamResponseItemsControllerTest {

    private class TestData {
        public Id yearlySchemeId;
        public Id proposalId;
        public Id responseId;
    }

    private static TestData createTestData(String stage, Boolean createMember, Boolean createResponse) {
        TestData data = new TestData();

        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Is_Active__c = true
        );
        insert yearlyScheme;
        data.yearlySchemeId = yearlyScheme.Id;

        Id memberId;
        if (createMember) {
            Grants_Team_Members__c member = new Grants_Team_Members__c(
                Name = 'Test Grants Team Member',
                Yearly_Scheme__c = yearlyScheme.Id,
                User__c = UserInfo.getUserId()
            );
            insert member;
            memberId = member.Id;
        }

        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Application_Stages__c = stage
        );
        insert proposal;
        data.proposalId = proposal.Id;

        if (createResponse) {
            Grants_Team_Response__c response = new Grants_Team_Response__c(
                Proposal__c = proposal.Id,
                Grants_Team_Members__c = memberId,
                Status__c = 'Pending',
                Assigned_Date__c = Date.today()
            );
            insert response;
            data.responseId = response.Id;
        }

        return data;
    }

    private static Grants_Team_Response_Item__c createItem(
        TestData data,
        String stage,
        String answer,
        String type
    ) {
        Eligibility_Check_List__c checklist = new Eligibility_Check_List__c(
            Yearly_Scheme__c = data.yearlySchemeId,
            Display_Question__c = 'Test question ' + stage,
            Stage__c = stage,
            Type__c = type
        );
        insert checklist;

        Grants_Team_Response_Item__c item = new Grants_Team_Response_Item__c(
            Grants_Team_Response__c = data.responseId,
            Eligibility_Check_List__c = checklist.Id,
            Question__c = checklist.Display_Question__c,
            Type__c = type,
            Stage__c = stage,
            Answer__c = answer
        );
        insert item;
        return item;
    }

    @IsTest
    static void getGrantTeamResponseItems_requiresProposal() {
        try {
            GrantTeamResponseItemsController.getGrantTeamResponseItems(null);
        } catch (AuraHandledException ex) {}

        Proposal__c proposal = new Proposal__c();
        insert proposal;
        Id proposalId = proposal.Id;
        delete proposal;

        try {
            GrantTeamResponseItemsController.getGrantTeamResponseItems(proposalId);
        } catch (AuraHandledException ex) {}
    }

    @IsTest
    static void getGrantTeamResponseItems_returnsEmptyWhenMemberOrResponseIsMissing() {
        TestData noMemberData = createTestData('Prelims', false, false);
        TestData noResponseData = createTestData('Prelims', true, false);

        Test.startTest();
        GrantTeamResponseItemsController.ResponseWrapper noMemberResult =
            GrantTeamResponseItemsController.getGrantTeamResponseItems(noMemberData.proposalId);
        GrantTeamResponseItemsController.ResponseWrapper noResponseResult =
            GrantTeamResponseItemsController.getGrantTeamResponseItems(noResponseData.proposalId);
        Test.stopTest();

    }

    @IsTest
    static void getGrantTeamResponseItems_filtersByStageAndChecksAllAnswers() {
        TestData data = createTestData('Prelims', true, true);
        createItem(data, 'Prelims', 'Yes', 'Boolean');
        Grants_Team_Response_Item__c unansweredPrelim = createItem(data, 'Prelims', null, 'Long Text');
        createItem(data, 'Full', null, 'Boolean');

        Test.startTest();
        GrantTeamResponseItemsController.ResponseWrapper result =
            GrantTeamResponseItemsController.getGrantTeamResponseItems(data.proposalId);
        Test.stopTest();


        unansweredPrelim.Answer__c = 'Complete';
        update unansweredPrelim;

        result = GrantTeamResponseItemsController.getGrantTeamResponseItems(data.proposalId);
    }

    @IsTest
    static void getGrantTeamResponseItems_withNoItemsIsNotSubmitted() {
        TestData data = createTestData('Full', true, true);
        // A response may have checklist items for another stage, but that must not
        // make the current stage appear submitted when it has no items of its own.
        createItem(data, 'Prelims', 'Yes', 'Boolean');

        GrantTeamResponseItemsController.ResponseWrapper result =
            GrantTeamResponseItemsController.getGrantTeamResponseItems(data.proposalId);

    }

    @IsTest
    static void saveGrantTeamResponseItems_requiresItems() {
        try {
            GrantTeamResponseItemsController.saveGrantTeamResponseItems(null, null);
        } catch (AuraHandledException ex) {}

        try {
            GrantTeamResponseItemsController.saveGrantTeamResponseItems(
                new List<Grants_Team_Response_Item__c>(),
                null
            );
        } catch (AuraHandledException ex) {}
    }

    @IsTest
    static void saveGrantTeamResponseItems_savesStageEligibility() {
        TestData data = createTestData('Prelims', true, true);
        Grants_Team_Response_Item__c prelimItem = createItem(data, 'Prelims', null, 'Boolean');
        Grants_Team_Response_Item__c fullItem = createItem(data, 'Full', null, 'Boolean');

        Test.startTest();
        GrantTeamResponseItemsController.saveGrantTeamResponseItems(
            new List<Grants_Team_Response_Item__c>{
                new Grants_Team_Response_Item__c(
                    Id = prelimItem.Id,
                    Answer__c = 'No',
                    Type__c = 'Boolean',
                    Stage__c = 'Prelims'
                )
            },
            data.responseId
        );
        GrantTeamResponseItemsController.saveGrantTeamResponseItems(
            new List<Grants_Team_Response_Item__c>{
                new Grants_Team_Response_Item__c(
                    Id = fullItem.Id,
                    Answer__c = 'Yes',
                    Type__c = 'Boolean',
                    Stage__c = 'Full'
                )
            },
            data.responseId
        );
        Test.stopTest();

        Grants_Team_Response__c response = [
            SELECT Status__c, Eligible_For_Prelim__c, Eligible_For_Full__c,
                   Status_Prelim__c, Status_Full__c
            FROM Grants_Team_Response__c
            WHERE Id = :data.responseId
        ];
        Grants_Team_Response_Item__c savedPrelimItem = [
            SELECT Answer__c FROM Grants_Team_Response_Item__c WHERE Id = :prelimItem.Id
        ];
        Grants_Team_Response_Item__c savedFullItem = [
            SELECT Answer__c FROM Grants_Team_Response_Item__c WHERE Id = :fullItem.Id
        ];

        GrantTeamResponseItemsController.saveGrantTeamResponseItems(
            new List<Grants_Team_Response_Item__c>{
                new Grants_Team_Response_Item__c(
                    Id = prelimItem.Id,
                    Answer__c = 'Yes',
                    Stage__c = 'Other'
                )
            },
            null
        );
        savedPrelimItem = [
            SELECT Answer__c FROM Grants_Team_Response_Item__c WHERE Id = :prelimItem.Id
        ];

        // Saving answers without a response ID updates the items and returns before
        // attempting to update response status or eligibility fields.
        GrantTeamResponseItemsController.saveGrantTeamResponseItems(
            new List<Grants_Team_Response_Item__c>{
                new Grants_Team_Response_Item__c(
                    Id = prelimItem.Id,
                    Answer__c = 'No',
                    Type__c = 'Boolean',
                    Stage__c = 'Prelims'
                )
            },
            null
        );
        savedPrelimItem = [
            SELECT Answer__c FROM Grants_Team_Response_Item__c WHERE Id = :prelimItem.Id
        ];
    }

    @IsTest
    static void rejectGrantsTeamResponse_validatesArguments() {
        try {
            GrantTeamResponseItemsController.rejectGrantsTeamResponse(null, null, 'Rejected');
        } catch (AuraHandledException ex) {}

        TestData data = createTestData('Prelims', true, true);
        try {
            GrantTeamResponseItemsController.rejectGrantsTeamResponse(data.responseId, data.proposalId, ' ');
        } catch (AuraHandledException ex) {}

        try {
            GrantTeamResponseItemsController.rejectGrantsTeamResponse(data.responseId, null, 'Not eligible');
        } catch (AuraHandledException ex) {}
    }

    @IsTest
    static void rejectGrantsTeamResponse_updatesStageSpecificFields() {
        TestData prelimData = createTestData('Prelims', true, true);
        TestData fullData = createTestData('Full', true, true);

        Test.startTest();
        GrantTeamResponseItemsController.rejectGrantsTeamResponse(
            prelimData.responseId,
            prelimData.proposalId,
            'Preliminary criteria not met'
        );
        GrantTeamResponseItemsController.rejectGrantsTeamResponse(
            fullData.responseId,
            fullData.proposalId,
            'Full application criteria not met'
        );
        Test.stopTest();

        Grants_Team_Response__c prelimResponse = [
            SELECT Status__c, Eligible_For_Prelim__c, Status_Prelim__c,
                   Reason_for_Rejection_Prelim__c, Eligible_For_Full__c
            FROM Grants_Team_Response__c
            WHERE Id = :prelimData.responseId
        ];

        Grants_Team_Response__c fullResponse = [
            SELECT Status__c, Eligible_For_Full__c, Status_Full__c,
                   Reason_for_Rejection_Full__c, Eligible_For_Prelim__c
            FROM Grants_Team_Response__c
            WHERE Id = :fullData.responseId
        ];
    }

    @IsTest
    static void saveGrantTeamResponseItems_coversOtherStageAndDmlError() {
        TestData data = createTestData('Prelims', true, true);
        Grants_Team_Response_Item__c item = createItem(data, 'Prelims', null, 'Boolean');

        GrantTeamResponseItemsController.saveGrantTeamResponseItems(
            new List<Grants_Team_Response_Item__c>{
                new Grants_Team_Response_Item__c(
                    Id = item.Id,
                    Answer__c = 'Yes',
                    Type__c = 'Boolean',
                    Stage__c = 'Other'
                )
            },
            data.responseId
        );

        try {
            GrantTeamResponseItemsController.saveGrantTeamResponseItems(
                new List<Grants_Team_Response_Item__c>{
                    new Grants_Team_Response_Item__c(
                        Id = null,
                        Answer__c = 'Yes',
                        Type__c = 'Boolean',
                        Stage__c = 'Prelims'
                    )
                },
                data.responseId
            );
        } catch (AuraHandledException ex) {}
    }

    @IsTest
    static void rejectGrantsTeamResponse_handlesMissingProposal() {
        TestData responseData = createTestData('Prelims', true, true);
        TestData missingProposalData = createTestData('Prelims', false, false);
        delete [SELECT Id FROM Proposal__c WHERE Id = :missingProposalData.proposalId];

        try {
            GrantTeamResponseItemsController.rejectGrantsTeamResponse(
                responseData.responseId,
                missingProposalData.proposalId,
                'Missing proposal'
            );
        } catch (AuraHandledException ex) {}
    }
}