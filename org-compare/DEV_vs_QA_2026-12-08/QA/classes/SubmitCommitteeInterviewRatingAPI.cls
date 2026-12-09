/*
 * SubmitCommitteeInterviewRatingAPI
 * -----------------------------------------------------------------------
 * POST /services/apexrest/CommitteeInterviewRating/
 *      Body: { "proposalCommitteeId": "<Proposal_Committee__c Id>", "rating": 1..10 }
 *
 * "Submit Rating" on the committee Interview detail page. Saves the score to
 * Proposal_Committee__c.Committee_Interview_Rating__c and sets
 * Committee_Interview_Rating_Submitted__c = true.
 * The rating is a whole number from 1 to 10. A rating that is already submitted is not overwritten (409).
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/submitCommitteeInterviewRating/*')
global without sharing class SubmitCommitteeInterviewRatingAPI {

    @HttpPost
    global static ResponseWrapper submit() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
                RestContext.request.requestBody.toString()
            );

            Object idRaw = body.get('proposalCommitteeId');
            if (idRaw == null || String.isBlank(String.valueOf(idRaw))) {
                return fail(response, 400, 'proposalCommitteeId is required.');
            }
            Id committeeId;
            try {
                committeeId = Id.valueOf(String.valueOf(idRaw).trim());
            } catch (Exception e) {
                return fail(response, 400, 'proposalCommitteeId is not a valid Id.');
            }
            if (committeeId.getSobjectType() != Proposal_Committee__c.SObjectType) {
                return fail(response, 400, 'proposalCommitteeId must be a Proposal_Committee__c Id.');
            }

            Object ratingRaw = body.get('rating');
            if (ratingRaw == null || String.isBlank(String.valueOf(ratingRaw))) {
                return fail(response, 400, 'rating is required.');
            }
            Decimal rating;
            try {
                rating = Decimal.valueOf(String.valueOf(ratingRaw).trim());
            } catch (Exception e) {
                return fail(response, 400, 'rating must be a number.');
            }
            if (rating < 1 || rating > 10 || rating != rating.setScale(0)) {
                return fail(response, 400, 'rating must be a whole number from 1 to 10.');
            }

            List<Proposal_Committee__c> rows = [SELECT Id, Committee_Interview_Rating_Submitted__c 
                                                FROM Proposal_Committee__c WHERE Id = :committeeId LIMIT 1 FOR UPDATE];
            if (rows.isEmpty()) {
                return fail(response, 404, 'Proposal committee record not found.');
            }
            if (rows[0].Committee_Interview_Rating_Submitted__c == true) {
                return fail(response, 409, 'The interview rating has already been submitted.');
            }

            Proposal_Committee__c pc = new Proposal_Committee__c(
                Id = committeeId,
                Committee_Interview_Rating__c = rating,
                Committee_Interview_Rating_Submitted__c = true
            );
            update pc;

            response.success = true;
            response.message = 'Rating submitted.';
            response.proposalCommitteeId = committeeId;
            response.yourRating = rating;
            response.ratingSubmitted = true;
        } catch (Exception e) {
            return fail(response, 500, e.getMessage());
        }
        return response;
    }

    private static ResponseWrapper fail(ResponseWrapper response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global Id proposalCommitteeId;
        global Decimal yourRating;
        global Boolean ratingSubmitted;
    }
}