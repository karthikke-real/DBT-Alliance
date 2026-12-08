// Reviewer-facing API for the Outcome Review.
//
//   GET  /outcomeReview?reviewerId=<Reviewer__c Id>
//        Lists the reviewer's outcome reviews (Outcome_Review_Status__c Initiate or Reviewed, on
//        Approved mappings). Add &reviewerMappingId=<Id> to get just that one.
//        The proposal's outcomes themselves come from /GetOutcomesByProposal?proposalId=<proposalId>.
//
//   POST /outcomeReview   body: { "reviewerId": "...", "reviewerMappingId": "...",
//                                 "recommendation": "On-Track", "comments": "..." }
//        Saves the comments + recommendation and sets the mapping to Reviewed. Only allowed while the
//        mapping is Initiate and belongs to reviewerId, so a submitted review can't be overwritten.
@RestResource(urlMapping='/outcomeReview/*')
global without sharing class OutcomeReviewAPI {

    private static final Set<String> VALID_RECOMMENDATIONS = new Set<String>{
        'Suspend', 'On-Track', 'Off-Track', 'Needs Improvement'
    };

    @HttpGet
    global static ListResponse getOutcomeReviews() {
        ListResponse response = new ListResponse();
        response.reviews = new List<ReviewWrapper>();
        try {
            RestRequest req = RestContext.request;
            String reviewerId = req.params.get('reviewerId');
            String reviewerMappingId = req.params.get('reviewerMappingId');

            if (String.isBlank(reviewerId)) {
                response.success = false;
                response.message = 'reviewerId is required.';
                return response;
            }

            List<Reviewer_Mapping__c> mappings = [
                SELECT Id, Proposal__c, Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c,
                       Proposal__r.Outcome_Review_Date__c, Outcome_Review_Status__c,
                       Outcome_Review_Recommendation__c, Outcome_Review_Comments__c,
                       Outcome_Review_Submitted_Date__c
                FROM Reviewer_Mapping__c
                WHERE Reviewer__c = :reviewerId
                AND Grant_Member_Status__c = 'Approved'
                AND Outcome_Review_Status__c IN ('Initiate', 'Reviewed')
                ORDER BY Proposal__r.Outcome_Review_Date__c ASC
            ];
            for (Reviewer_Mapping__c mapping : mappings) {
                if (String.isNotBlank(reviewerMappingId) && mapping.Id != reviewerMappingId) {
                    continue;
                }
                ReviewWrapper wrapper = new ReviewWrapper();
                wrapper.reviewerMappingId = mapping.Id;
                wrapper.proposalId = mapping.Proposal__c;
                wrapper.proposalNumber = mapping.Proposal__r.Proposal_Id__c;
                wrapper.projectTitle = mapping.Proposal__r.Project_Title__c;
                wrapper.outcomeReviewDate = mapping.Proposal__r.Outcome_Review_Date__c;
                wrapper.status = mapping.Outcome_Review_Status__c;
                wrapper.recommendation = mapping.Outcome_Review_Recommendation__c;
                wrapper.comments = mapping.Outcome_Review_Comments__c;
                wrapper.submittedDate = mapping.Outcome_Review_Submitted_Date__c;
                response.reviews.add(wrapper);
            }
            response.success = true;
            response.message = 'OK';
        } catch (Exception e) {
            response.success = false;
            response.message = e.getMessage();
        }
        return response;
    }

    @HttpPost
    global static SubmitResponse submitOutcomeReview() {
        SubmitResponse response = new SubmitResponse();
        try {
            SubmitRequest body = (SubmitRequest) JSON.deserialize(
                RestContext.request.requestBody.toString(), SubmitRequest.class
            );

            if (String.isBlank(body.reviewerId) || String.isBlank(body.reviewerMappingId)) {
                return fail(response, 'reviewerId and reviewerMappingId are required.');
            }
            if (String.isBlank(body.comments)) {
                return fail(response, 'comments are required.');
            }
            if (String.isBlank(body.recommendation) || !VALID_RECOMMENDATIONS.contains(body.recommendation)) {
                return fail(response, 'recommendation must be one of: Suspend, On-Track, Off-Track, Needs Improvement.');
            }

            List<Reviewer_Mapping__c> mappings = [
                SELECT Id, Reviewer__c, Outcome_Review_Status__c
                FROM Reviewer_Mapping__c
                WHERE Id = :body.reviewerMappingId
                LIMIT 1
            ];
            if (mappings.isEmpty() || mappings[0].Reviewer__c != body.reviewerId) {
                return fail(response, 'No outcome review found for this reviewer.');
            }
            if (mappings[0].Outcome_Review_Status__c != 'Initiate') {
                return fail(response, 'This outcome review is not open for submission (status: '
                    + mappings[0].Outcome_Review_Status__c + ').');
            }

            update new Reviewer_Mapping__c(
                Id = mappings[0].Id,
                Outcome_Review_Comments__c = body.comments,
                Outcome_Review_Recommendation__c = body.recommendation,
                Outcome_Review_Status__c = 'Reviewed',
                Outcome_Review_Submitted_Date__c = Date.today()
            );
            response.success = true;
            response.message = 'Outcome review submitted.';
        } catch (Exception e) {
            response.success = false;
            response.message = e.getMessage();
        }
        return response;
    }

    private static SubmitResponse fail(SubmitResponse response, String message) {
        response.success = false;
        response.message = message;
        return response;
    }

    global class SubmitRequest {
        global String reviewerId;
        global String reviewerMappingId;
        global String recommendation;
        global String comments;
    }

    global class SubmitResponse {
        global Boolean success;
        global String message;
    }

    global class ListResponse {
        global Boolean success;
        global String message;
        global List<ReviewWrapper> reviews;
    }

    global class ReviewWrapper {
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