@IsTest
private class CollabDeclineNotifierTest {

    private class Sent {
        String to; String subject; String html;
    }

    // Keeps every email SES is asked to send so a test can check recipient, template wording and names.
    private class SesMock implements HttpCalloutMock {
        List<Sent> sent = new List<Sent>();
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> destination = (Map<String, Object>) body.get('Destination');
            Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
            Sent email = new Sent();
            email.to = String.valueOf(((List<Object>) destination.get('ToAddresses'))[0]);
            email.subject = String.valueOf(((Map<String, Object>) simple.get('Subject')).get('Data'));
            email.html = String.valueOf(((Map<String, Object>) ((Map<String, Object>) simple.get('Body')).get('Html')).get('Data'));
            sent.add(email);
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    // Isolated copies of the two templates, used only when the real ones are not visible to the test.
    private static void ensureTemplate(String developerName, String subject) {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = :developerName] == 0) {
            insert new EmailTemplate(
                Name = 'Decline test fixture ' + developerName, DeveloperName = developerName,
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = subject,
                HtmlValue = '<p>{{LeadPIName}} | {{InviteeName}} | {{SchemeName}} | {{Email}} | {{ProposalId}}</p>',
                Body = 'Test'
            );
        }
    }

    private static void ensureTemplates() {
        ensureTemplate('MCG_Team_PI_Invitation_Declined', 'Team PI Invitation Declined – {{ProposalId}}');
        ensureTemplate('CCG_CDG_Co_Investigator_Invitation_Declined', 'Co-Investigator Invitation Declined – {{ProposalId}}');
    }

    private static String initialStatus = 'Notified';

    // A proposal of the given scheme with a Team Lead PI and one invited member.
    private static Applicant_Proposal_Association__c createTeam(String recordType, String memberRole, Boolean leadHasEmail) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Proposal_Status__c = 'Draft', Application_Stages__c = 'Full'
        );
        insert proposal;
        Contact lead = new Contact(Title__c = 'Dr', FirstName = 'Lena', LastName = 'Leader',
            Email = leadHasEmail ? 'lead.pi@example.invalid' : null);
        Contact member = new Contact(Title__c = 'Prof.', FirstName = 'Ivan', LastName = 'Invitee', Email = 'invitee@example.invalid');
        insert new List<Contact>{lead, member};
        insert new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
            Notify_through_Email__c = false
        );
        Applicant_Proposal_Association__c invited = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = member.Id, Type__c = 'Applicant', PI_Role__c = memberRole,
            Notify_through_Email__c = false, Team_Participation_Status__c = initialStatus
        );
        insert invited;
        return invited;
    }

    private static SesMock changeStatus(Id recordId, String newStatus) {
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        update new Applicant_Proposal_Association__c(Id = recordId, Team_Participation_Status__c = newStatus);
        Test.stopTest();
        return mock;
    }

    @IsTest static void templateFollowsTheScheme() {
        System.assertEquals('MCG_Team_PI_Invitation_Declined', CollaborativeInvitationDeclineNotifier.templateFor('Multi_institutional_Collaborative_Grants_MCG'));
        System.assertEquals('CCG_CDG_Co_Investigator_Invitation_Declined', CollaborativeInvitationDeclineNotifier.templateFor('Catalytic_Collaborative_Grants_CCG'));
        System.assertEquals('CCG_CDG_Co_Investigator_Invitation_Declined', CollaborativeInvitationDeclineNotifier.templateFor('Career_Development_Grants_CDG'));
        System.assertEquals(null, CollaborativeInvitationDeclineNotifier.templateFor('Early_Career_Fellowship_Basic_ECF'));
    }

    @IsTest static void namesAreSalutationFirstNameLastName() {
        System.assertEquals('Dr Lena Leader', CollaborativeInvitationDeclineNotifier.fullName(new Contact(Title__c = 'Dr', FirstName = 'Lena', LastName = 'Leader')));
        System.assertEquals('Lena Leader', CollaborativeInvitationDeclineNotifier.fullName(new Contact(FirstName = 'Lena', LastName = 'Leader')));
    }

    @IsTest static void theSalutationComesFromTitleNotTheStandardSalutationField() {
        System.assertEquals('Lena Leader', CollaborativeInvitationDeclineNotifier.fullName(new Contact(Salutation = 'Mr.', FirstName = 'Lena', LastName = 'Leader')));
        System.assertEquals('Professor Lena Leader', CollaborativeInvitationDeclineNotifier.fullName(new Contact(Title__c = 'Professor', FirstName = 'Lena', LastName = 'Leader')));
    }

    @IsTest static void theOtherPlaceholderIsNotUsedAsATitle() {
        System.assertEquals('Lena Leader', CollaborativeInvitationDeclineNotifier.fullName(
            new Contact(Title__c = 'Other (not listed - please specify)', FirstName = 'Lena', LastName = 'Leader')));
    }

    @IsTest static void mcgTeamPIDeclineEmailsTheLeadWithTheTeamPITemplate() {
        ensureTemplates();
        Applicant_Proposal_Association__c invited = createTeam('Multi_institutional_Collaborative_Grants_MCG', 'Team PI', true);

        SesMock mock = changeStatus(invited.Id, 'Not Interested');
        System.assertEquals(1, mock.sent.size());
        System.assertEquals('lead.pi@example.invalid', mock.sent[0].to);
        System.assert(mock.sent[0].subject.startsWith('Team PI Invitation Declined'), mock.sent[0].subject);
        System.assert(mock.sent[0].html.contains('Dr Lena Leader'), 'Greeting uses Salutation, First name and Last name.');
        System.assert(mock.sent[0].html.contains('Prof. Ivan Invitee'), 'The invitee is named the same way.');
        System.assert(mock.sent[0].html.contains('invitee@example.invalid'), 'The invited email is shown.');
    }

    @IsTest static void ccgCoInvestigatorDeclineUsesTheCoInvestigatorTemplate() {
        ensureTemplates();
        Applicant_Proposal_Association__c invited = createTeam('Catalytic_Collaborative_Grants_CCG', 'Co-Investigator', true);

        SesMock mock = changeStatus(invited.Id, 'Not Interested');
        System.assertEquals(1, mock.sent.size());
        System.assertEquals('lead.pi@example.invalid', mock.sent[0].to);
        System.assert(mock.sent[0].subject.startsWith('Co-Investigator Invitation Declined'), mock.sent[0].subject);
    }

    @IsTest static void cdgCoInvestigatorDeclineUsesTheCoInvestigatorTemplate() {
        ensureTemplates();
        Applicant_Proposal_Association__c invited = createTeam('Career_Development_Grants_CDG', 'Co-Investigator', true);

        SesMock mock = changeStatus(invited.Id, 'Not Interested');
        System.assertEquals(1, mock.sent.size());
        System.assert(mock.sent[0].subject.startsWith('Co-Investigator Invitation Declined'), mock.sent[0].subject);
    }

    @IsTest static void anInviteeThatAcceptsOrIsIneligibleDoesNotEmailTheLead() {
        ensureTemplates();
        Applicant_Proposal_Association__c accepted = createTeam('Catalytic_Collaborative_Grants_CCG', 'Co-Investigator', true);
        System.assertEquals(0, changeStatus(accepted.Id, 'Accepted').sent.size());
    }

    @IsTest static void notEligibleIsNotADecline() {
        ensureTemplates();
        Applicant_Proposal_Association__c invited = createTeam('Multi_institutional_Collaborative_Grants_MCG', 'Team PI', true);
        System.assertEquals(0, changeStatus(invited.Id, 'Not Eligible').sent.size());
    }

    @IsTest static void savingAnAlreadyDeclinedInvitationAgainDoesNotEmailTwice() {
        ensureTemplates();
        initialStatus = 'Not Interested'; // created already declined
        Applicant_Proposal_Association__c invited = createTeam('Catalytic_Collaborative_Grants_CCG', 'Co-Investigator', true);

        // Already declined: saving the same status again is not a new decline.
        System.assertEquals(0, changeStatus(invited.Id, 'Not Interested').sent.size());
    }

    @IsTest static void theTeamLeadPIsOwnRecordNeverTriggersTheEmail() {
        ensureTemplates();
        createTeam('Catalytic_Collaborative_Grants_CCG', 'Co-Investigator', true);
        Applicant_Proposal_Association__c lead = [SELECT Id FROM Applicant_Proposal_Association__c WHERE PI_Role__c = 'Team Lead PI' LIMIT 1];
        System.assertEquals(0, changeStatus(lead.Id, 'Not Interested').sent.size());
    }

    @IsTest static void noEmailWhenTheLeadHasNoEmailAddress() {
        ensureTemplates();
        Applicant_Proposal_Association__c invited = createTeam('Multi_institutional_Collaborative_Grants_MCG', 'Team PI', false);

        System.assertEquals(0, changeStatus(invited.Id, 'Not Interested').sent.size());
        System.assertEquals('Not Interested', [SELECT Team_Participation_Status__c FROM Applicant_Proposal_Association__c WHERE Id = :invited.Id].Team_Participation_Status__c,
            'The decline itself is still saved.');
    }

    @IsTest static void otherSchemesAreNotAffected() {
        ensureTemplates();
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Proposal_Status__c = 'Draft', Application_Stages__c = 'Full'
        );
        insert proposal;
        Contact member = new Contact(FirstName = 'Other', LastName = 'Scheme', Email = 'other@example.invalid');
        insert member;
        Applicant_Proposal_Association__c record = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = member.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI',
            Notify_through_Email__c = false, Team_Participation_Status__c = 'Notified'
        );
        insert record;

        System.assertEquals(0, changeStatus(record.Id, 'Not Interested').sent.size());
    }
}