@IsTest
private class InterviewProposalsByCommitteeAPITest {

    private static Yearly_Schemes__c createScheme() {
        Scheme__c scheme = new Scheme__c(is_Active__c = true);
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id, Is_Active__c = true);
        insert item;
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(Scheme_Items__c = item.Id, Is_Active__c = true);
        insert yearlyScheme;
        return yearlyScheme;
    }

    private static InterviewProposalsByCommitteeAPI.ResponseWrapper callApi(String committeeMasterId) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/interviewProposalsByCommittee';
        req.httpMethod = 'GET';
        if (committeeMasterId != null) {
            req.addParameter('committeeMasterId', committeeMasterId);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return InterviewProposalsByCommitteeAPI.getInterviewProposals();
    }

    @IsTest
    static void returnsDistinctInterviewProposalsWithApplicant() {
        Yearly_Schemes__c ys = createScheme();
        Committee_Master__c master = new Committee_Master__c();
        insert master;
        Committee_Member__c m1 = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = ys.Id);
        Committee_Member__c m2 = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = ys.Id);
        insert new List<Committee_Member__c>{ m1, m2 };

        Proposal__c interview = new Proposal__c(Yearly_Scheme__c = ys.Id, Project_Title__c = 'Interview proposal', Keywords__c = 'k');
        Proposal__c other = new Proposal__c(Yearly_Scheme__c = ys.Id, Project_Title__c = 'Other proposal', Keywords__c = 'k');
        insert new List<Proposal__c>{ interview, other };
        update new Proposal__c(Id = interview.Id, Proposal_Status__c = 'Interview');

        Contact applicant = new Contact(LastName = 'Applicant');
        insert applicant;
        insert new Applicant_Proposal_Association__c(Proposal__c = interview.Id, Contact__c = applicant.Id, Type__c = 'Applicant');

        Datetime start = Datetime.now().addDays(2);
        insert new Interview__c(Proposal__c = interview.Id, Start_Date_Time__c = start, End_Date_Time__c = start.addHours(1), Status__c = 'Upcoming');

        // The Interview proposal is on both members (must be returned once); the other one is not in Interview.
        insert new List<Proposal_Committee__c>{
            new Proposal_Committee__c(Committee_Member__c = m1.Id, Proposal__c = interview.Id),
            new Proposal_Committee__c(Committee_Member__c = m2.Id, Proposal__c = interview.Id),
            new Proposal_Committee__c(Committee_Member__c = m1.Id, Proposal__c = other.Id)
        };

        Test.startTest();
        InterviewProposalsByCommitteeAPI.ResponseWrapper res = callApi(master.Id);
        Test.stopTest();

        System.assertEquals(true, res.success);
        System.assertEquals(1, res.count);
        System.assertEquals(interview.Id, res.proposals[0].proposalRecordId);
        System.assertEquals('Interview proposal', res.proposals[0].projectTitle);
        System.assertEquals(1, res.proposals[0].applicants.size());
        System.assertEquals('Applicant', res.proposals[0].applicants[0].name);
        System.assertEquals(start, res.proposals[0].startDateTime);
        System.assertEquals(start.addHours(1), res.proposals[0].endDateTime);
        System.assertEquals('Upcoming', res.proposals[0].interviewStatus);
    }

    @IsTest
    static void returnsEmptyWhenMasterHasNoMembers() {
        Committee_Master__c master = new Committee_Master__c();
        insert master;
        InterviewProposalsByCommitteeAPI.ResponseWrapper res = callApi(master.Id);
        System.assertEquals(true, res.success);
        System.assertEquals(0, res.count);
    }

    @IsTest
    static void rejectsMissingOrWrongId() {
        System.assertEquals(false, callApi(null).success);
        System.assertEquals(false, callApi('not-an-id').success);
        Contact c = new Contact(LastName = 'x');
        insert c;
        InterviewProposalsByCommitteeAPI.ResponseWrapper res = callApi(c.Id);
        System.assertEquals(false, res.success);
        System.assertEquals(400, RestContext.response.statusCode);
    }
}