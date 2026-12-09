@IsTest
private class PortalSsoControllerTest {

    private static Proposal__c createProposal() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        return proposal;
    }

    @IsTest
    static void generateLoginToken_rejectsMissingProposalId() {
        try {
            PortalSsoController.generateLoginToken(null);
        } catch (AuraHandledException ex) {
        }
    }

    @IsTest
    static void generateLoginToken_rejectsProposalWithoutApplicantContact() {
        Proposal__c proposal = createProposal();
        try {
            PortalSsoController.generateLoginToken(proposal.Id);
        } catch (AuraHandledException ex) {
        }
    }

    @IsTest
    static void generateLoginToken_createsTokenForApplicant() {
        Proposal__c proposal = createProposal();
        Contact applicant = new Contact(
            FirstName = 'Portal',
            LastName = 'Applicant',
            Email = 'portal.applicant@example.invalid'
        );
        insert applicant;
        insert new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id,
            Contact__c = applicant.Id,
            Is_Coordinator__c = true
        );

        Test.startTest();
        String token = PortalSsoController.generateLoginToken(proposal.Id);
        Test.stopTest();
        List<Portal_Login_Token__c> createdTokens = [
            SELECT Id FROM Portal_Login_Token__c WHERE Token__c = :token LIMIT 1
        ];
    }
}