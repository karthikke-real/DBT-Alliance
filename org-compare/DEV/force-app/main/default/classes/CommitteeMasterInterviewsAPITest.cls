@IsTest
private class CommitteeMasterInterviewsAPITest {

    private static void setRequest(String committeeMasterId) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/getCommitteeMasterInterviews';
        req.httpMethod = 'GET';
        if (committeeMasterId != null) {
            req.addParameter('committeeMasterId', committeeMasterId);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
    }

    @TestSetup
    static void setup() {
        Committee_Master__c master = new Committee_Master__c(
            First_Name__c = 'Asha', Last_Name__c = 'Rao'
        );
        insert master;

        Committee_Member__c member = new Committee_Member__c(Committee_Master__c = master.Id);
        insert member;

        Yearly_Schemes__c scheme = new Yearly_Schemes__c();
        insert scheme;

        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;

        Proposal_Committee__c pc = new Proposal_Committee__c(
            Proposal__c = proposal.Id, Committee_Member__c = member.Id, Type__c = 'DCM'
        );
        insert pc;

        Interview__c interview = new Interview__c(
            Proposal__c = proposal.Id,
            Start_Date_Time__c = Datetime.now().addDays(1),
            Status__c = 'Upcoming'
        );
        insert interview;

        insert new Proposal_Committee_Interview_Evaluation__c(
            Interview__c = interview.Id, Proposal_Committee__c = pc.Id
        );

        Contact coordinator = new Contact(FirstName = 'Ravi', LastName = 'Kumar');
        Contact coApplicant = new Contact(FirstName = 'Meera', LastName = 'Nair');
        insert new List<Contact>{ coordinator, coApplicant };

        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(
                Proposal__c = proposal.Id, Contact__c = coApplicant.Id, Is_Coordinator__c = false
            ),
            new Applicant_Proposal_Association__c(
                Proposal__c = proposal.Id, Contact__c = coordinator.Id, Is_Coordinator__c = true
            )
        };
    }

    @IsTest
    static void returnsInterviewsWithCoordinatorApplicantName() {
        Committee_Master__c master = [SELECT Id FROM Committee_Master__c LIMIT 1];

        Test.startTest();
        setRequest(master.Id);
        CommitteeMasterInterviewsAPI.ResponseWrapper res = CommitteeMasterInterviewsAPI.getInterviews();
        Test.stopTest();

        Assert.isTrue(res.success, 'Expected a successful response.');
        Assert.areEqual(1, res.totalSize, 'One interview evaluation expected.');

        CommitteeMasterInterviewsAPI.InterviewRow row = res.interviews[0];
        Assert.areEqual('Ravi Kumar', row.applicantName, 'Coordinator applicant should win.');
        Assert.areEqual('Upcoming', row.interviewStatus, 'Interview status should flow through.');
        Assert.isNotNull(row.proposalId, 'Proposal Id should be populated.');
        Assert.areEqual('Asha', row.committeeMemberFirstName, 'Committee Master first name expected.');
    }

    @IsTest
    static void missingParameterReturnsError() {
        Test.startTest();
        setRequest(null);
        CommitteeMasterInterviewsAPI.ResponseWrapper res = CommitteeMasterInterviewsAPI.getInterviews();
        Test.stopTest();

        Assert.isFalse(res.success, 'Missing parameter should fail.');
        Assert.areEqual('Missing required parameter: committeeMasterId', res.message);
    }

    @IsTest
    static void invalidIdReturnsError() {
        Test.startTest();
        setRequest('not-an-id');
        CommitteeMasterInterviewsAPI.ResponseWrapper res = CommitteeMasterInterviewsAPI.getInterviews();
        Test.stopTest();

        Assert.isFalse(res.success, 'Invalid Id should fail.');
        Assert.areEqual('Invalid committeeMasterId.', res.message);
    }

    @IsTest
    static void unknownMasterReturnsEmptyList() {
        Committee_Master__c orphan = new Committee_Master__c(First_Name__c = 'No', Last_Name__c = 'Interviews');
        insert orphan;

        Test.startTest();
        setRequest(orphan.Id);
        CommitteeMasterInterviewsAPI.ResponseWrapper res = CommitteeMasterInterviewsAPI.getInterviews();
        Test.stopTest();

        Assert.isTrue(res.success, 'Empty result is still a success.');
        Assert.areEqual(0, res.totalSize, 'No interviews expected.');
        Assert.areEqual('No interviews found.', res.message);
    }
}