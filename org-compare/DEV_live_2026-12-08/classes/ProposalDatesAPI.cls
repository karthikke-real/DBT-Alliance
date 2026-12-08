/**
 * @description GET API that returns the start and end dates of a Proposal.
 *
 * GET /services/apexrest/ProposalDates?proposalId=<Proposal Id>
 *
 *   proposedStartDate / proposedEndDate -> Proposed_Start_Date__c / Proposed_End_Date__c (the end date is a formula:
 *                                          start + the sub-scheme duration)
 *   extendedEndDate                     -> Extended_End_Date__c (proposed end date + Leave Duration in Days; blank without leave)
 *   requestedStartDate                  -> Requested_Start_Date__c
 *   reasonForProposedDateChange         -> Reason_for_Proposed_Date_Change_Remarks__c
 *   requestedDateApprovalStatus         -> Requested_Date_Approval_Status__c
 *   grantStartDate / grantEndDate       -> Grant_Start_Date_Formula__c (the Award Date) / Grant_End_Date_Formula__c
 *   applicantHostAssociation            -> the Proposal's Applicant Host Association (Active one, else newest) with all its fields
 */
@RestResource(urlMapping='/ProposalDates/*')
global without sharing class ProposalDatesAPI {

    @HttpGet
    global static ResponseWrapper getDates() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            String proposalIdParam = RestContext.request.params.get('proposalId');
            if (String.isBlank(proposalIdParam)) {
                return fail(response, 'proposalId is required.');
            }

            Id proposalId;
            try {
                proposalId = (Id) proposalIdParam;
            } catch (Exception e) {
                return fail(response, 'Invalid proposalId.');
            }
            if (proposalId.getSObjectType() != Proposal__c.SObjectType) {
                return fail(response, 'Invalid proposalId.');
            }

            List<Proposal__c> proposals = [
                SELECT Id, Name, Proposal_Id__c,
                       Proposed_Start_Date__c, Proposed_End_Date__c, Extended_End_Date__c,
                       Requested_Start_Date__c, Reason_for_Proposed_Date_Change_Remarks__c, Requested_Date_Approval_Status__c,
                       Grant_Start_Date_Formula__c, Grant_End_Date_Formula__c
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];
            if (proposals.isEmpty()) {
                return fail(response, 'No Proposal found for the given proposalId.');
            }

            Proposal__c p = proposals[0];
            response.proposalId = p.Id;
            response.proposalName = p.Name;
            response.proposalNumber = p.Proposal_Id__c;
            response.proposedStartDate = p.Proposed_Start_Date__c;
            response.proposedEndDate = p.Proposed_End_Date__c;
            response.extendedEndDate = p.Extended_End_Date__c;
            response.requestedStartDate = p.Requested_Start_Date__c;
            response.reasonForProposedDateChange = p.Reason_for_Proposed_Date_Change_Remarks__c;
            response.requestedDateApprovalStatus = p.Requested_Date_Approval_Status__c;
            response.grantStartDate = p.Grant_Start_Date_Formula__c;
            response.grantEndDate = p.Grant_End_Date_Formula__c;
            response.applicantHostAssociation = getApplicantHostAssociation(proposalId);
            response.success = true;
            response.message = 'Proposal dates retrieved successfully.';
        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving proposal dates: ' + ex.getMessage();
        }
        return response;
    }

    // The Proposal's Applicant Host Association: the Active one (newest if several), else the newest of any status.
    // Returns every AHA field plus the host Account name; null when the Proposal has no AHA.
    private static ApplicantHostAssociationWrapper getApplicantHostAssociation(Id proposalId) {
        List<Applicant_Host_Association__c> rows = Database.query(
            'SELECT ' + allFields(Applicant_Host_Association__c.SObjectType) + ', Host__r.Name'
            + ' FROM Applicant_Host_Association__c WHERE Proposal__c = :proposalId ORDER BY CreatedDate DESC'
        );
        if (rows.isEmpty()) {
            return null;
        }
        Applicant_Host_Association__c chosen = rows[0];
        for (Applicant_Host_Association__c row : rows) {
            if (row.Status__c == 'Active') {
                chosen = row;
                break;
            }
        }
        ApplicantHostAssociationWrapper w = new ApplicantHostAssociationWrapper();
        w.ahaId = chosen.Id;
        w.name = chosen.Name;
        w.status = chosen.Status__c;
        w.hostAccountId = chosen.Host__c;
        w.hostName = chosen.Host__r == null ? null : chosen.Host__r.Name;
        w.aha = chosen;
        return w;
    }

    // Every field of the object the running user can read.
    private static String allFields(Schema.SObjectType objectType) {
        List<String> names = new List<String>();
        for (Schema.SObjectField f : objectType.getDescribe().fields.getMap().values()) {
            if (f.getDescribe().isAccessible()) {
                names.add(f.getDescribe().getName());
            }
        }
        return String.join(names, ', ');
    }

    private static ResponseWrapper fail(ResponseWrapper response, String message) {
        response.success = false;
        response.message = message;
        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global Id proposalId;
        global String proposalName;
        global String proposalNumber;       // Proposal_Id__c
        global Date proposedStartDate;
        global Date proposedEndDate;
        global Date extendedEndDate;
        global Date requestedStartDate;
        global String reasonForProposedDateChange;     // Reason_for_Proposed_Date_Change_Remarks__c
        global String requestedDateApprovalStatus;     // Requested_Date_Approval_Status__c
        global Date grantStartDate;         // the Award Date
        global Date grantEndDate;
        global ApplicantHostAssociationWrapper applicantHostAssociation;   // null when the Proposal has no AHA
    }

    global class ApplicantHostAssociationWrapper {
        global Id ahaId;
        global String name;
        global String status;                // Status__c
        global Id hostAccountId;             // Host__c
        global String hostName;
        global Applicant_Host_Association__c aha;   // every AHA field
    }
}