// Award "Send Email" pre-filled recipients: Collaborative Grants use To = Team Lead PI, CC = everyone else.
@IsTest
private class CollabAwardEmailDefaultsTest {

    private static Id createProposal(String recordType, Boolean leadHasEmail) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Project_Title__c = 'Award email test');
        insert proposal;
        Contact coordinator = new Contact(FirstName = 'Cora', LastName = 'Award', Email = 'coordinator@example.invalid');
        Contact lead = new Contact(FirstName = 'Leo', LastName = 'Award', Email = leadHasEmail ? 'lead@example.invalid' : null);
        Contact first = new Contact(FirstName = 'Tia', LastName = 'Award', Email = 'member1@example.invalid');
        Contact second = new Contact(FirstName = 'Tom', LastName = 'Award', Email = 'member2@example.invalid');
        Contact noEmail = new Contact(FirstName = 'Nia', LastName = 'Award');
        insert new List<Contact>{ coordinator, lead, first, second, noEmail };
        List<Applicant_Proposal_Association__c> team = new List<Applicant_Proposal_Association__c>();
        for (Contact person : new List<Contact>{ coordinator, lead, first, second, noEmail }) {
            team.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = person.Id, Type__c = 'Applicant',
                Is_Coordinator__c = person.Id == coordinator.Id, PI_Role__c = person.Id == lead.Id ? 'Team Lead PI' : null,
                Notify_through_Email__c = false));
        }
        insert team;
        return proposal.Id;
    }

    private static Set<String> addresses(String joined) {
        return String.isBlank(joined) ? new Set<String>() : new Set<String>(joined.split(', '));
    }

    private static void assertCollaborative(String recordType) {
        SendAwardEmailController.EmailDefaults defaults = SendAwardEmailController.getEmailDefaults(createProposal(recordType, true));
        System.assertEquals('lead@example.invalid', defaults.toAddress);
        System.assertEquals(new Set<String>{ 'coordinator@example.invalid', 'member1@example.invalid', 'member2@example.invalid' },
            addresses(defaults.ccAddress));
        System.assert(defaults.body.contains('Dear Leo Award'), defaults.body);
    }

    @IsTest static void mcg() { assertCollaborative('Multi_institutional_Collaborative_Grants_MCG'); }
    @IsTest static void ccg() { assertCollaborative('Catalytic_Collaborative_Grants_CCG'); }
    @IsTest static void cdg() { assertCollaborative('Career_Development_Grants_CDG'); }

    @IsTest static void withoutALeadEmailToIsLeftBlank() {
        SendAwardEmailController.EmailDefaults defaults =
            SendAwardEmailController.getEmailDefaults(createProposal('Multi_institutional_Collaborative_Grants_MCG', false));
        System.assertEquals(null, defaults.toAddress);
        System.assertEquals(3, addresses(defaults.ccAddress).size());
    }

    @IsTest static void aFellowshipIsUnchanged() {
        SendAwardEmailController.EmailDefaults defaults =
            SendAwardEmailController.getEmailDefaults(createProposal('Early_Career_Fellowship_Basic_ECF', true));
        System.assertEquals('coordinator@example.invalid', defaults.toAddress);
        System.assertEquals(null, defaults.ccAddress);
    }
}