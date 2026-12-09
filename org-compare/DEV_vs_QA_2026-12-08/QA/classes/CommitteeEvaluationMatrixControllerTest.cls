@IsTest
private class CommitteeEvaluationMatrixControllerTest {

    private static Proposal__c createProposal() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;

        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        return proposal;
    }

    private static Proposal_Committee__c createCommittee(
        Id proposalId,
        String type,
        String status
    ) {
        Proposal_Committee__c member = new Proposal_Committee__c(
            Proposal__c = proposalId,
            Type__c = type,
            Status__c = status
        );
        insert member;
        return member;
    }

    @IsTest
    static void getCommitteeEvaluations_filtersAndReturnsAnswers() {
        Proposal__c proposal = createProposal();
        Proposal_Committee__c dcm = createCommittee(proposal.Id, 'Member', 'Submitted');
        createCommittee(proposal.Id, 'Chair', 'Submitted');
        createCommittee(proposal.Id, 'Member', 'Assigned');
        Proposal_Committee__c chair = [
            SELECT Id FROM Proposal_Committee__c
            WHERE Proposal__c = :proposal.Id AND Type__c = 'Chair' LIMIT 1
        ];

        insert new List<Committee_Member_Evaluation__c>{
            new Committee_Member_Evaluation__c(
                Proposal_Committee__c = dcm.Id,
                Section_Detail__c = 'Impact',
                Question__c = 'Expected outcome?',
                Answer__c = 'Strong'
            ),
            new Committee_Member_Evaluation__c(
                Proposal_Committee__c = chair.Id,
                Section_Detail__c = 'Impact',
                Question__c = 'Chair answer',
                Answer__c = 'Good'
            )
        };

        Test.startTest();
        List<CommitteeEvaluationMatrixController.MemberEvaluationWrapper> dcmResults =
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(proposal.Id, 'Member');
        List<CommitteeEvaluationMatrixController.MemberEvaluationWrapper> chairResults =
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(proposal.Id, 'Chair');
        Test.stopTest();

        System.assertEquals(1, dcmResults.size());
        System.assertEquals(1, dcmResults[0].answers.size());
        System.assertEquals('Strong', dcmResults[0].answers[0].answer);
        System.assertEquals(1, chairResults.size());
        System.assertEquals(1, chairResults[0].answers.size());
    }

    @IsTest
    static void getCommitteeEvaluations_returnsEmptyAndRequiresProposal() {
        Proposal__c proposal = createProposal();
        System.assertEquals(
            0,
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(proposal.Id, 'Member').size()
        );

        Boolean threw = false;
        try {
            CommitteeEvaluationMatrixController.getCommitteeEvaluations(null, 'Member');
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assert(threw);
    }

    @IsTest
    static void saveCommitteeDecision_validatesInputs() {
        Proposal__c proposal = createProposal();
        Integer exceptions = 0;

        try {
            CommitteeEvaluationMatrixController.saveCommitteeDecision(null, 'Reject', null, 'Reason', false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            CommitteeEvaluationMatrixController.saveCommitteeDecision(proposal.Id, 'Invalid', null, null, false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            CommitteeEvaluationMatrixController.saveCommitteeDecision(proposal.Id, 'Reject', null, ' ', false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            CommitteeEvaluationMatrixController.saveCommitteeDecision(proposal.Id, 'Proceed', ' ', null, false);
        } catch (AuraHandledException ex) {
            exceptions++;
        }

        System.assertEquals(4, exceptions);
    }

    @IsTest
    static void saveCommitteeDecision_savesEachDecision() {
        Proposal__c rejected = createProposal();
        Proposal__c proceeding = createProposal();
        Proposal__c preInterview = createProposal();

        Test.startTest();
        CommitteeEvaluationMatrixController.saveCommitteeDecision(
            rejected.Id, 'Reject', null, 'Does not meet criteria', false
        );
        CommitteeEvaluationMatrixController.saveCommitteeDecision(
            proceeding.Id, 'Proceed', 'Committee recommends advancement', null, false
        );
        CommitteeEvaluationMatrixController.saveCommitteeDecision(
            preInterview.Id, 'Pre-Interview', null, null, false
        );
        Test.stopTest();

        Set<Id> proposalIds = new Set<Id>{ rejected.Id, proceeding.Id, preInterview.Id };
        Map<Id, Proposal__c> saved = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Status__c, Reason_for_Rejection__c,
                   Committee_Feedback_Summary__c,
                   Recommended_for_Chair_Co_Chair_Stage__c, Interview_Stage__c
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ]);
        System.assertEquals('Rejected', saved.get(rejected.Id).Proposal_Status__c);
        System.assertEquals('Does not meet criteria', saved.get(rejected.Id).Reason_for_Rejection__c);
        System.assertEquals('Chair/Co-Chair', saved.get(proceeding.Id).Proposal_Status__c);
        System.assertEquals('Yes', saved.get(proceeding.Id).Recommended_for_Chair_Co_Chair_Stage__c);
        System.assertEquals('Committee recommends advancement', saved.get(proceeding.Id).Committee_Feedback_Summary__c);
        System.assertEquals('Interview', saved.get(preInterview.Id).Proposal_Status__c);
        System.assertEquals('Pre-Interview', saved.get(preInterview.Id).Interview_Stage__c);
    }
}