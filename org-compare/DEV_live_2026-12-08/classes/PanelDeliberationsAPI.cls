// Panel Deliberations & Consensus list (committee portal).
//
// GET /services/apexrest/panelDeliberations?committeeMasterId=<Committee_Master__c Id>
//
// Path walked:
//   Committee_Master__c
//     -> Committee_Member__c      (Committee_Master__c lookup)
//       -> Proposal_Committee__c  (Committee_Member__c lookup)  -> My Score = Committee_Interview_Rating__c
//         -> Proposal__c          (Proposal__c lookup)          -> Applicant ID = Proposal_Id__c
//                                                               -> Committee Avg = Committee_Overall_Interview_Score__c
//
// One row per Proposal_Committee__c. A null score means "Pending" in the UI.
@RestResource(urlMapping='/panelDeliberations/*')
global without sharing class PanelDeliberationsAPI {

    @HttpGet
    global static ResponseWrapper getPanelDeliberations() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            String committeeMasterId = RestContext.request.params.get('committeeMasterId');
            if (String.isBlank(committeeMasterId)) {
                return fail(response, 'committeeMasterId is required', 400);
            }
            Id masterId;
            try {
                masterId = Id.valueOf(committeeMasterId.trim());
            } catch (Exception e) {
                return fail(response, 'committeeMasterId is not a valid Id', 400);
            }
            if (masterId.getSobjectType() != Committee_Master__c.SObjectType) {
                return fail(response, 'committeeMasterId must be a Committee_Master__c Id', 400);
            }

            for (Proposal_Committee__c pc : [
                SELECT Id, Committee_Member__c, Committee_Member__r.Committee_Master__c,
                       Committee_Interview_Rating__c,
                       Proposal__c, Proposal__r.Proposal_Id__c,
                       Proposal__r.Committee_Overall_Interview_Score__c
                FROM Proposal_Committee__c
                WHERE Committee_Member__r.Committee_Master__c = :masterId
                AND Proposal__c != NULL
                ORDER BY Proposal__r.CreatedDate DESC, CreatedDate DESC
            ]) {
                response.records.add(new PanelRecord(pc));
            }

            response.success = true;
            response.count = response.records.size();
            response.message = response.records.isEmpty() ? 'No records found for this committee' : 'Success';
            RestContext.response.statusCode = 200;
        } catch (Exception e) {
            fail(response, 'Error: ' + e.getMessage(), 500);
        }
        return response;
    }

    private static ResponseWrapper fail(ResponseWrapper response, String message, Integer statusCode) {
        response.success = false;
        response.message = message;
        if (RestContext.response != null) {
            RestContext.response.statusCode = statusCode;
        }
        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global Integer count;
        global List<PanelRecord> records;

        global ResponseWrapper() {
            this.success = false;
            this.count = 0;
            this.records = new List<PanelRecord>();
        }
    }

    global class PanelRecord {
        global Id proposalCommitteeId;
        global Id committeeMemberId;
        global Id committeeMasterId;
        global Id proposalRecordId;
        global String applicantId;        // Proposal__c.Proposal_Id__c
        global Decimal myScore;           // Proposal_Committee__c.Committee_Interview_Rating__c (null = Pending)
        global Decimal committeeAverage;  // Proposal__c.Committee_Overall_Interview_Score__c (null = Pending)

        global PanelRecord(Proposal_Committee__c pc) {
            this.proposalCommitteeId = pc.Id;
            this.committeeMemberId = pc.Committee_Member__c;
            this.committeeMasterId = pc.Committee_Member__r.Committee_Master__c;
            this.proposalRecordId = pc.Proposal__c;
            this.applicantId = pc.Proposal__r.Proposal_Id__c;
            this.myScore = pc.Committee_Interview_Rating__c;
            this.committeeAverage = pc.Proposal__r.Committee_Overall_Interview_Score__c;
        }
    }
}