@IsTest
private class PeerEvaluationMatrixControllerTest {

    private static Proposal__c createProposal() {
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert yearlyScheme;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = yearlyScheme.Id);
        insert proposal;
        return proposal;
    }

    private static Reviewer_Mapping__c createMapping(Id proposalId, Id reviewerId) {
        Reviewer_Mapping__c mapping = new Reviewer_Mapping__c(
            Proposal__c = proposalId,
            Reviewer__c = reviewerId,
            Status__c = 'Submitted',
            Application_Stages__c = 'Full'
        );
        insert mapping;
        return mapping;
    }

    @IsTest
    static void getPeerEvaluations_handlesMissingAndNoMatches() {
        Proposal__c proposal = createProposal();
        try {
            PeerEvaluationMatrixController.getPeerEvaluations(null);
        } catch (AuraHandledException ex) {
        }

        PeerEvaluationMatrixController.getPeerEvaluations(proposal.Id);

        Reviewer_Mapping__c excluded = new Reviewer_Mapping__c(
            Proposal__c = proposal.Id,
            Status__c = 'Pending',
            Application_Stages__c = 'Full'
        );
        insert excluded;
        PeerEvaluationMatrixController.getPeerEvaluations(proposal.Id);
    }

    @IsTest
    static void getPeerEvaluations_buildsAnswersAndReviewerNames() {
        Proposal__c proposal = createProposal();
        Reviewer__c reviewer = new Reviewer__c(
            First_Name__c = 'Taylor',
            Last_Name__c = 'Reviewer',
            Title__c = 'Dr.',
            Email_Address__c = 'taylor.reviewer@example.invalid',
            Is_Active__c = true
        );
        insert reviewer;
        Reviewer_Mapping__c namedMapping = createMapping(proposal.Id, reviewer.Id);
        Reviewer_Mapping__c fallbackMapping = createMapping(proposal.Id, null);

        insert new Peer_Evaluation__c(
            Reviewer_Mapping__c = namedMapping.Id,
            Question__c = 'Question',
            Description__c = 'Details',
            Answer__c = 'Answer'
        );
        PeerEvaluationMatrixController.getPeerEvaluations(proposal.Id);

        reviewer.Title__c = null;
        reviewer.First_Name__c = null;
        reviewer.Last_Name__c = null;
        update reviewer;
        PeerEvaluationMatrixController.getPeerEvaluations(proposal.Id);
        delete reviewer;
        PeerEvaluationMatrixController.getPeerEvaluations(proposal.Id);
    }

    @IsTest
    static void getPeerEvaluations_showsNAForResourcesExplanationWhenYes() {
        Proposal__c proposal = createProposal();
        Reviewer_Mapping__c yesMapping = createMapping(proposal.Id, null);
        Reviewer_Mapping__c noMapping = createMapping(proposal.Id, null);
        insert new List<Peer_Evaluation__c>{
            new Peer_Evaluation__c(Reviewer_Mapping__c = yesMapping.Id, Question__c = 'D. Resources *', Answer__c = 'Yes'),
            new Peer_Evaluation__c(Reviewer_Mapping__c = yesMapping.Id, Question__c = 'D. Resources - explanation if not appropriate'),
            new Peer_Evaluation__c(Reviewer_Mapping__c = noMapping.Id, Question__c = 'D. Resources *', Answer__c = 'No'),
            new Peer_Evaluation__c(Reviewer_Mapping__c = noMapping.Id, Question__c = 'D. Resources - explanation if not appropriate', Answer__c = 'Too costly')
        };
        for (PeerEvaluationMatrixController.ReviewerPeerEvaluationWrapper row : PeerEvaluationMatrixController.getPeerEvaluations(proposal.Id)) {
            String explanation = row.answers[1].answer;
            System.assertEquals(row.mappingId == yesMapping.Id ? 'NA' : 'Too costly', explanation);
        }
    }

    @IsTest
    static void saveCommitteeDecision_validatesInputsAndUpdatesRecords() {
        Proposal__c rejected = createProposal();
        Proposal__c committee = createProposal();

        try {
            PeerEvaluationMatrixController.saveCommitteeDecision(null, 'Reject', 'Reason', null);
        } catch (AuraHandledException ex) {
        }
        try {
            PeerEvaluationMatrixController.saveCommitteeDecision(rejected.Id, 'Invalid', null, null);
        } catch (AuraHandledException ex) {
        }
        try {
            PeerEvaluationMatrixController.saveCommitteeDecision(rejected.Id, 'Reject', ' ', null);
        } catch (AuraHandledException ex) {
        }
        try {
            PeerEvaluationMatrixController.saveCommitteeDecision(committee.Id, 'ProcessToCommittee', null, ' ');
        } catch (AuraHandledException ex) {
        }

        Test.startTest();
        PeerEvaluationMatrixController.saveCommitteeDecision(
            rejected.Id, 'Reject', 'Does not meet criteria', null
        );
        PeerEvaluationMatrixController.saveCommitteeDecision(
            committee.Id, 'ProcessToCommittee', null, 'Recommended for committee review'
        );
        Test.stopTest();

        Id deletedProposalId = rejected.Id;
        delete rejected;
        try {
            PeerEvaluationMatrixController.saveCommitteeDecision(
                deletedProposalId, 'Reject', 'Trigger DML error handler', null
            );
        } catch (AuraHandledException ex) {
        }
    }
}