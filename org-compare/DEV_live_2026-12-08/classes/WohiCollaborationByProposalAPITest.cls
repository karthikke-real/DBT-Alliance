@IsTest
private class WohiCollaborationByProposalAPITest {

    @IsTest
    static void returnsActiveCollaborationsAndExternalSponsorList() {
        Contact applicant = new Contact(LastName = 'Applicant');
        insert applicant;
        Proposal__c proposal = new Proposal__c();
        insert proposal;
        Applicant_Proposal_Association__c association = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id,
            Contact__c = applicant.Id
        );
        insert association;

        WOHI_Collaboration__c activeSponsor = new WOHI_Collaboration__c(
            Last_Name__c = 'Active Sponsor',
            Applicant_Proposal_Association__c = association.Id,
            WOHI_Status__c = 'Active',
            Roles__c = 'External Sponsor',
            Type__c = 'WOHI'
        );
        WOHI_Collaboration__c inactiveSponsor = new WOHI_Collaboration__c(
            Last_Name__c = 'Inactive Sponsor',
            Applicant_Proposal_Association__c = association.Id,
            WOHI_Status__c = 'In-Active',
            Roles__c = 'External Sponsor',
            Type__c = 'WOHI'
        );
        WOHI_Collaboration__c activeCollaborator = new WOHI_Collaboration__c(
            Last_Name__c = 'Active Collaborator',
            Applicant_Proposal_Association__c = association.Id,
            WOHI_Status__c = 'Active',
            Roles__c = 'Collaborator',
            Type__c = 'Collaborator'
        );
        insert new List<WOHI_Collaboration__c>{ activeSponsor, inactiveSponsor, activeCollaborator };

        insert new List<WOHI_Collaborator_Visit__c>{
            new WOHI_Collaborator_Visit__c(
                Name__c = 'Active Visit',
                WOHI_Collaboration__c = activeSponsor.Id,
                Service_Request_Status__c = 'Active'
            ),
            new WOHI_Collaborator_Visit__c(
                Name__c = 'Inactive Visit',
                WOHI_Collaboration__c = activeSponsor.Id,
                Service_Request_Status__c = 'Inactive'
            )
        };

        RestRequest req = new RestRequest();
        req.params.put('proposalId', proposal.Id);
        RestContext.request = req;
        RestContext.response = new RestResponse();

        Test.startTest();
        WohiCollaborationByProposalAPI.getCollaborations();
        Test.stopTest();

        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString()
        );
        System.assertEquals(true, body.get('success'));
        System.assertEquals(200, RestContext.response.statusCode);

        List<Object> collaborations = (List<Object>) body.get('wohiCollaborations');
        System.assertEquals(2, collaborations.size());

        Integer activeVisitCount = 0;
        for (Object row : collaborations) {
            Map<String, Object> collaboration = (Map<String, Object>) row;
            System.assertEquals('Active', collaboration.get('WOHI_Status__c'));
            System.assert(collaboration.containsKey('Email__c'));
            List<Object> visits = (List<Object>) collaboration.get('visits');
            activeVisitCount += visits.size();
            for (Object visitRow : visits) {
                Map<String, Object> visit = (Map<String, Object>) visitRow;
                System.assertEquals('Active', visit.get('Service_Request_Status__c'));
                System.assert(visit.containsKey('Start_Date__c'));
            }
        }
        System.assertEquals(1, activeVisitCount);

        List<Object> serviceRequests = (List<Object>) body.get('Wohi visit service request');
        System.assertEquals(2, serviceRequests.size());
        for (Object row : serviceRequests) {
            Map<String, Object> collaboration = (Map<String, Object>) row;
            System.assertEquals('External Sponsor', collaboration.get('Roles__c'));
            System.assertEquals('WOHI', collaboration.get('Type__c'));
        }
    }

    @IsTest
    static void rejectsMissingProposalId() {
        RestContext.request = new RestRequest();
        RestContext.response = new RestResponse();
        WohiCollaborationByProposalAPI.getCollaborations();
        System.assertEquals(400, RestContext.response.statusCode);
    }
}