@IsTest
private class QuarterReportEmailNotifierTest {

    private class Sent {
        String to; String subject; String html;
    }

    // Keeps only the acknowledgement emails.
    private class SesMock implements HttpCalloutMock {
        List<Sent> sent = new List<Sent>();
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
            Sent email = new Sent();
            email.to = String.valueOf(((List<Object>) ((Map<String, Object>) body.get('Destination')).get('ToAddresses'))[0]);
            email.subject = String.valueOf(((Map<String, Object>) simple.get('Subject')).get('Data'));
            email.html = String.valueOf(((Map<String, Object>) ((Map<String, Object>) simple.get('Body')).get('Html')).get('Data'));
            if (email.subject.startsWith('Report submission acknowledgement')) {
                sent.add(email);
            }
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplate() {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'Report_Submission_Acknowledgement'] == 0) {
            insert new EmailTemplate(
                Name = 'Report acknowledgement test fixture', DeveloperName = 'Report_Submission_Acknowledgement',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Report submission acknowledgement {{ProposalId}}',
                HtmlValue = '<p>{{Recipient_Name}} | {{SchemeName}} | {{ProposalId}} | {{ProjectTitle}} | {{QuarterLabel}} | {{ReportPeriod}} | {{SubmittedOn}}</p>',
                Body = 'Test'
            );
        }
    }

    // A grant with a coordinator, a Team Lead PI and one ordinary Team PI, and one quarter.
    private static Quarter__c createQuarter() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Report test grant'
        );
        insert proposal;
        Contact coordinator = new Contact(Title__c = 'Dr', FirstName = 'Cora', LastName = 'Coordinator', Email = 'coordinator@example.invalid');
        Contact lead = new Contact(Title__c = 'Prof.', FirstName = 'Leo', LastName = 'Lead', Email = 'lead@example.invalid');
        Contact other = new Contact(FirstName = 'Tim', LastName = 'Teammate', Email = 'teammate@example.invalid');
        insert new List<Contact>{coordinator, lead, other};
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = coordinator.Id, Type__c = 'Applicant',
                Is_Coordinator__c = true, Notify_through_Email__c = false),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = other.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team PI', Notify_through_Email__c = false)
        };
        Yearly_Installments__c year = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 100000, Active_Status__c = true,
            Yearly_Installment_Start_Date__c = Date.newInstance(2026, 4, 1), Yearly_Installment_End_Date__c = Date.newInstance(2027, 3, 31)
        );
        insert year;
        Quarter__c quarter = new Quarter__c(
            Yearly_Installment__c = year.Id, Proposal__c = proposal.Id, Quarter_Number__c = 1, FY_Quarter__c = 'Q1', Financial_Year__c = '2026-27',
            Period_Start_Date__c = Date.newInstance(2026, 4, 1), Period_End_Date__c = Date.newInstance(2026, 6, 30)
        );
        insert quarter;
        return quarter;
    }

    private static SesMock changeStatus(Id quarterId, String status) {
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        update new Quarter__c(Id = quarterId, Report_Status__c = status,
            Report_Submitted_On__c = Datetime.newInstanceGmt(2026, 7, 5, 6, 0, 0));
        Test.stopTest();
        return mock;
    }

    @IsTest static void submittingTheReportAcknowledgesTheCoordinatorAndTheTeamLeadPI() {
        ensureTemplate();
        SesMock mock = changeStatus(createQuarter().Id, 'Submitted');

        System.assertEquals(2, mock.sent.size());
        Set<String> to = new Set<String>{mock.sent[0].to, mock.sent[1].to};
        System.assertEquals(new Set<String>{'coordinator@example.invalid', 'lead@example.invalid'}, to, 'The ordinary Team PI is not emailed.');
        String schemeName = [SELECT RecordType.Name FROM Proposal__c LIMIT 1].RecordType.Name;
        for (Sent email : mock.sent) {
            System.assert(email.html.contains(schemeName), 'The scheme name follows the proposal.');
            System.assert(email.html.contains('Q1 (2026-27)'), email.html);
            System.assert(email.html.contains('01 April 2026 to 30 June 2026'), 'The reporting period is shown.');
            System.assert(email.html.contains('05 July 2026'), 'The submission date is shown.');
            System.assert(!email.html.contains('{{'), 'No placeholder may be left unmerged.');
        }
    }

    @IsTest static void anApprovedOrReturnedReportSendsNoAcknowledgement() {
        ensureTemplate();
        System.assertEquals(0, changeStatus(createQuarter().Id, 'Approved').sent.size());
    }

    @IsTest static void savingASubmittedQuarterAgainSendsNothing() {
        ensureTemplate();
        Quarter__c quarter = createQuarter();
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        update new Quarter__c(Id = quarter.Id, Report_Status__c = 'Submitted');
        Test.stopTest();
        Integer jobsBefore = Limits.getQueueableJobs();
        update new Quarter__c(Id = quarter.Id, Financial_Year__c = '2026-28');
        System.assertEquals(jobsBefore, Limits.getQueueableJobs(), 'No new email job while the status is unchanged.');
    }

    @IsTest static void quarterLabelsFallBackSensibly() {
        System.assertEquals('Q2 (2026-27)', QuarterReportEmailNotifier.quarterLabel(new Quarter__c(FY_Quarter__c = 'Q2', Financial_Year__c = '2026-27')));
        System.assertEquals('Quarter 3', QuarterReportEmailNotifier.quarterLabel(new Quarter__c(Quarter_Number__c = 3)));
    }
}