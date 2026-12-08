@IsTest
private class ProposalClosureEmailNotifierTest {

    private class Sent {
        String to; String html;
    }

    // Keeps only the closure emails.
    private class SesMock implements HttpCalloutMock {
        List<Sent> sent = new List<Sent>();
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
            String subject = String.valueOf(((Map<String, Object>) simple.get('Subject')).get('Data'));
            if (subject.startsWith('Closure of your proposal')) {
                Sent email = new Sent();
                email.to = String.valueOf(((List<Object>) ((Map<String, Object>) body.get('Destination')).get('ToAddresses'))[0]);
                email.html = String.valueOf(((Map<String, Object>) ((Map<String, Object>) simple.get('Body')).get('Html')).get('Data'));
                sent.add(email);
            }
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplate() {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'Proposal_Closure_Notification'] == 0) {
            insert new EmailTemplate(
                Name = 'Closure test fixture', DeveloperName = 'Proposal_Closure_Notification',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Closure of your proposal {{ProposalId}}',
                HtmlValue = '<p>{{Recipient_Name}} | {{SchemeName}} | {{ProposalId}} | {{ProjectTitle}} | {{ClosureDate}}</p>',
                Body = 'Test'
            );
        }
    }

    // A proposal of the given scheme with the given people.
    private static Proposal__c createProposal(String recordType, Boolean withCoordinator, Boolean withLead) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Project_Title__c = 'Closure test grant'
        );
        insert proposal;
        Contact coordinator = new Contact(Title__c = 'Dr', FirstName = 'Cora', LastName = 'Coordinator', Email = 'coordinator@example.invalid');
        Contact lead = new Contact(Title__c = 'Prof.', FirstName = 'Leo', LastName = 'Lead', Email = 'lead@example.invalid');
        Contact other = new Contact(FirstName = 'Tim', LastName = 'Teammate', Email = 'teammate@example.invalid');
        insert new List<Contact>{coordinator, lead, other};
        List<Applicant_Proposal_Association__c> team = new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = other.Id, Type__c = 'Applicant', Notify_through_Email__c = false)
        };
        if (withCoordinator) {
            team.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = coordinator.Id, Type__c = 'Applicant',
                Is_Coordinator__c = true, Notify_through_Email__c = false));
        }
        if (withLead) {
            team.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false));
        }
        insert team;
        return proposal;
    }

    private static SesMock changeStatus(Id proposalId, String status) {
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        update new Proposal__c(Id = proposalId, Proposal_Status__c = status);
        Test.stopTest();
        return mock;
    }

    @IsTest static void closingAFellowshipEmailsTheCoordinator() {
        ensureTemplate();
        SesMock mock = changeStatus(createProposal('Early_Career_Fellowship_Basic_ECF', true, false).Id, 'Closure');

        System.assertEquals(1, mock.sent.size(), 'Only the coordinator, not the other team member.');
        System.assertEquals('coordinator@example.invalid', mock.sent[0].to);
        System.assert(mock.sent[0].html.contains('Dr Cora Coordinator'));
        System.assert(mock.sent[0].html.contains([SELECT RecordType.Name FROM Proposal__c LIMIT 1].RecordType.Name), 'The scheme name follows the proposal.');
        System.assert(!mock.sent[0].html.contains('{{'), 'No placeholder may be left unmerged.');
    }

    @IsTest static void closingACollaborativeProposalEmailsTheTeamLeadPI() {
        ensureTemplate();
        SesMock mock = changeStatus(createProposal('Catalytic_Collaborative_Grants_CCG', false, true).Id, 'Closure');
        System.assertEquals(1, mock.sent.size());
        System.assertEquals('lead@example.invalid', mock.sent[0].to);
    }

    @IsTest static void aCoordinatorAndATeamLeadPIBothReceiveIt() {
        ensureTemplate();
        System.assertEquals(2, changeStatus(createProposal('Catalytic_Collaborative_Grants_CCG', true, true).Id, 'Closure').sent.size());
    }

    @IsTest static void otherStatusesSendNothing() {
        ensureTemplate();
        System.assertEquals(0, changeStatus(createProposal('Early_Career_Fellowship_Basic_ECF', true, false).Id, 'Monitor').sent.size());
    }

    @IsTest static void savingAClosedProposalAgainSendsNothing() {
        ensureTemplate();
        Proposal__c proposal = createProposal('Early_Career_Fellowship_Basic_ECF', true, false);
        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        update new Proposal__c(Id = proposal.Id, Proposal_Status__c = 'Closure');
        Test.stopTest();
        Integer jobsBefore = Limits.getQueueableJobs();
        update new Proposal__c(Id = proposal.Id, Project_Title__c = 'Renamed after closure');
        System.assertEquals(jobsBefore, Limits.getQueueableJobs(), 'No new email job while the status is unchanged.');
    }
}