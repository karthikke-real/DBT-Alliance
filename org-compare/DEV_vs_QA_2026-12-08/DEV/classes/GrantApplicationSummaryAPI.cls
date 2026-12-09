/**
 * Portal endpoint for the grant application header / summary cards
 * (scheme name, application id, current stage, status, requested amount,
 * submission date and grant value) of a single Proposal.
 *
 * GET /services/apexrest/GrantApplicationSummary/get
 *   ?proposalId=<Id>
 */
@RestResource(urlMapping='/GrantApplicationSummary/get/*')
global without sharing class GrantApplicationSummaryAPI {

    @HttpGet
    global static ResponseWrapper getGrantApplicationSummary() {
        ResponseWrapper response = new ResponseWrapper();

        try {
            String proposalId = RestContext.request.params.get('proposalId');

            if (String.isBlank(proposalId)) {
                response.success = false;
                response.message = 'proposalId is required.';
                return response;
            }

            List<Proposal__c> proposalList = [
                SELECT Id, Proposal_Id__c, Proposal_Status__c, Grand_Total_Cost__c, Award_Status__c, Requested_Start_Date__c,
                       Final_Submission_Date__c, Application_Date__c, Total_Approved_Amount__c,
                       Yearly_Scheme__r.Scheme_Items__r.Name
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];

            if (proposalList.isEmpty()) {
                response.success = false;
                response.message = 'No Proposal found for the given proposalId.';
                return response;
            }

            Proposal__c proposal = proposalList[0];

            response.proposalId = proposal.Id;
            response.applicationId = proposal.Proposal_Id__c;
            response.schemeName = proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name : null;
            // response.currentStage = proposal.Proposal_Status__c;
            response.currentStage = proposal.Award_Status__c;
            response.applicationStatus = proposal.Proposal_Status__c;
            response.requestedAmount = proposal.Grand_Total_Cost__c;
            // response.submissionDate = proposal.Final_Submission_Date__c != null ? proposal.Final_Submission_Date__c : proposal.Application_Date__c;
            response.submissionDate = proposal.Requested_Start_Date__c != null ? proposal.Requested_Start_Date__c : (proposal.Proposed_Start_Date__c != null ? proposal.Proposed_Start_Date__c : proposal.Award_Date__c);
            response.grantValue = proposal.Total_Approved_Amount__c;

            response.success = true;
            response.message = 'Grant application summary retrieved successfully.';

        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving grant application summary: ' + ex.getMessage();
        }

        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global String proposalId;
        global String applicationId;      // Proposal__c.Proposal_Id__c
        global String schemeName;         // Proposal -> Yearly Scheme -> Scheme Item name
        global String currentStage;       // Proposal__c.Proposal_Status__c ->
        global String applicationStatus;  // Proposal__c.Proposal_Status__c
        global Decimal requestedAmount;   // Proposal__c.Grand_Total_Cost__c
        global Date submissionDate;       // Proposal__c.Requested_Start_Date__c else proposal.Proposed_Start_Date__c else proposal.Award_Date__c
        global Decimal grantValue;        // Proposal__c.Total_Approved_Amount__c
    }
}