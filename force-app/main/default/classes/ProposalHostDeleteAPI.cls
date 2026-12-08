/**
 * @description
 * POST REST API to remove (delete) a Host from a Proposal, i.e. delete one Applicant_Host_Association__c (AHA).
 *
 * Before deleting, the Proposal's Proposal_Participant_Association__c (PPA) records are checked. If the
 * Proposal still has a Supervisor and/or Sponsor, nothing is deleted and an error naming the role(s) is returned -
 * they must be removed first. The Account of the host / participant is NOT compared.
 *
 * Endpoint:
 *   POST /services/apexrest/proposalHostDelete
 *
 * Sample Request Body:
 * {
 *   "hostAssociationId": "a0X..."
 * }
 *
 * Sample Success Response:
 * { "success": true, "message": "Host removed successfully.", "hostAssociationId": "a0X..." }
 *
 * Sample Error Response (Supervisor/Sponsor still on the Proposal):
 * { "success": false, "message": "You need to remove the Sponsor you added before you can remove your Host Institute." }
 */
@RestResource(urlMapping='/proposalHostDelete')
global without sharing class ProposalHostDeleteAPI {

    private static final Set<String> PARTICIPANT_ROLES = new Set<String>{'Supervisor', 'Sponsor'};

    @HttpPost
    global static ResponseWrapper deleteHost() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RequestWrapper req = (RequestWrapper) JSON.deserialize(RestContext.request.requestBody.toString(), RequestWrapper.class);

            if (req == null || String.isBlank(req.hostAssociationId)) {
                response.success = false;
                response.message = 'Missing required field: hostAssociationId.';
                return response;
            }

            List<Applicant_Host_Association__c> ahaList = [
                SELECT Id, Proposal__c
                FROM Applicant_Host_Association__c
                WHERE Id = :req.hostAssociationId
                LIMIT 1
            ];
            if (ahaList.isEmpty()) {
                response.success = false;
                response.message = 'Host record not found.';
                return response;
            }

            // The Supervisor / Sponsor added on this Proposal must be removed first.
            Set<String> roles = new Set<String>();
            if (ahaList[0].Proposal__c != null) {
                for (Proposal_Participant_Association__c ppa : [
                    SELECT Roles__c
                    FROM Proposal_Participant_Association__c
                    WHERE Proposal__c = :ahaList[0].Proposal__c AND Roles__c IN :PARTICIPANT_ROLES
                ]) {
                    roles.add(ppa.Roles__c);
                }
            }
            if (!roles.isEmpty()) {
                List<String> sortedRoles = new List<String>(roles);
                sortedRoles.sort();
                response.success = false;
                response.message = 'You need to remove the ' + String.join(sortedRoles, ' and ')
                    + ' you added before you can remove your Host Institute.';
                return response;
            }

            delete ahaList;
            response.success = true;
            response.message = 'Host removed successfully.';
            response.hostAssociationId = req.hostAssociationId;
        } catch (Exception ex) {
            response.success = false;
            response.message = 'An error occurred while removing the host: ' + ex.getMessage();
        }
        return response;
    }

    global class RequestWrapper {
        public String hostAssociationId;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public String hostAssociationId;
    }
}