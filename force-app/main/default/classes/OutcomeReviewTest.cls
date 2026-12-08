@isTest
private class OutcomeReviewTest {

    private class SesMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{}');
            return res;
        }
    }

    @testSetup
    static void setup() {
        Account acc = new Account(Name = 'Test Org');
        insert acc;
        Contact con = new Contact(LastName = 'Applicant', Email = 'applicant@test.com', AccountId = acc.Id);
        insert con;

        Scheme__c scheme = new Scheme__c();
        insert scheme;
        Scheme_Items__c schemeItem = new Scheme_Items__c(Name = 'Scheme Bio', Scheme__c = scheme.Id);
        insert schemeItem;
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(Scheme_Items__c = schemeItem.Id, Is_Active__c = true);
        insert yearlyScheme;

        // Review date already reached (start date 3 years + 1 day ago)
        Proposal__c due = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Due Proposal',
            Proposal_Status__c = 'Award',
            Requested_Start_Date__c = Date.today().addYears(-3).addDays(-1)
        );
        // Review date in 3 months -> applicant notice date was 3 months ago
        Proposal__c upcoming = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Upcoming Proposal',
            Proposal_Status__c = 'Award',
            Requested_Start_Date__c = Date.today().addYears(-3).addMonths(3)
        );
        // Past its review date but not awarded -> must be ignored by the job
        Proposal__c notAwarded = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Not Awarded Proposal',
            Proposal_Status__c = 'Draft',
            Requested_Start_Date__c = Date.today().addYears(-4)
        );
        insert new List<Proposal__c>{ due, upcoming, notAwarded };

        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = due.Id, Contact__c = con.Id, Is_Coordinator__c = true),
            new Applicant_Proposal_Association__c(Proposal__c = upcoming.Id, Contact__c = con.Id, Is_Coordinator__c = true)
        };

        Reviewer__c approvedReviewer = new Reviewer__c(
            First_Name__c = 'Alice', Last_Name__c = 'Smith', Email_Address__c = 'alice@test.com',
            Reviewer_Type__c = 'Ex-Grantee', Organisation__c = acc.Id
        );
        Reviewer__c rejectedReviewer = new Reviewer__c(
            First_Name__c = 'Bob', Last_Name__c = 'Jones', Email_Address__c = 'bob@test.com',
            Reviewer_Type__c = 'Ex-Grantee', Organisation__c = acc.Id
        );
        insert new List<Reviewer__c>{ approvedReviewer, rejectedReviewer };

        insert new List<Reviewer_Mapping__c>{
            new Reviewer_Mapping__c(Proposal__c = due.Id, Reviewer__c = approvedReviewer.Id, Grant_Member_Status__c = 'Approved'),
            new Reviewer_Mapping__c(Proposal__c = due.Id, Reviewer__c = rejectedReviewer.Id, Grant_Member_Status__c = 'Rejected')
        };
    }

    private static Proposal__c proposal(String title) {
        return [
            SELECT Id, Outcome_Review_Status__c, Outcome_Review_Date__c, Outcome_Notification_Review_Date__c,
                   Outcome_Applicant_Notified_Date__c
            FROM Proposal__c WHERE Project_Title__c = :title
        ];
    }

    private static Reviewer_Mapping__c mapping(String reviewerEmail) {
        return [
            SELECT Id, Reviewer__c, Outcome_Review_Status__c, Outcome_Review_Comments__c,
                   Outcome_Review_Recommendation__c, Outcome_Review_Submitted_Date__c
            FROM Reviewer_Mapping__c WHERE Reviewer__r.Email_Address__c = :reviewerEmail
        ];
    }

    @isTest
    static void formulaDates() {
        Proposal__c due = proposal('Due Proposal');
        System.assertEquals(Date.today().addYears(-3).addDays(-1).addMonths(36), due.Outcome_Review_Date__c);
        System.assertEquals(due.Outcome_Review_Date__c.addMonths(-6), due.Outcome_Notification_Review_Date__c);
    }

    @isTest
    static void schedulerInitiatesDueProposalsAndApprovedMappingsOnly() {
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        OutcomeReviewScheduler.run();
        Test.stopTest();

        System.assertEquals('Initiate', proposal('Due Proposal').Outcome_Review_Status__c);
        System.assertNotEquals('Initiate', proposal('Upcoming Proposal').Outcome_Review_Status__c);
        System.assertNotEquals('Initiate', proposal('Not Awarded Proposal').Outcome_Review_Status__c);
        System.assertEquals('Initiate', mapping('alice@test.com').Outcome_Review_Status__c);
        System.assertEquals(null, mapping('bob@test.com').Outcome_Review_Status__c, 'Rejected mapping must not be initiated');

        Reviewer_Mapping__c approved = mapping('alice@test.com');
        System.assertEquals(1, [SELECT COUNT() FROM Notification__c WHERE Reviewer_Mapping__c = :approved.Id]);
    }

    @isTest
    static void schedulerNotifiesApplicantOnce() {
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        OutcomeReviewScheduler.run();
        Test.stopTest();

        Proposal__c upcoming = proposal('Upcoming Proposal');
        System.assertEquals(Date.today(), upcoming.Outcome_Applicant_Notified_Date__c);
        Integer firstRun = [SELECT COUNT() FROM Notification__c WHERE Title__c = 'Upcoming Outcome Review'];
        System.assertEquals(1, firstRun);

        OutcomeReviewScheduler.run();
        System.assertEquals(firstRun, [SELECT COUNT() FROM Notification__c WHERE Title__c = 'Upcoming Outcome Review'],
            'Second run must not re-notify');
        // The due proposal's review date has passed, so it gets no 6-months-ahead notice
        System.assertEquals(null, proposal('Due Proposal').Outcome_Applicant_Notified_Date__c);
    }

    @isTest
    static void schedulableExecutes() {
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        System.schedule('Outcome Review Test Job', '0 0 6 * * ?', new OutcomeReviewScheduler());
        Test.stopTest();
        System.assert(true);
    }

    private static OutcomeReviewAPI.SubmitResponse submit(Map<String, Object> payload) {
        RestRequest req = new RestRequest();
        req.requestURI = '/services/apexrest/outcomeReview';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(JSON.serialize(payload));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return OutcomeReviewAPI.submitOutcomeReview();
    }

    @isTest
    static void apiListAndSubmit() {
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        OutcomeReviewScheduler.run();
        Test.stopTest();

        Reviewer_Mapping__c rm = mapping('alice@test.com');

        RestRequest getReq = new RestRequest();
        getReq.requestURI = '/services/apexrest/outcomeReview';
        getReq.httpMethod = 'GET';
        getReq.params.put('reviewerId', rm.Reviewer__c);
        RestContext.request = getReq;
        RestContext.response = new RestResponse();
        OutcomeReviewAPI.ListResponse listed = OutcomeReviewAPI.getOutcomeReviews();
        System.assertEquals(true, listed.success);
        System.assertEquals(1, listed.reviews.size());
        System.assertEquals('Initiate', listed.reviews[0].status);

        Map<String, Object> good = new Map<String, Object>{
            'reviewerId' => rm.Reviewer__c, 'reviewerMappingId' => rm.Id,
            'recommendation' => 'On-Track', 'comments' => 'Outcomes are on track.'
        };

        // validation failures leave the mapping untouched
        System.assertEquals(false, submit(new Map<String, Object>{
            'reviewerId' => rm.Reviewer__c, 'reviewerMappingId' => rm.Id, 'recommendation' => 'Bogus', 'comments' => 'x'
        }).success);
        System.assertEquals(false, submit(new Map<String, Object>{
            'reviewerId' => rm.Reviewer__c, 'reviewerMappingId' => rm.Id, 'recommendation' => 'On-Track', 'comments' => ''
        }).success);
        System.assertEquals(false, submit(new Map<String, Object>{
            'reviewerId' => mapping('bob@test.com').Reviewer__c, 'reviewerMappingId' => rm.Id,
            'recommendation' => 'On-Track', 'comments' => 'x'
        }).success, 'A different reviewer must not be able to submit');
        System.assertEquals(false, submit(new Map<String, Object>{ 'reviewerId' => rm.Reviewer__c }).success);

        System.assertEquals(true, submit(good).success);
        Reviewer_Mapping__c after = mapping('alice@test.com');
        System.assertEquals('Reviewed', after.Outcome_Review_Status__c);
        System.assertEquals('On-Track', after.Outcome_Review_Recommendation__c);
        System.assertEquals(Date.today(), after.Outcome_Review_Submitted_Date__c);

        System.assertEquals(false, submit(good).success, 'Already-reviewed mapping cannot be resubmitted');
    }

    @isTest
    static void outcomesApiChecksAccessAndReturnsOutcomes() {
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Proposal__c due = proposal('Due Proposal');
        insert new Outcomes__c(Proposal__c = due.Id, Type__c = 'Publications', Title_of_the_Paper__c = 'A paper');

        // Not initiated yet -> no access
        Reviewer_Mapping__c rm = mapping('alice@test.com');
        System.assertEquals(false, callOutcomes(rm.Reviewer__c, rm.Id).success);

        Test.startTest();
        OutcomeReviewScheduler.run();
        Test.stopTest();

        OutcomeReviewOutcomesAPI.OutcomeReviewOutcomesResponse ok = callOutcomes(rm.Reviewer__c, rm.Id);
        System.assertEquals(true, ok.success, ok.message);
        System.assertEquals(1, ok.outcomes.size());
        System.assertEquals('Publications', ok.outcomes[0].outcomeCategory);
        System.assertEquals('Initiate', ok.review.status);

        System.assertEquals(false, callOutcomes(mapping('bob@test.com').Reviewer__c, rm.Id).success,
            'Another reviewer must not see these outcomes');
        System.assertEquals(false, callOutcomes(rm.Reviewer__c, null).success);
    }

    private static OutcomeReviewOutcomesAPI.OutcomeReviewOutcomesResponse callOutcomes(Id reviewerId, Id mappingId) {
        RestRequest req = new RestRequest();
        req.requestURI = '/services/apexrest/outcomeReviewOutcomes';
        req.httpMethod = 'GET';
        if (reviewerId != null) {
            req.params.put('reviewerId', reviewerId);
        }
        if (mappingId != null) {
            req.params.put('reviewerMappingId', mappingId);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return OutcomeReviewOutcomesAPI.getOutcomes();
    }

    @isTest
    static void reviewedCreatesTaskAndNotificationForGrantsTeam() {
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Proposal__c due = proposal('Due Proposal');

        // The current user is a Grants Team Member of this proposal
        Yearly_Schemes__c scheme = [SELECT Id FROM Yearly_Schemes__c LIMIT 1];
        Grants_Team_Members__c member = new Grants_Team_Members__c(User__c = UserInfo.getUserId(), Yearly_Scheme__c = scheme.Id);
        insert member;
        insert new Grants_Team_Response__c(Proposal__c = due.Id, Grants_Team_Members__c = member.Id);

        Test.startTest();
        OutcomeReviewScheduler.run();
        System.assertEquals(0, [SELECT COUNT() FROM Task WHERE WhatId = :due.Id AND Subject LIKE 'Outcome review submitted%'],
            'Initiate alone must not create the Reviewed task');

        Reviewer_Mapping__c rm = mapping('alice@test.com');
        update new Reviewer_Mapping__c(
            Id = rm.Id,
            Outcome_Review_Status__c = 'Reviewed',
            Outcome_Review_Recommendation__c = 'Off-Track'
        );
        Test.stopTest();

        List<Task> tasks = [
            SELECT OwnerId, WhatId, Subject, Description
            FROM Task WHERE WhatId = :due.Id AND Subject LIKE 'Outcome review submitted%'
        ];
        System.assertEquals(1, tasks.size());
        System.assertEquals(UserInfo.getUserId(), tasks[0].OwnerId);
        System.assert(tasks[0].Description.contains('Off-Track'));
    }
}