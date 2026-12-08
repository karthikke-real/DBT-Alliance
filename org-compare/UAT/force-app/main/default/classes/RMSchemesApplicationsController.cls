public with sharing class RMSchemesApplicationsController {

    public class SchemeItemOption {
        @AuraEnabled public Id value;
        @AuraEnabled public String label;
    }

    public class RMApplicationWrapper {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalName;
        @AuraEnabled public String proposalIdDisplay;
        @AuraEnabled public String recordTypeName;
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public String yearlyScheme;
        @AuraEnabled public String yearlyYear;
        @AuraEnabled public Id schemeItemId;
        @AuraEnabled public String schemeItemName;
        @AuraEnabled public String applicantName;
        @AuraEnabled public Id applicantContactId;
        @AuraEnabled public Datetime lastModifiedDate;
        // Current user's own Grants_Team_Response__c for this proposal (null when not on the team).
        @AuraEnabled public Id myResponseId;
        @AuraEnabled public String myResponseStatus;
    }

    // Every Proposal__c on the three RM record types - deliberately NOT filtered by
    // Application_Stages__c or by who the proposal is assigned to; the LWC buckets rows into tabs
    // by Proposal_Status__c.
    @AuraEnabled(cacheable=true)
    public static List<RMApplicationWrapper> getRMApplications() {
        List<Proposal__c> proposals = [
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, LastModifiedDate,
                   RecordType.Name,
                   Yearly_Scheme__r.Name, Yearly_Scheme__r.Year__r.Name,
                   Yearly_Scheme__r.Scheme_Items__c, Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE RecordType.DeveloperName IN :RMProposalStageService.RM_RECORD_TYPES
            ORDER BY LastModifiedDate DESC
            LIMIT 2000
        ];

        Set<Id> proposalIds = new Map<Id, Proposal__c>(proposals).keySet();

        Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
        Map<Id, Grants_Team_Response__c> myResponseByProposal = new Map<Id, Grants_Team_Response__c>();
        if (!proposalIds.isEmpty()) {
            for (Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c, Contact__c, Contact__r.Name
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds
                AND Contact__c != null
                ORDER BY CreatedDate ASC
            ]) {
                if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                    applicantByProposal.put(apa.Proposal__c, apa);
                }
            }
            for (Grants_Team_Response__c resp : [
                SELECT Id, Proposal__c, Status__c
                FROM Grants_Team_Response__c
                WHERE Proposal__c IN :proposalIds
                AND Grants_Team_Members__r.User__c = :UserInfo.getUserId()
            ]) {
                myResponseByProposal.put(resp.Proposal__c, resp);
            }
        }

        List<RMApplicationWrapper> results = new List<RMApplicationWrapper>();
        for (Proposal__c p : proposals) {
            RMApplicationWrapper row = new RMApplicationWrapper();
            row.proposalId = p.Id;
            row.proposalName = p.Name;
            row.proposalIdDisplay = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            row.recordTypeName = p.RecordType.Name;
            row.proposalStatus = String.isNotBlank(p.Proposal_Status__c) ? p.Proposal_Status__c : 'Draft';
            row.lastModifiedDate = p.LastModifiedDate;
            if (p.Yearly_Scheme__r != null) {
                row.yearlyScheme = p.Yearly_Scheme__r.Name;
                row.yearlyYear = p.Yearly_Scheme__r.Year__r != null ? p.Yearly_Scheme__r.Year__r.Name : null;
                row.schemeItemId = p.Yearly_Scheme__r.Scheme_Items__c;
                row.schemeItemName = p.Yearly_Scheme__r.Scheme_Items__r != null
                    ? p.Yearly_Scheme__r.Scheme_Items__r.Name
                    : null;
            }
            Applicant_Proposal_Association__c apa = applicantByProposal.get(p.Id);
            if (apa != null) {
                row.applicantName = apa.Contact__r.Name;
                row.applicantContactId = apa.Contact__c;
            }
            Grants_Team_Response__c mine = myResponseByProposal.get(p.Id);
            if (mine != null) {
                row.myResponseId = mine.Id;
                row.myResponseStatus = mine.Status__c;
            }
            results.add(row);
        }
        return results;
    }

    // Every RM Scheme Item (Sub-Scheme), whether or not it has proposals yet.
    @AuraEnabled(cacheable=true)
    public static List<SchemeItemOption> getRMSchemeItems() {
        List<SchemeItemOption> options = new List<SchemeItemOption>();
        for (Scheme_Items__c item : [
            SELECT Id, Name
            FROM Scheme_Items__c
            WHERE Name IN :RMProposalStageService.RM_SCHEME_ITEM_NAMES
            ORDER BY Name
        ]) {
            SchemeItemOption option = new SchemeItemOption();
            option.value = item.Id;
            option.label = item.Name;
            options.add(option);
        }
        return options;
    }

    @AuraEnabled
    public static void advanceStage(Id proposalId, String currentStatus) {
        RMProposalStageService.advance(proposalId, currentStatus);
    }

    @AuraEnabled
    public static void rejectProposal(Id proposalId, String currentStatus, String reasonForRejection) {
        RMProposalStageService.reject(proposalId, currentStatus, reasonForRejection);
    }
}