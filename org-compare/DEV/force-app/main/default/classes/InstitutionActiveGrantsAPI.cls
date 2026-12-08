/**
 * @description REST API for the Institution "Active Grants" tab.
 *              Resolves Contact.AccountId -> Applicant_Host_Association__c.Host__c -> Proposal__c,
 *              keeps only awarded proposals (Proposal_Status__c = 'Award') and returns one row per proposal.
 */
@RestResource(urlMapping='/InstitutionActiveGrantsAPI/*')
global without sharing class InstitutionActiveGrantsAPI {

    private static final String AWARD_STATUS = 'Award';

    @HttpGet
    global static ResponseWrapper getActiveGrants() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            String contactId = req.params.get('contactId');

            if (String.isBlank(contactId)) {
                response.success = false;
                response.message = 'contactId is required.';
                return response;
            }

            Id conId;
            try {
                conId = (Id) contactId;
                if (conId.getSObjectType() != Contact.SObjectType) {
                    response.success = false;
                    response.message = 'Invalid contactId: not a Contact Id.';
                    return response;
                }
            } catch (Exception e) {
                response.success = false;
                response.message = 'Invalid contactId format.';
                return response;
            }

            // Step 1: Contact -> Account (Host)
            List<Contact> conList = [
                SELECT Id, AccountId
                FROM Contact
                WHERE Id = :conId
                LIMIT 1
            ];
            if (conList.isEmpty()) {
                response.success = false;
                response.message = 'Contact not found.';
                return response;
            }
            if (conList[0].AccountId == null) {
                response.success = false;
                response.message = 'Contact is not associated with an Account.';
                return response;
            }
            Id hostId = conList[0].AccountId;

            // Step 2: Host -> AHA -> Proposal (deduped by Proposal)
            Set<Id> proposalIds = new Set<Id>();
            Map<Id, String> proposalToHostStatus = new Map<Id, String>();
            for (Applicant_Host_Association__c aha : [
                SELECT Proposal__c, Status__c
                FROM Applicant_Host_Association__c
                WHERE Host__c = :hostId
                AND Proposal__c != null
                ORDER BY CreatedDate ASC
            ]) {
                proposalIds.add(aha.Proposal__c);
                // First AHA row of the proposal wins.
                if (!proposalToHostStatus.containsKey(aha.Proposal__c)) {
                    proposalToHostStatus.put(aha.Proposal__c, aha.Status__c);
                }
            }

            List<ActiveGrantItem> grants = new List<ActiveGrantItem>();

            if (!proposalIds.isEmpty()) {
                // Step 3: awarded proposals only.
                List<Proposal__c> proposals = [
                    SELECT Id, Proposal_Id__c, Grant_Status__c,
                           Requested_Start_Date__c, Proposed_Start_Date__c,
                           Final_Submission_Date__c, Application_Date__c,
                           Yearly_Scheme__r.Scheme_Items__r.Duration__c
                    FROM Proposal__c
                    WHERE Id IN :proposalIds
                    AND Proposal_Status__c = :AWARD_STATUS
                    ORDER BY Proposal_Id__c ASC
                ];

                // Step 4: coordinator contact per proposal (APA.Is_Coordinator__c).
                Map<Id, String> proposalToCoordinator = new Map<Id, String>();
                if (!proposals.isEmpty()) {
                    for (Applicant_Proposal_Association__c apa : [
                        SELECT Proposal__c, Contact__r.Name
                        FROM Applicant_Proposal_Association__c
                        WHERE Proposal__c IN :proposalIds
                        AND Is_Coordinator__c = true
                        ORDER BY CreatedDate ASC
                    ]) {
                        if (!proposalToCoordinator.containsKey(apa.Proposal__c)) {
                            proposalToCoordinator.put(apa.Proposal__c, apa.Contact__r.Name);
                        }
                    }
                }

                for (Proposal__c p : proposals) {
                    ActiveGrantItem item = new ActiveGrantItem();
                    item.applicantName     = proposalToCoordinator.get(p.Id);
                    item.applicationId     = p.Proposal_Id__c;
                    item.proposalRecordId  = p.Id;
                    // Requested_Start_Date__c wins when populated, else Proposed_Start_Date__c.
                    item.proposalStartDate = p.Requested_Start_Date__c != null
                        ? p.Requested_Start_Date__c
                        : p.Proposed_Start_Date__c;
                    // End date = start date + scheme duration (Duration__c is in years).
                    Decimal durationYears = p.Yearly_Scheme__r?.Scheme_Items__r?.Duration__c;
                    item.proposalEndDate = (item.proposalStartDate != null && durationYears != null)
                        ? item.proposalStartDate.addYears(durationYears.intValue())
                        : null;
                    // Final_Submission_Date__c wins when populated, else Application_Date__c.
                    item.submittedOn       = p.Final_Submission_Date__c != null
                        ? p.Final_Submission_Date__c
                        : p.Application_Date__c;
                    item.status            = p.Grant_Status__c;
                    item.hostActiveStatus  = proposalToHostStatus.get(p.Id);
                    grants.add(item);
                }
            }

            response.success = true;
            response.message = 'Active grants retrieved successfully.';
            response.data    = grants;
            return response;

        } catch (Exception e) {
            response.success = false;
            response.message = 'Error: ' + e.getMessage();
            return response;
        }
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global List<ActiveGrantItem> data;
    }

    // Table: "Active Grants". Reporting Period intentionally omitted.
    global class ActiveGrantItem {
        global String applicantName;
        global String applicationId;
        global String proposalRecordId;
        global Date proposalStartDate;
        global Date proposalEndDate;
        global Date submittedOn;
        global String status; // Grant_Status__c
        global String hostActiveStatus; // Applicant_Host_Association__c.Status__c
    }
}