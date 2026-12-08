// Returns the outcomes of a proposal to the reviewer who is assigned its outcome review, together with
// that reviewer's own review (status / recommendation / comments) - one call for the portal's review screen.
//
//   GET /outcomeReviewOutcomes?reviewerId=<Reviewer__c Id>&reviewerMappingId=<Reviewer_Mapping__c Id>
//
// Access: the mapping must belong to reviewerId, be Approved, and have Outcome_Review_Status__c of
// Initiate (open) or Reviewed (read-only). The outcomes payload itself is built by
// GetOutcomesByProposalAPI, so both endpoints always return the same outcome structure.
@RestResource(urlMapping='/outcomeReviewOutcomes/*')
global without sharing class OutcomeReviewOutcomesAPI {

    @HttpGet
    global static OutcomeReviewOutcomesResponse getOutcomes() {
        OutcomeReviewOutcomesResponse response = new OutcomeReviewOutcomesResponse();
        response.outcomes = new List<GetOutcomesByProposalAPI.OutcomeWrapper>();
        try {
            RestRequest req = RestContext.request;
            String reviewerId = req.params.get('reviewerId');
            String reviewerMappingId = req.params.get('reviewerMappingId');

            if (String.isBlank(reviewerId) || String.isBlank(reviewerMappingId)) {
                response.success = false;
                response.message = 'reviewerId and reviewerMappingId are required.';
                return response;
            }

            List<Reviewer_Mapping__c> mappings = [
                SELECT Id, Reviewer__c, Proposal__c, Grant_Member_Status__c,
                       Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c, Proposal__r.Outcome_Review_Date__c,
                       Outcome_Review_Status__c, Outcome_Review_Recommendation__c, Outcome_Review_Comments__c,
                       Outcome_Review_Submitted_Date__c
                FROM Reviewer_Mapping__c
                WHERE Id = :reviewerMappingId
                LIMIT 1
            ];
            if (mappings.isEmpty() || mappings[0].Reviewer__c != reviewerId) {
                response.success = false;
                response.message = 'No outcome review found for this reviewer.';
                return response;
            }
            Reviewer_Mapping__c mapping = mappings[0];
            if (mapping.Grant_Member_Status__c != 'Approved'
                || (mapping.Outcome_Review_Status__c != 'Initiate' && mapping.Outcome_Review_Status__c != 'Reviewed')) {
                response.success = false;
                response.message = 'The outcome review is not open for this reviewer.';
                return response;
            }

            response.review = new ReviewSummary();
            response.review.reviewerMappingId = mapping.Id;
            response.review.proposalId = mapping.Proposal__c;
            response.review.proposalNumber = mapping.Proposal__r.Proposal_Id__c;
            response.review.projectTitle = mapping.Proposal__r.Project_Title__c;
            response.review.outcomeReviewDate = mapping.Proposal__r.Outcome_Review_Date__c;
            response.review.status = mapping.Outcome_Review_Status__c;
            response.review.recommendation = mapping.Outcome_Review_Recommendation__c;
            response.review.comments = mapping.Outcome_Review_Comments__c;
            response.review.submittedDate = mapping.Outcome_Review_Submitted_Date__c;

            // GetOutcomesByProposalAPI reads proposalId from RestContext.request, so hand it a request
            // carrying the proposal this mapping is for (never anything the caller supplied), then restore.
            RestRequest original = RestContext.request;
            RestRequest forProposal = new RestRequest();
            forProposal.params.put('proposalId', String.valueOf(mapping.Proposal__c));
            RestContext.request = forProposal;
            GetOutcomesByProposalAPI.OutcomesByProposalResponseWrapper outcomes;
            try {
                outcomes = GetOutcomesByProposalAPI.getOutcomes();
            } finally {
                RestContext.request = original;
            }

            if (outcomes == null || outcomes.success != true) {
                response.success = false;
                response.message = outcomes == null ? 'Unable to load outcomes.' : outcomes.message;
                return response;
            }
            response.outcomes = outcomes.outcomes;
            response.totalRecords = outcomes.totalRecords;
            response.success = true;
            response.message = 'Outcomes retrieved successfully.';
        } catch (Exception e) {
            response.success = false;
            response.message = 'Error retrieving outcomes: ' + e.getMessage();
        }
        return response;
    }

    global class OutcomeReviewOutcomesResponse {
        global Boolean success;
        global String message;
        global Integer totalRecords;
        global ReviewSummary review;
        global List<GetOutcomesByProposalAPI.OutcomeWrapper> outcomes;
    }

    global class ReviewSummary {
        global Id reviewerMappingId;
        global Id proposalId;
        global String proposalNumber;
        global String projectTitle;
        global Date outcomeReviewDate;
        global String status;
        global String recommendation;
        global String comments;
        global Date submittedDate;
    }
}