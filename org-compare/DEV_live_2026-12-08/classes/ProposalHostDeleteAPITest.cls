@IsTest
private class ProposalHostDeleteAPITest {

    private static Applicant_Host_Association__c setup(String role) {
        Account host = new Account(Name = 'Host Institute');
        insert host;
        Contact applicant = new Contact(FirstName = 'Host', LastName = 'Applicant', Email = 'host.applicant@example.invalid', AccountId = host.Id);
        Contact participant = new Contact(FirstName = 'Host', LastName = 'Participant', Email = 'host.participant@example.invalid', AccountId = host.Id);
        insert new List<Contact>{ applicant, participant };
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Draft');
        insert proposal;
        Applicant_Host_Association__c aha = new Applicant_Host_Association__c(Applicant__c = applicant.Id, Host__c = host.Id, Proposal__c = proposal.Id);
        insert aha;
        if (role != null) {
            insert new Proposal_Participant_Association__c(Proposal__c = proposal.Id, Participant__c = participant.Id, Roles__c = role);
        }
        return aha;
    }

    private static ProposalHostDeleteAPI.ResponseWrapper call(String body) {
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(body);
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return ProposalHostDeleteAPI.deleteHost();
    }

    @IsTest
    static void deletesHostWhenNoParticipants() {
        Applicant_Host_Association__c aha = setup(null);
        ProposalHostDeleteAPI.ResponseWrapper res = call('{"hostAssociationId":"' + aha.Id + '"}');
        System.assertEquals(true, res.success, res.message);
        System.assertEquals(0, [SELECT COUNT() FROM Applicant_Host_Association__c WHERE Id = :aha.Id]);
    }

    @IsTest
    static void blocksWhenSponsorExists() {
        Applicant_Host_Association__c aha = setup('Sponsor');
        ProposalHostDeleteAPI.ResponseWrapper res = call('{"hostAssociationId":"' + aha.Id + '"}');
        System.assertEquals(false, res.success);
        System.assert(res.message.contains('Sponsor'), res.message);
        System.assertEquals(1, [SELECT COUNT() FROM Applicant_Host_Association__c WHERE Id = :aha.Id]);
    }

    @IsTest
    static void validatesInput() {
        System.assertEquals(false, call('{}').success);
        System.assertEquals(false, call('{"hostAssociationId":"' + UserInfo.getUserId() + '"}').success);
    }
}