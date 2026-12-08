public with sharing class InterviewCommitteeListController {

    @AuraEnabled(cacheable=true)
    public static CommitteeDataWrapper getCommitteeRecords(Id proposalId) {
        CommitteeDataWrapper wrapper = new CommitteeDataWrapper();
        if (proposalId == null) {
            return wrapper;
        }
        for (Proposal_Committee__c pc : [
            SELECT Id, Commitee_Member_Name__c, Type__c, Status__c, Committee_Reviewer__c, I_DCM__c,
                   Reviewer_Response__c, Conflict_Status__c, Reason_for_conflict__c
            FROM Proposal_Committee__c
            WHERE Proposal__c = :proposalId
            ORDER BY Type__c ASC, Commitee_Member_Name__c ASC
        ]) {
            wrapper.records.add(new CommitteeRowWrapper(pc));
        }
        List<Proposal__c> proposals = [SELECT DCM_Assignment_Status__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
        if (!proposals.isEmpty()) {
            wrapper.dcmAssignmentStatus = proposals[0].DCM_Assignment_Status__c;
        }
        return wrapper;
    }

    // Only I_DCM__c is ever written on the committee rows - every other column on this screen is
    // read-only. Saving also sets the Proposal's DCM Assignment Status: 'Assigned' while at least one
    // DCM is checked, 'Pending' when none are. The assignment can be edited and re-saved.
    @AuraEnabled
    public static void updateDcmRows(Id proposalId, String updatesJson) {
        List<DcmUpdate> updates;
        try {
            updates = String.isBlank(updatesJson)
                ? new List<DcmUpdate>()
                : (List<DcmUpdate>) JSON.deserialize(updatesJson, List<DcmUpdate>.class);
        } catch (JSONException e) {
            throw new AuraHandledException('Invalid changes: ' + e.getMessage());
        }
        if (updates.isEmpty()) {
            throw new AuraHandledException('No changes to save.');
        }
        // A DCM cannot be assigned once the proposal's interview date has passed (the latest Interview__c, compared by date).
        Boolean assigning = false;
        for (DcmUpdate u : updates) {
            if (u.iDcm == true) {
                assigning = true;
            }
        }
        if (assigning && proposalId != null) {
            List<Interview__c> interviews = [
                SELECT Start_Date_Time__c FROM Interview__c
                WHERE Proposal__c = :proposalId AND Start_Date_Time__c != null
                ORDER BY CreatedDate DESC LIMIT 1
            ];
            if (!interviews.isEmpty() && interviews[0].Start_Date_Time__c.date() < Date.today()) {
                throw new AuraHandledException('DCM cannot be assigned: the interview was on '
                    + interviews[0].Start_Date_Time__c.date().format() + ', which has already passed.');
            }
        }
        List<Proposal_Committee__c> recordsToUpdate = new List<Proposal_Committee__c>();
        for (DcmUpdate u : updates) {
            recordsToUpdate.add(new Proposal_Committee__c(Id = u.id, I_DCM__c = u.iDcm == true));
        }
        try {
            update recordsToUpdate;
            if (proposalId != null) {
                Integer dcmCount = [SELECT COUNT() FROM Proposal_Committee__c WHERE Proposal__c = :proposalId AND I_DCM__c = true];
                update new Proposal__c(Id = proposalId, DCM_Assignment_Status__c = dcmCount > 0 ? 'Assigned' : 'Pending');
            }
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save changes: ' + e.getDmlMessage(0));
        }
    }

    public class DcmUpdate {
        public Id id;
        public Boolean iDcm;
    }

    public class CommitteeDataWrapper {
        @AuraEnabled public List<CommitteeRowWrapper> records = new List<CommitteeRowWrapper>();
        @AuraEnabled public String dcmAssignmentStatus;
    }

    public class CommitteeRowWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String memberName;
        @AuraEnabled public String type;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean committeeReviewer;
        @AuraEnabled public Boolean iDcm;
        @AuraEnabled public String reviewerResponse;
        @AuraEnabled public String conflictStatus;
        @AuraEnabled public String conflictReason;

        public CommitteeRowWrapper(Proposal_Committee__c pc) {
            this.id = pc.Id;
            this.memberName = pc.Commitee_Member_Name__c;
            this.type = pc.Type__c;
            this.status = pc.Status__c;
            this.committeeReviewer = pc.Committee_Reviewer__c;
            this.iDcm = pc.I_DCM__c;
            this.reviewerResponse = pc.Reviewer_Response__c;
            this.conflictStatus = pc.Conflict_Status__c;
            this.conflictReason = pc.Reason_for_conflict__c;
        }
    }
}