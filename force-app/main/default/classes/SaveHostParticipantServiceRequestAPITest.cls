@isTest
private class SaveHostParticipantServiceRequestAPITest {

    private static Proposal__c proposal;
    private static Contact applicant;
    private static Applicant_Host_Association__c oldAha;

    private static void setup() {
        proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        Account oldHost = new Account(Name = 'Old Host');
        insert oldHost;
        applicant = new Contact(LastName = 'Applicant', AccountId = oldHost.Id);
        insert applicant;
        oldAha = new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = oldHost.Id, Status__c = 'Active', Added_at_Service_Request__c = false
        );
        insert oldAha;
    }

    private static SaveHostParticipantServiceRequestAPI.ResponseWrapper callSave(Map<String, Object> body) {
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(JSON.serialize(body));
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return SaveHostParticipantServiceRequestAPI.save();
    }

    private static Map<String, Object> fullBody() {
        return new Map<String, Object>{
            'proposalId' => proposal.Id,
            'contactId' => applicant.Id,
            'serviceRequest' => new Map<String, Object>{
                'requestType' => 'Host Institution Transfer (HIT)',
                'status' => 'Under Approval',
                'nameOfProposedNewHostInstitution' => 'NHI',
                'department' => 'Dept',
                'cityTown' => 'City',
                'state' => 'State',
                'proposedStartDateInNhi' => '2027-01-31',
                'considerationsLedForThisInstitution' => 'reason'
            },
            'userDocuments' => new List<Object>{
                new Map<String, Object>{ 'userDocumentName' => 'Doc', 'title' => 'Change Request', 'documentLink' => 'link' }
            },
            'hosts' => new List<Object>{
                new Map<String, Object>{
                    'isNonProfit' => 'Yes',
                    'host' => new Map<String, Object>{ 'name' => 'New Host', 'billingCity' => 'New City' }
                }
            },
            'participants' => new List<Object>{
                new Map<String, Object>{
                    'role' => 'Supervisor',
                    'notifyThroughEmail' => true,
                    'documentUploaded' => true,
                    'documentUploadedForFull' => true,
                    'lastName' => 'Sup',
                    'account' => new Map<String, Object>{ 'name' => 'Sup Account' }
                }
            }
        };
    }

    @isTest
    static void save_createsSrWithAhaTagDocsAndPpaFields() {
        setup();
        SaveHostParticipantServiceRequestAPI.ResponseWrapper res = callSave(fullBody());

        System.assertEquals(true, res.success, res.message);
        Service_Request__c sr = [
            SELECT Status__c, Request_Type__c, Applicant__c, Active_Grant__c, Applicant_Host_Association__c, Proposed_Start_Date_in_NHI__c
            FROM Service_Request__c WHERE Id = :res.serviceRequestId
        ];
        System.assertEquals('Under Approval', sr.Status__c);
        System.assertEquals('Host Institution Transfer (HIT)', sr.Request_Type__c);
        System.assertEquals(applicant.Id, sr.Applicant__c);
        System.assertEquals(proposal.Id, sr.Active_Grant__c);
        System.assertEquals(Date.newInstance(2027, 1, 31), sr.Proposed_Start_Date_in_NHI__c);
        System.assertEquals(res.hostAssociationIds[0], sr.Applicant_Host_Association__c);
        System.assertEquals(oldAha.Id, [SELECT Old_AhaId__c FROM Applicant_Host_Association__c WHERE Id = :sr.Applicant_Host_Association__c].Old_AhaId__c);
        System.assertEquals(1, [SELECT COUNT() FROM User_Documents__c WHERE Service_Request__c = :sr.Id]);
        Proposal_Participant_Association__c ppa = [
            SELECT Notify_through_Email__c, Document_Uploaded__c, Document_Uploaded_for_Full__c, Status__c
            FROM Proposal_Participant_Association__c WHERE Id = :res.participantAssociationIds[0]
        ];
        System.assertEquals(true, ppa.Notify_through_Email__c);
        System.assertEquals(true, ppa.Document_Uploaded__c);
        System.assertEquals(true, ppa.Document_Uploaded_for_Full__c);
        System.assertEquals('Inactive', ppa.Status__c);
    }

    @isTest
    static void save_updatesExistingSrAndKeepsStatusWhenBlank() {
        setup();
        SaveHostParticipantServiceRequestAPI.ResponseWrapper first = callSave(fullBody());
        Map<String, Object> body = new Map<String, Object>{
            'proposalId' => proposal.Id,
            'serviceRequestId' => first.serviceRequestId,
            'serviceRequest' => new Map<String, Object>{ 'department' => 'Changed' },
            'userDocuments' => new List<Object>{
                new Map<String, Object>{ 'id' => first.userDocumentIds[0], 'title' => 'New title' }
            }
        };
        SaveHostParticipantServiceRequestAPI.ResponseWrapper res = callSave(body);

        System.assertEquals(true, res.success, res.message);
        Service_Request__c sr = [SELECT Status__c, Department__c, Applicant_Host_Association__c FROM Service_Request__c WHERE Id = :first.serviceRequestId];
        System.assertEquals('Under Approval', sr.Status__c);
        System.assertEquals('Changed', sr.Department__c);
        System.assertEquals(first.hostAssociationIds[0], sr.Applicant_Host_Association__c);   // tag untouched without hosts
        System.assertEquals('New title', [SELECT Title__c FROM User_Documents__c WHERE Id = :first.userDocumentIds[0]].Title__c);
        System.assertEquals(1, [SELECT COUNT() FROM User_Documents__c WHERE Service_Request__c = :first.serviceRequestId]);
    }

    @isTest
    static void save_statusComesFromPayload() {
        setup();
        Map<String, Object> body = fullBody();
        ((Map<String, Object>) body.get('serviceRequest')).put('status', 'Pending');
        SaveHostParticipantServiceRequestAPI.ResponseWrapper res = callSave(body);

        System.assertEquals(true, res.success, res.message);
        System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :res.serviceRequestId].Status__c);
    }

    @isTest
    static void save_hostsOnlyWorksWithoutServiceRequest() {
        setup();
        Map<String, Object> body = fullBody();
        body.remove('serviceRequest');
        body.remove('userDocuments');
        SaveHostParticipantServiceRequestAPI.ResponseWrapper res = callSave(body);

        System.assertEquals(true, res.success, res.message);
        System.assertEquals(null, res.serviceRequestId);
        System.assertEquals(1, res.hostAssociationIds.size());
    }

    @isTest
    static void save_validationErrorsRollBack() {
        setup();
        System.assertEquals(false, callSave(new Map<String, Object>()).success);                                         // proposalId missing
        System.assertEquals(false, callSave(new Map<String, Object>{ 'proposalId' => 'bad' }).success);                 // invalid id
        System.assertEquals(false, callSave(new Map<String, Object>{ 'proposalId' => oldAha.Id }).success);             // wrong object
        System.assertEquals(true, callSave(new Map<String, Object>{ 'proposalId' => proposal.Id }).success);            // nothing to save

        Map<String, Object> noType = fullBody();
        ((Map<String, Object>) noType.get('serviceRequest')).remove('requestType');
        System.assertEquals(false, callSave(noType).success);                                                            // requestType required on create

        Map<String, Object> docsOnly = new Map<String, Object>{
            'proposalId' => proposal.Id,
            'userDocuments' => new List<Object>{ new Map<String, Object>{ 'title' => 'x' } }
        };
        System.assertEquals(false, callSave(docsOnly).success);                                                          // docs need an SR

        Map<String, Object> badHost = fullBody();
        badHost.put('participants', new List<Object>{ new Map<String, Object>{ 'lastName' => 'NoAccount' } });
        System.assertEquals(false, callSave(badHost).success);                                                           // new contact without account
        System.assertEquals(0, [SELECT COUNT() FROM Service_Request__c]);                                                // rolled back
    }
}
