@IsTest
private class AlternateInvitationAPITest {
    private static final String TOKEN = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';

    @TestSetup static void fixtures() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture'); insert as system year;
        Id mcg = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        Proposal__c proposal = new Proposal__c(RecordTypeId = mcg, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full', Yearly_Scheme__c = year.Id, Project_Title__c = 'Alternate API fixture'); insert as system proposal;
        Account institution = new Account(Name = 'Alternate API institution', Organization_Status__c = 'Listed'); insert as system institution;
        Contact piContact = new Contact(LastName = 'PI Fixture', AccountId = institution.Id, Email = 'pi@example.invalid');
        Contact alternate = new Contact(FirstName = 'Test', LastName = 'AlternateApiFixture', AccountId = institution.Id, Email = 'alternate@example.invalid');
        insert as system new List<Contact>{piContact, alternate};
        Applicant_Proposal_Association__c pi = new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = piContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false); insert as system pi;
        Additional_Partcipant__c row = new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Alternate PI', Contact__c = alternate.Id, Applicant_Proposal_Association__c = pi.Id,
            First_Name__c = 'Test', Last_Name__c = 'AlternateApiFixture', Email__c = 'alternate@example.invalid', Notify_through_Email__c = false, Re_Notify_Count__c = 0);
        insert as system row;
    }
    private static Additional_Partcipant__c member() {
        return [SELECT Id, Proposal__c, Contact__c, Email__c, Participation_Status__c FROM Additional_Partcipant__c WHERE Last_Name__c = 'AlternateApiFixture' LIMIT 1];
    }
    // Same state the notification job leaves after a successful send.
    private static Additional_Partcipant__c invited(Datetime expires) {
        Additional_Partcipant__c row = member();
        update as system new Additional_Partcipant__c(Id = row.Id, Notify_through_Email__c = true, Participation_Status__c = 'Invited', Invite_Send_AT__c = System.now(),
            Invitation_Expires_At__c = expires, Invitation_Token_Hash__c = MCGAlternateNotificationJob.digest(TOKEN, row));
        return row;
    }
    private static AlternateInvitationAPI.Response get(Id id, String token) {
        RestContext.request = new RestRequest(); RestContext.response = new RestResponse();
        RestContext.request.params.put('participantId', id); RestContext.request.params.put('token', token);
        return AlternateInvitationAPI.load();
    }
    private static AlternateInvitationAPI.Response post(Id id, String token, String action) {
        RestContext.request = new RestRequest(); RestContext.response = new RestResponse();
        RestContext.request.requestBody = Blob.valueOf(JSON.serialize(new Map<String, Object>{'participantId' => id, 'token' => token, 'action' => action}));
        return AlternateInvitationAPI.respond();
    }

    @IsTest static void validLinkShowsDetailsAndAllowsOneAnswer() {
        Additional_Partcipant__c row = invited(System.now().addDays(5));
        AlternateInvitationAPI.Response loaded = get(row.Id, TOKEN);
        System.assertEquals(true, loaded.success); System.assertEquals(true, loaded.canRespond); System.assertEquals('Invited', loaded.participationStatus);
        System.assertEquals('Alternate API institution', loaded.piInstitution); System.assertEquals('Alternate API fixture', loaded.projectTitle); System.assertEquals('mcg', loaded.scheme);
        System.assertEquals('PI Fixture', loaded.leadPIName);
        System.assertEquals(new List<String>{'PI Fixture'}, loaded.piNames); System.assertEquals(new List<String>{'Alternate API institution'}, loaded.hostInstitutions);
        AlternateInvitationAPI.Response answered = post(row.Id, TOKEN, 'reject');
        System.assertEquals(true, answered.success); System.assertEquals('Rejected', member().Participation_Status__c); System.assertEquals(false, answered.canRespond);
        // The link cannot be reused to change the answer.
        AlternateInvitationAPI.Response again = post(row.Id, TOKEN, 'accept');
        System.assertEquals(false, again.success); System.assertEquals(400, RestContext.response.statusCode); System.assertEquals('Rejected', member().Participation_Status__c);
        AlternateInvitationAPI.Response viewed = get(row.Id, TOKEN);
        System.assertEquals(true, viewed.success); System.assertEquals(false, viewed.canRespond); System.assertEquals('Rejected', viewed.participationStatus);
    }
    @IsTest static void allPisAndDistinctInstitutionsAreReturnedLeadFirst() {
        Additional_Partcipant__c row = invited(System.now().addDays(5));
        Account other = new Account(Name = 'Second institution'); insert as system other;
        Contact second = new Contact(LastName = 'Second PI', AccountId = other.Id, Email = 'second@example.invalid'); insert as system second;
        insert as system new Applicant_Proposal_Association__c(Proposal__c = row.Proposal__c, Contact__c = second.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI');
        AlternateInvitationAPI.Response loaded = get(row.Id, TOKEN);
        System.assertEquals(new List<String>{'PI Fixture', 'Second PI'}, loaded.piNames);
        System.assertEquals(new List<String>{'Alternate API institution', 'Second institution'}, loaded.hostInstitutions);
        // pis: one entry per person, lead first, each with its own institution (the lead also added as a Team PI is not repeated).
        insert as system new Applicant_Proposal_Association__c(Proposal__c = row.Proposal__c, Contact__c = [SELECT Contact__c FROM Applicant_Proposal_Association__c WHERE Proposal__c = :row.Proposal__c AND PI_Role__c = 'Team Lead PI'].Contact__c, Type__c = 'Applicant', PI_Role__c = 'Team PI');
        List<AlternateInvitationAPI.Pi> pis = get(row.Id, TOKEN).pis;
        System.assertEquals(2, pis.size());
        System.assertEquals('PI Fixture', pis[0].name); System.assertEquals('Alternate API institution', pis[0].institution); System.assertEquals(true, pis[0].isLead);
        System.assertEquals('Second PI', pis[1].name); System.assertEquals('Second institution', pis[1].institution); System.assertEquals(false, pis[1].isLead);
    }
    @IsTest static void acceptRecordsAccepted() {
        Additional_Partcipant__c row = invited(System.now().addDays(5));
        System.assertEquals(true, post(row.Id, TOKEN, 'accept').success); System.assertEquals('Accepted', member().Participation_Status__c);
    }
    @IsTest static void expiredLinkIsRejected() {
        Additional_Partcipant__c row = invited(System.now().addMinutes(-1));
        System.assertEquals(false, get(row.Id, TOKEN).success);
        System.assertEquals(false, post(row.Id, TOKEN, 'accept').success); System.assertEquals('Invited', member().Participation_Status__c);
    }
    @IsTest static void wrongOrReplacedTokenIsRejected() {
        Additional_Partcipant__c row = invited(System.now().addDays(5));
        System.assertEquals(false, get(row.Id, TOKEN.reverse()).success);
        System.assertEquals(false, get(row.Id, 'short').success);
        System.assertEquals(false, get(null, TOKEN).success);
        // A reminder stores a new hash, so the old token stops working.
        update as system new Additional_Partcipant__c(Id = row.Id, Invitation_Token_Hash__c = MCGAlternateNotificationJob.digest(TOKEN.reverse(), row));
        System.assertEquals(false, post(row.Id, TOKEN, 'accept').success);
        System.assertEquals(true, post(row.Id, TOKEN.reverse(), 'accept').success);
    }
    @IsTest static void invalidActionAndSubmittedProposalAreRejected() {
        Additional_Partcipant__c row = invited(System.now().addDays(5));
        System.assertEquals(false, post(row.Id, TOKEN, 'maybe').success);
        System.assertEquals('Invited', member().Participation_Status__c);
        update as system new Proposal__c(Id = row.Proposal__c, Proposal_Status__c = 'Peer_Eligibility_Check');
        AlternateInvitationAPI.Response submitted = get(row.Id, TOKEN);
        System.assertEquals(true, submitted.success); System.assertEquals(false, submitted.canRespond);
        System.assertEquals(false, post(row.Id, TOKEN, 'accept').success); System.assertEquals('Invited', member().Participation_Status__c);
    }
    // Submitted application whose Lead PI has this Full-stage section.
    private static Additional_Partcipant__c submitted(String sectionName, String reopenStatus) {
        Additional_Partcipant__c row = invited(System.now().addDays(5));
        update as system new Proposal__c(Id = row.Proposal__c, Proposal_Status__c = 'Peer_Eligibility_Check');
        Id lead = [SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c = :row.Proposal__c AND PI_Role__c = 'Team Lead PI'].Id;
        insert as system new Scheme_Section__c(Applicant_Proposal_Association__c = lead, Section_Name__c = sectionName, Application_Stages__c = 'Full', Reopen_Status__c = reopenStatus);
        return row;
    }
    private static void assertAnswered(String sectionName) {
        Additional_Partcipant__c row = submitted(sectionName, 'Reopen');
        Test.startTest();
        System.assertEquals(true, get(row.Id, TOKEN).canRespond);
        System.assertEquals(true, post(row.Id, TOKEN, 'accept').success); System.assertEquals('Accepted', member().Participation_Status__c);
        // Still single-use while reopened.
        System.assertEquals(false, post(row.Id, TOKEN, 'reject').success); System.assertEquals('Accepted', member().Participation_Status__c);
        Test.stopTest();
    }
    private static void assertRefused(String sectionName, String reopenStatus) {
        Additional_Partcipant__c row = submitted(sectionName, reopenStatus);
        Test.startTest();
        System.assertEquals(false, get(row.Id, TOKEN).canRespond);
        System.assertEquals(false, post(row.Id, TOKEN, 'accept').success); System.assertEquals('Invited', member().Participation_Status__c);
        Test.stopTest();
    }
    @IsTest static void reopenedOtherRolesAllowsAnswerAfterSubmission() { assertAnswered('Other Roles'); }
    @IsTest static void reopenedAdditionalRoleAllowsAnswerAfterSubmission() { assertAnswered('Additional Role'); }
    @IsTest static void sectionNotReopenedDoesNotAllowAnswer() { assertRefused('Other Roles', null); }
    @IsTest static void closedSectionDoesNotAllowAnswer() { assertRefused('Other Roles', 'Closed'); }
    @IsTest static void anotherReopenedSectionDoesNotAllowAnswer() { assertRefused('Collaboration', 'Reopen'); }
    @IsTest static void changedContactEmailInvalidatesLink() {
        Additional_Partcipant__c row = invited(System.now().addDays(5));
        update as system new Additional_Partcipant__c(Id = row.Id, Email__c = 'other@example.invalid');
        System.assertEquals(false, get(row.Id, TOKEN).success);
    }
}