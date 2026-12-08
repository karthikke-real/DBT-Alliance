// Feeds the Outcomes form's "Outcome Category" (Outcomes__c.Type__c picklist values), "Request
// Type" (Service_Request__c.Request_Type__c picklist values), and "Link to Grant" (the Contact's
// Proposals, shown by Proposal_Id__c plus the Proposal's Yearly Scheme name) dropdowns. Picklist
// values are read via describe (not hardcoded), so a future addition to either picklist shows up
// automatically without an Apex change.
@RestResource(urlMapping='/GetOutcomeFormData/*')
global without sharing class GetOutcomeFormDataAPI {

    @HttpGet
    global static OutcomeFormDataResponseWrapper getOutcomeFormData() {
        OutcomeFormDataResponseWrapper response = new OutcomeFormDataResponseWrapper();
        response.outcomeCategoryOptions = new List<String>();
        response.requestTypeOptions = new List<String>();
        response.linkToGrantOptions = new List<ProposalOptionWrapper>();

        try {
            RestRequest req = RestContext.request;
            String contactId = req.params.get('contactId');

            if (String.isBlank(contactId)) {
                response.success = false;
                response.message = 'contactId is required.';
                return response;
            }

            List<Contact> contactList = [
                SELECT Id FROM Contact WHERE Id = :contactId LIMIT 1
            ];
            if (contactList.isEmpty()) {
                response.success = false;
                response.message = 'No Contact found for the given contactId.';
                return response;
            }
            Id resolvedContactId = contactList[0].Id;

            // ---- Outcome Category options (Outcomes__c.Type__c active picklist values) ----
            for (Schema.PicklistEntry entry : Outcomes__c.Type__c.getDescribe().getPicklistValues()) {
                if (entry.isActive()) {
                    response.outcomeCategoryOptions.add(entry.getValue());
                }
            }

            // ---- Request Type options (Service_Request__c.Request_Type__c active picklist values) ----
            for (Schema.PicklistEntry entry : Service_Request__c.Request_Type__c.getDescribe().getPicklistValues()) {
                if (entry.isActive()) {
                    response.requestTypeOptions.add(entry.getValue());
                }
            }

            // ---- Link to Grant options (this Contact's Proposals, via APA) ----
            for (Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c, Proposal__r.Proposal_Id__c, Proposal__r.Yearly_Scheme__r.Scheme__c, PI_Role__c
                FROM Applicant_Proposal_Association__c
                WHERE Contact__c = :resolvedContactId
                AND Proposal__c != null
                ORDER BY CreatedDate ASC
            ]) {
                ProposalOptionWrapper option = new ProposalOptionWrapper();
                option.proposalId = apa.Proposal__c;
                option.proposalIdText = apa.Proposal__r.Proposal_Id__c;
                option.schemeName = apa.Proposal__r.Yearly_Scheme__r != null ? apa.Proposal__r.Yearly_Scheme__r.Scheme__c : null;
                option.piRole = apa.PI_Role__c;
                response.linkToGrantOptions.add(option);
            }

            response.success = true;
            response.message = 'Outcome form data retrieved successfully.';
        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving outcome form data: ' + ex.getMessage();
        }

        return response;
    }

    global class OutcomeFormDataResponseWrapper {
        global Boolean success;
        global String message;
        global List<String> outcomeCategoryOptions;
        global List<String> requestTypeOptions;
        global List<ProposalOptionWrapper> linkToGrantOptions;
    }

    global class ProposalOptionWrapper {
        global Id proposalId;          // Proposal__c record Id
        global String proposalIdText;  // Proposal__c.Proposal_Id__c - shown instead of Scheme Name
        global String schemeName;      // Proposal__r.Yearly_Scheme__r.Scheme__c
        global String piRole;          // Applicant_Proposal_Association__c.PI_Role__c - 'Team Lead PI' / 'Team PI' / null (null for non-Collaborative schemes, which have no team)
    }
}