@isTest
private class ServiceRequestHostParticipantAPITest {

    // A proposal with its old (current) host: AHA Active and not added at a Service Request
    private static Proposal__c proposal;
    private static Account oldHost;
    private static Applicant_Host_Association__c oldAha;

    private static void createProposalWithOldHost() {
        proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        oldHost = new Account(Name = 'Old Host', District__c = 'Old District', BillingCity = 'Old City');
        insert oldHost;
        oldAha = new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = oldHost.Id, Status__c = 'Active', Added_at_Service_Request__c = false
        );
        insert oldAha;
    }

    private static SaveServiceRequestHostParticipantAPI.ResponseWrapper callSave(Map<String, Object> body) {
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return SaveServiceRequestHostParticipantAPI.save();
    }

    private static GetServiceRequestHostParticipantAPI.ResponseWrapper callGet(Id proposalId) {
        RestRequest req = new RestRequest();
        req.params.put('proposalId', proposalId);
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return GetServiceRequestHostParticipantAPI.getDetails();
    }

    private static Map<String, Object> newHostBody(String associationId) {
        Map<String, Object> host = new Map<String, Object>{ 'name' => 'New Host', 'billingCity' => 'New City' };
        Map<String, Object> hostInput = new Map<String, Object>{ 'isNonProfit' => 'Yes', 'host' => host };
        if (associationId != null) {
            hostInput.put('associationId', associationId);
        }
        return new Map<String, Object>{ 'proposalId' => proposal.Id, 'hosts' => new List<Object>{ hostInput } };
    }

    // ---------------- Save ----------------

    @isTest
    static void save_newAhaIsTaggedWithTheOldAha() {
        createProposalWithOldHost();
        SaveServiceRequestHostParticipantAPI.ResponseWrapper res = callSave(newHostBody(null));

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(1, res.hostAssociationIds.size());
        Applicant_Host_Association__c created = [
            SELECT Old_AhaId__c, Added_at_Service_Request__c, Status__c FROM Applicant_Host_Association__c WHERE Id = :res.hostAssociationIds[0]
        ];
        System.assertEquals(oldAha.Id, created.Old_AhaId__c);
        System.assertEquals(true, created.Added_at_Service_Request__c);
        System.assertEquals('Inactive', created.Status__c);
    }

    @isTest
    static void save_updatingAnAhaTagsTheOldAhaToo() {
        createProposalWithOldHost();
        Account newHost = new Account(Name = 'New Host');
        insert newHost;
        Applicant_Host_Association__c existing = new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = newHost.Id, Status__c = 'Inactive', Added_at_Service_Request__c = true
        );
        insert existing;

        SaveServiceRequestHostParticipantAPI.ResponseWrapper res = callSave(newHostBody(existing.Id));

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(oldAha.Id, [SELECT Old_AhaId__c FROM Applicant_Host_Association__c WHERE Id = :existing.Id].Old_AhaId__c);
    }

    @isTest
    static void save_withoutAnOldAhaLeavesTheTagBlank() {
        proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        SaveServiceRequestHostParticipantAPI.ResponseWrapper res = callSave(newHostBody(null));

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(null, [SELECT Old_AhaId__c FROM Applicant_Host_Association__c WHERE Id = :res.hostAssociationIds[0]].Old_AhaId__c);
    }

    // ---------------- Get ----------------

    @isTest
    static void get_returnsOldHostFoundThroughTheTagOnTheNewAha() {
        createProposalWithOldHost();
        Account otherAccount = new Account(Name = 'Other Institute');
        insert otherAccount;
        Contact oldSponsor = new Contact(LastName = 'Old Sponsor', AccountId = oldHost.Id);
        Contact oldSupervisor = new Contact(LastName = 'Old Supervisor', AccountId = oldHost.Id);
        Contact elsewhere = new Contact(LastName = 'Elsewhere', AccountId = otherAccount.Id);
        Contact newPerson = new Contact(LastName = 'New Person', AccountId = oldHost.Id);
        insert new List<Contact>{ oldSponsor, oldSupervisor, elsewhere, newPerson };
        insert new List<Proposal_Participant_Association__c>{
            new Proposal_Participant_Association__c(
                Proposal__c = proposal.Id, Participant__c = oldSponsor.Id, Roles__c = 'Sponsor', Status__c = 'Active', Added_at_Service_Request__c = false
            ),
            // no status filter: an Inactive old participant is returned too
            new Proposal_Participant_Association__c(
                Proposal__c = proposal.Id, Participant__c = oldSupervisor.Id, Roles__c = 'Supervisor', Status__c = 'Inactive', Added_at_Service_Request__c = false
            ),
            // belongs to another Account, so not an old host participant
            new Proposal_Participant_Association__c(
                Proposal__c = proposal.Id, Participant__c = elsewhere.Id, Roles__c = 'Supervisor', Status__c = 'Active', Added_at_Service_Request__c = false
            ),
            // added at the Service Request, so not an old participant
            new Proposal_Participant_Association__c(
                Proposal__c = proposal.Id, Participant__c = newPerson.Id, Roles__c = 'Sponsor', Status__c = 'Inactive', Added_at_Service_Request__c = true
            )
        };
        Account newHost = new Account(Name = 'New Host');
        insert newHost;
        insert new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = newHost.Id, Status__c = 'Inactive', Added_at_Service_Request__c = true, Old_AhaId__c = oldAha.Id
        );

        GetServiceRequestHostParticipantAPI.ResponseWrapper res = callGet(proposal.Id);

        System.assertEquals(true, res.success, res.message);
        GetServiceRequestHostParticipantAPI.OldHostWrapper old = res.oldHost;
        System.assertNotEquals(null, old);
        System.assertEquals(oldAha.Id, old.oldAhaId);
        System.assertEquals(oldAha.Id, old.oldAha.Id);
        System.assertEquals('Active', old.oldAha.Status__c);
        System.assertEquals(false, old.oldAha.Added_at_Service_Request__c);
        System.assertEquals(oldHost.Id, old.oldHostAccountId);
        System.assertEquals('Old Host', old.oldHostAccount.name);
        System.assertEquals('Old District', old.oldHostAccount.district);
        System.assertEquals(2, old.oldParticipants.size());
        Set<Id> returnedContacts = new Set<Id>();
        for (GetServiceRequestHostParticipantAPI.OldParticipantWrapper p : old.oldParticipants) {
            returnedContacts.add(p.oldParticipantId);
            System.assertEquals(p.oldPpaId, p.oldPpa.Id);
            System.assertEquals(false, p.oldPpa.Added_at_Service_Request__c);
            System.assertEquals(p.oldParticipantId, p.participant.contactId);
            System.assertEquals('Old Host', p.participant.organisation);
        }
        System.assertEquals(new Set<Id>{ oldSponsor.Id, oldSupervisor.Id }, returnedContacts);
        // existing output is unchanged, plus the link to the old AHA
        System.assertEquals(1, res.hosts.size());
        System.assertEquals('New Host', res.hosts[0].host.name);
        System.assertEquals(oldAha.Id, res.hosts[0].oldAssociationId);
    }

    @isTest
    static void get_withoutATaggedNewAhaReturnsNoOldHost() {
        proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;

        GetServiceRequestHostParticipantAPI.ResponseWrapper res = callGet(proposal.Id);

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(null, res.oldHost);
    }

    // ---------------- Save: participants, accounts and errors ----------------

    @isTest
    static void save_newParticipantCreatesAccountContactAndPpa() {
        createProposalWithOldHost();
        Map<String, Object> participant = new Map<String, Object>{
            'role' => 'Supervisor',
            'relationshipOfCurrentApplicant' => 'Colleague',
            'firstName' => 'Asha',
            'lastName' => 'Rao',
            'email' => 'asha.rao@example.com',
            'account' => new Map<String, Object>{ 'name' => 'New Institute' }
        };
        SaveServiceRequestHostParticipantAPI.ResponseWrapper res = callSave(new Map<String, Object>{
            'proposalId' => proposal.Id, 'participants' => new List<Object>{ participant }
        });

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(1, res.createdAccountIds.size());
        System.assertEquals(1, res.createdContactIds.size());
        Proposal_Participant_Association__c ppa = [
            SELECT Roles__c, Status__c, Stage__c, Added_at_Service_Request__c FROM Proposal_Participant_Association__c
            WHERE Id = :res.participantAssociationIds[0]
        ];
        System.assertEquals('Supervisor', ppa.Roles__c);
        System.assertEquals('Inactive', ppa.Status__c);
        System.assertEquals(true, ppa.Added_at_Service_Request__c);
        System.assertEquals(true, [SELECT Added_as_Supervisor__c FROM Contact WHERE Id = :res.createdContactIds[0]].Added_as_Supervisor__c);
    }

    @isTest
    static void save_existingContactAndPpaAreUpdated() {
        createProposalWithOldHost();
        Contact person = new Contact(LastName = 'Person', AccountId = oldHost.Id);
        insert person;
        Proposal_Participant_Association__c ppa = new Proposal_Participant_Association__c(
            Proposal__c = proposal.Id, Participant__c = person.Id, Roles__c = 'Supervisor', Status__c = 'Inactive', Added_at_Service_Request__c = true
        );
        insert ppa;
        Map<String, Object> participant = new Map<String, Object>{
            'ppaId' => ppa.Id, 'contactId' => person.Id, 'role' => 'Sponsor', 'email' => 'person@example.com'
        };
        SaveServiceRequestHostParticipantAPI.ResponseWrapper res = callSave(new Map<String, Object>{
            'proposalId' => proposal.Id, 'participants' => new List<Object>{ participant, participant }
        });

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(1, res.participantAssociationIds.size()); // the same PPA sent twice is written once
        System.assertEquals('Sponsor', [SELECT Roles__c FROM Proposal_Participant_Association__c WHERE Id = :ppa.Id].Roles__c);
        System.assertEquals('person@example.com', [SELECT Email FROM Contact WHERE Id = :person.Id].Email);
    }

    @isTest
    static void save_existingHostAccountIsTaggedAndUpdated() {
        createProposalWithOldHost();
        Account host = new Account(Name = 'Existing Host');
        insert host;
        Map<String, Object> hostInput = new Map<String, Object>{
            'host' => new Map<String, Object>{ 'id' => host.Id, 'phone' => '123', 'district' => 'D1' }
        };
        SaveServiceRequestHostParticipantAPI.ResponseWrapper res = callSave(new Map<String, Object>{
            'proposalId' => proposal.Id, 'hosts' => new List<Object>{ hostInput }
        });

        System.assertEquals(true, res.success, res.message);
        System.assertEquals('D1', [SELECT District__c FROM Account WHERE Id = :host.Id].District__c);
        System.assertEquals(host.Id, [SELECT Host__c FROM Applicant_Host_Association__c WHERE Id = :res.hostAssociationIds[0]].Host__c);
    }

    @isTest
    static void save_rejectsBadInput() {
        createProposalWithOldHost();
        System.assertEquals(false, callSave(new Map<String, Object>()).success);                                    // proposalId missing
        System.assertEquals(false, callSave(new Map<String, Object>{ 'proposalId' => 'not-an-id' }).success);       // invalid id
        System.assertEquals(false, callSave(new Map<String, Object>{ 'proposalId' => oldHost.Id }).success);        // wrong object
        System.assertEquals(true, callSave(new Map<String, Object>{ 'proposalId' => proposal.Id }).success);        // nothing to save
        // a host with neither id nor name rolls everything back
        SaveServiceRequestHostParticipantAPI.ResponseWrapper res = callSave(new Map<String, Object>{
            'proposalId' => proposal.Id, 'hosts' => new List<Object>{ new Map<String, Object>{ 'isNonProfit' => 'Yes' } }
        });
        System.assertEquals(false, res.success);
        // an associationId of another proposal is refused
        Proposal__c other = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert other;
        Applicant_Host_Association__c foreign = new Applicant_Host_Association__c(
            Proposal__c = other.Id, Host__c = oldHost.Id, Status__c = 'Active', Added_at_Service_Request__c = false
        );
        insert foreign;
        System.assertEquals(false, callSave(newHostBody(foreign.Id)).success);
    }

    // ---------------- Get: host account, service request and errors ----------------

    @isTest
    static void get_hostAccountReturnsAccountAndItsContacts() {
        createProposalWithOldHost();
        insert new Contact(LastName = 'At Old Host', AccountId = oldHost.Id);

        RestRequest req = new RestRequest();
        req.params.put('hostAccountId', oldHost.Id);
        RestContext.request = req;
        GetServiceRequestHostParticipantAPI.ResponseWrapper res = GetServiceRequestHostParticipantAPI.getDetails();

        System.assertEquals(true, res.success, res.message);
        System.assertEquals('Old Host', res.hostAccount.name);
        System.assertEquals(1, res.hostAccountContacts.size());
        System.assertEquals(null, res.oldHost); // the old host comes with a proposalId only
        System.assertEquals(null, res.existingHost);
    }

    @isTest
    static void get_hostAccountNotFoundOrInvalidIsRejected() {
        Account acc = new Account(Name = 'To Delete');
        insert acc;
        Id gone = acc.Id;
        delete acc;

        RestRequest req = new RestRequest();
        req.params.put('hostAccountId', gone);
        RestContext.request = req;
        System.assertEquals(false, GetServiceRequestHostParticipantAPI.getDetails().success);

        req = new RestRequest();
        req.params.put('hostAccountId', 'not-an-id');
        RestContext.request = req;
        System.assertEquals(false, GetServiceRequestHostParticipantAPI.getDetails().success);
    }

    @isTest
    static void get_serviceRequestReturnsItsDocuments() {
        Service_Request__c sr = new Service_Request__c(Status__c = 'Pending', Request_Type__c = 'Host Institution Transfer (HIT)');
        insert sr;
        insert new User_Documents__c(Service_Request__c = sr.Id, Title__c = 'Sponsor Support Letter', Document_Link__c = 'https://example.com/a.pdf');

        RestRequest req = new RestRequest();
        req.params.put('serviceRequestId', sr.Id);
        RestContext.request = req;
        GetServiceRequestHostParticipantAPI.ResponseWrapper res = GetServiceRequestHostParticipantAPI.getDetails();

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(1, res.serviceRequests.size());
        System.assertEquals(1, res.serviceRequests[0].documents.size());
        System.assertEquals('Sponsor Support Letter', res.serviceRequests[0].documents[0].title);
    }

    @isTest
    static void get_rejectsBadInput() {
        RestContext.request = new RestRequest();
        System.assertEquals(false, GetServiceRequestHostParticipantAPI.getDetails().success); // nothing sent

        RestRequest req = new RestRequest();
        req.params.put('proposalId', 'not-an-id');
        RestContext.request = req;
        System.assertEquals(false, GetServiceRequestHostParticipantAPI.getDetails().success);

        Proposal__c gone = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert gone;
        Id goneId = gone.Id;
        delete gone;
        System.assertEquals(false, callGet(goneId).success); // proposal no longer exists

        req = new RestRequest();
        req.params.put('serviceRequestId', gone.Id);
        RestContext.request = req;
        System.assertEquals(false, GetServiceRequestHostParticipantAPI.getDetails().success);
    }

    @isTest
    static void get_returnsTheExistingHostWithItsAhaAndParticipants() {
        createProposalWithOldHost();
        Contact person = new Contact(LastName = 'Existing Sponsor', AccountId = oldHost.Id);
        insert person;
        insert new Proposal_Participant_Association__c(
            Proposal__c = proposal.Id, Participant__c = person.Id, Roles__c = 'Sponsor', Added_at_Service_Request__c = false
        );
        // a host added at a Service Request is not the existing host
        Account newHost = new Account(Name = 'Requested Host');
        insert newHost;
        insert new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = newHost.Id, Status__c = 'Inactive', Added_at_Service_Request__c = true
        );

        GetServiceRequestHostParticipantAPI.ExistingHostWrapper existing = callGet(proposal.Id).existingHost;
        System.assertNotEquals(null, existing);
        System.assertEquals(oldAha.Id, existing.ahaId);
        System.assertEquals(oldAha.Id, existing.aha.Id);
        System.assertEquals(oldHost.Id, existing.hostAccountId);
        System.assertEquals('Old Host', existing.hostAccount.name);
        System.assertEquals(1, existing.participants.size());
        System.assertEquals('Existing Sponsor', existing.participants[0].participant.name);
    }

    @isTest
    static void get_existingHostPrefersTheActiveAhaAndIsNullWithoutOne() {
        proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        System.assertEquals(null, callGet(proposal.Id).existingHost);

        Account inactiveHost = new Account(Name = 'Inactive Host');
        Account activeHost = new Account(Name = 'Active Host');
        insert new List<Account>{ inactiveHost, activeHost };
        insert new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = activeHost.Id, Status__c = 'Active', Added_at_Service_Request__c = false
        );
        insert new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = inactiveHost.Id, Status__c = 'Inactive', Added_at_Service_Request__c = false
        );
        System.assertEquals('Active Host', callGet(proposal.Id).existingHost.hostAccount.name);
    }

    @isTest
    static void get_oldHostComesFromTheTagNotFromTheAhaStatus() {
        createProposalWithOldHost();

        // an Active old AHA that no new AHA points at is not the old host
        System.assertEquals(null, callGet(proposal.Id).oldHost);

        // once a new AHA is tagged with it, it is, whatever its status
        oldAha.Status__c = 'Inactive';
        update oldAha;
        Account newHost = new Account(Name = 'New Host');
        insert newHost;
        insert new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = newHost.Id, Status__c = 'Inactive', Added_at_Service_Request__c = true, Old_AhaId__c = oldAha.Id
        );

        GetServiceRequestHostParticipantAPI.ResponseWrapper res = callGet(proposal.Id);
        System.assertEquals(oldAha.Id, res.oldHost.oldAhaId);
        System.assertEquals(0, res.oldHost.oldParticipants.size());
    }
}