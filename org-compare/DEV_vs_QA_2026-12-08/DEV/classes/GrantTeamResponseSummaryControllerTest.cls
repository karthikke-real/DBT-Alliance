@IsTest
private class GrantTeamResponseSummaryControllerTest {

    @TestSetup
    static void setupData() {
        Scheme__c scheme = new Scheme__c();
        insert scheme;

        Scheme_Items__c schemeItem = new Scheme_Items__c(
            Scheme__c = scheme.Id
        );
        insert schemeItem;

        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert yearlyScheme;

        List<Eligibility_Check_List__c> checklists = new List<Eligibility_Check_List__c>{
            new Eligibility_Check_List__c(
                Yearly_Scheme__c = yearlyScheme.Id,
                Stage__c = 'Prelims',
                Display_Question__c = 'Prelim Question 1',
                Section__c = 'Applicant'
            ),
            new Eligibility_Check_List__c(
                Yearly_Scheme__c = yearlyScheme.Id,
                Stage__c = 'Prelims',
                Display_Question__c = 'Prelim Question 2 Fallback',
                Section__c = 'Proposal'
            ),
            new Eligibility_Check_List__c(
                Yearly_Scheme__c = yearlyScheme.Id,
                Stage__c = 'Full',
                Display_Question__c = 'Full Question 1',
                Section__c = 'Applicant'
            )
        };
        insert checklists;

        Proposal__c propPrelims = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Application_Stages__c = 'Prelims',
            Project_Title__c = 'Prelims Proposal'
        );
        Proposal__c propFull = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Application_Stages__c = 'Full',
            Project_Title__c = 'Full Proposal'
        );
        Proposal__c propNoScheme = new Proposal__c(
            Project_Title__c = 'No Scheme Proposal'
        );
        insert new List<Proposal__c>{ propPrelims, propFull, propNoScheme };

        Grants_Team_Members__c member1 = new Grants_Team_Members__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            User__c = UserInfo.getUserId(),
            Name = 'Member With User'
        );
        Grants_Team_Members__c member2 = new Grants_Team_Members__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Name = 'Member Two'
        );
        Grants_Team_Members__c member3 = new Grants_Team_Members__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Name = 'Member Blank'
        );
        insert new List<Grants_Team_Members__c>{ member1, member2, member3 };

        Grants_Team_Response__c resp1 = new Grants_Team_Response__c(
            Proposal__c = propPrelims.Id,
            Grants_Team_Members__c = member1.Id,
            Eligible_For_Prelim__c = 'Eligible',
            Status__c = 'Submitted'
        );
        Grants_Team_Response__c resp2 = new Grants_Team_Response__c(
            Proposal__c = propPrelims.Id,
            Grants_Team_Members__c = member2.Id,
            Eligible_For_Prelim__c = null,
            Status__c = 'Pending'
        );
        Grants_Team_Response__c resp3 = new Grants_Team_Response__c(
            Proposal__c = propPrelims.Id,
            Grants_Team_Members__c = member3.Id,
            Eligible_For_Prelim__c = 'Not Eligible',
            Status__c = 'Submitted'
        );
        Grants_Team_Response__c respOrphan = new Grants_Team_Response__c(
            Proposal__c = propPrelims.Id,
            Grants_Team_Members__c = null,
            Eligible_For_Prelim__c = 'Not Eligible',
            Status__c = 'Submitted'
        );
        Grants_Team_Response__c respFull = new Grants_Team_Response__c(
            Proposal__c = propFull.Id,
            Grants_Team_Members__c = member1.Id,
            Eligible_For_Full__c = 'Eligible',
            Status__c = 'Submitted'
        );
        insert new List<Grants_Team_Response__c>{ resp1, resp2, resp3, respOrphan, respFull };

        List<Grants_Team_Response_Item__c> items = new List<Grants_Team_Response_Item__c>{
            // Under resp1 (Prelims):
            // 1. Answer 'Yes' with lookup to ECL
            new Grants_Team_Response_Item__c(
                Grants_Team_Response__c = resp1.Id,
                Eligibility_Check_List__c = checklists[0].Id,
                Question__c = 'Prelim Question 1',
                Answer__c = 'Yes'
            ),
            // 2. Answer 'No' with fallback question text match (null lookup)
            new Grants_Team_Response_Item__c(
                Grants_Team_Response__c = resp1.Id,
                Question__c = 'Prelim Question 2 Fallback',
                Answer__c = 'No'
            ),
            // Under resp2 (Prelims):
            // 3. Answer with custom string 'Conditional'
            new Grants_Team_Response_Item__c(
                Grants_Team_Response__c = resp2.Id,
                Eligibility_Check_List__c = checklists[0].Id,
                Question__c = 'Prelim Question 1',
                Answer__c = 'Conditional'
            ),
            // Under respFull (Full):
            // 4. Answer 'Yes' for Full stage
            new Grants_Team_Response_Item__c(
                Grants_Team_Response__c = respFull.Id,
                Eligibility_Check_List__c = checklists[2].Id,
                Question__c = 'Full Question 1',
                Answer__c = 'Yes'
            )
        };
        insert items;
    }

    @IsTest
    static void testGetResponseSummary_NullProposalId() {
        Test.startTest();
        GrantTeamResponseSummaryController.SummaryResult result =
            GrantTeamResponseSummaryController.getResponseSummary(null);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected non-null result');
        Assert.isNotNull(result.stages, 'Expected non-null stages list');
        Assert.isTrue(result.stages.isEmpty(), 'Expected empty stages for null proposalId');
    }

    @IsTest
    static void testGetResponseSummary_NotFoundProposalId() {
        Id fakeId = Proposal__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';

        Test.startTest();
        GrantTeamResponseSummaryController.SummaryResult result =
            GrantTeamResponseSummaryController.getResponseSummary(fakeId);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected non-null result');
        Assert.isTrue(result.stages.isEmpty(), 'Expected empty stages for invalid proposalId');
    }

    @IsTest
    static void testGetResponseSummary_NoYearlyScheme() {
        Proposal__c propNoScheme = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'No Scheme Proposal'
            LIMIT 1
        ];

        Test.startTest();
        GrantTeamResponseSummaryController.SummaryResult result =
            GrantTeamResponseSummaryController.getResponseSummary(propNoScheme.Id);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected non-null result');
        Assert.isTrue(result.stages.isEmpty(), 'Expected empty stages when proposal has no Yearly Scheme');
    }

    @IsTest
    static void testGetResponseSummary_PrelimsStageSuccess() {
        Proposal__c propPrelims = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Prelims Proposal'
            LIMIT 1
        ];

        Test.startTest();
        GrantTeamResponseSummaryController.SummaryResult result =
            GrantTeamResponseSummaryController.getResponseSummary(propPrelims.Id);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected non-null result');
        Assert.areEqual('Prelims', result.proposalApplicationStage);
        Assert.areEqual(1, result.stages.size(), 'Expected 1 stage summary for Prelims');

        GrantTeamResponseSummaryController.StageSummary stage = result.stages[0];
        Assert.areEqual('Prelims', stage.stage);
        Assert.areEqual('slds-badge prelims-badge', stage.badgeClass);
        Assert.areEqual('action:check', stage.badgeIcon);
        Assert.areEqual('prelims-theme', stage.themeClass);
        Assert.isTrue(stage.members.size() >= 4, 'Expected at least 4 members in column list');
        Assert.areEqual(2, stage.rows.size(), 'Expected 2 question rows for Prelims');

        // Check member names resolution
        Map<String, String> statusByMemberName = new Map<String, String>();
        for (GrantTeamResponseSummaryController.MemberColumn col : stage.members) {
            statusByMemberName.put(col.name, col.status);
        }
        Assert.isTrue(statusByMemberName.containsKey(UserInfo.getName()), 'Expected current user name in members');
        Assert.areEqual('Eligible', statusByMemberName.get(UserInfo.getName()));
        Assert.isTrue(statusByMemberName.containsKey('Unknown'), 'Expected Unknown in members for orphan/blank');

        // Check answer cells for first question row
        GrantTeamResponseSummaryController.QuestionRow row1 = stage.rows[0];
        Assert.isTrue(!row1.answers.isEmpty());

        Boolean hasYes = false;
        Boolean hasConditional = false;
        Boolean hasNotSubmitted = false;
        for (GrantTeamResponseSummaryController.AnswerCell cell : row1.answers) {
            if (cell.isYes == true) {
                hasYes = true;
                Assert.areEqual('Yes', cell.value);
            }
            if (cell.isAnswered == true && cell.value == 'Conditional') {
                hasConditional = true;
            }
            if (cell.isNotSubmitted == true) {
                hasNotSubmitted = true;
                Assert.areEqual('Not Submitted', cell.value);
            }
        }
        Assert.isTrue(hasYes, 'Expected Yes cell');
        Assert.isTrue(hasConditional, 'Expected Conditional cell');
        Assert.isTrue(hasNotSubmitted, 'Expected Not Submitted cell');

        // Check answer cells for second question row (tests fallback text matching and 'No' cell)
        GrantTeamResponseSummaryController.QuestionRow row2 = stage.rows[1];
        Boolean hasNo = false;
        for (GrantTeamResponseSummaryController.AnswerCell cell : row2.answers) {
            if (cell.isNo == true) {
                hasNo = true;
                Assert.areEqual('No', cell.value);
            }
        }
        Assert.isTrue(hasNo, 'Expected No cell via fallback question matching');
        Assert.isTrue(stage.answeredCount > 0, 'Expected positive answeredCount');
        Assert.isTrue(String.isNotBlank(stage.answeredLabel), 'Expected non-blank answeredLabel');
    }

    @IsTest
    static void testGetResponseSummary_FullStageSuccess() {
        Proposal__c propFull = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Full Proposal'
            LIMIT 1
        ];

        Test.startTest();
        GrantTeamResponseSummaryController.SummaryResult result =
            GrantTeamResponseSummaryController.getResponseSummary(propFull.Id);
        Test.stopTest();

        Assert.isNotNull(result, 'Expected non-null result');
        Assert.areEqual('Full', result.proposalApplicationStage);
        Assert.areEqual(1, result.stages.size(), 'Expected 1 stage summary for Full');

        GrantTeamResponseSummaryController.StageSummary stage = result.stages[0];
        Assert.areEqual('Full', stage.stage);
        Assert.areEqual('slds-badge full-badge', stage.badgeClass);
        Assert.areEqual('utility:clock', stage.badgeIcon);
        Assert.areEqual('full-theme', stage.themeClass);
        Assert.isTrue(!stage.members.isEmpty(), 'Expected members in column list');
        Assert.areEqual('Eligible', stage.members[0].status);
        Assert.areEqual(1, stage.rows.size(), 'Expected 1 question row for Full');
        Assert.areEqual('Yes', stage.rows[0].answers[0].value);
    }
}