public with sharing class RMSchemesApplicationsController {

    public class SchemeItemOption {
        @AuraEnabled public String value; // Proposal__c record type DeveloperName
        @AuraEnabled public String label;
    }

    public class RMApplicationWrapper {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalName;
        @AuraEnabled public String proposalIdDisplay;
        @AuraEnabled public String recordTypeName;
        @AuraEnabled public String recordTypeDeveloperName;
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
        // Eligibility Check sub-tabs. eligible = Proposal.Eligible__c (>= 2 Eligible, none Not Eligible).
        @AuraEnabled public Boolean eligible = false;
        @AuraEnabled public String myVerdict;                  // my own Eligible / Not Eligible / Conflict (submitted only)
        @AuraEnabled public Integer submittedNonConflictCount = 0;
        @AuraEnabled public Boolean eligibleFromOthers = false; // another member submitted Eligible
        @AuraEnabled public Boolean hasConflict = false;        // any member submitted Conflict
    }

    // Every Proposal__c on the three RM record types - deliberately NOT filtered by
    // Application_Stages__c or by who the proposal is assigned to; the LWC buckets rows into tabs
    // by Proposal_Status__c.
    @AuraEnabled(cacheable=true)
    public static List<RMApplicationWrapper> getRMApplications() {
        List<Proposal__c> proposals = [
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, LastModifiedDate, Eligible__c,
                   RecordType.Name, RecordType.DeveloperName,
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
        Set<Id> eligibleFromOthers = new Set<Id>();
        Set<Id> conflictProposals = new Set<Id>();
        Map<Id, Integer> submittedNonConflict = new Map<Id, Integer>();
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
                SELECT Id, Proposal__c, Status__c, Eligible_For_Prelim__c, Grants_Team_Members__r.User__c
                FROM Grants_Team_Response__c
                WHERE Proposal__c IN :proposalIds
            ]) {
                if (resp.Grants_Team_Members__r.User__c == UserInfo.getUserId()) {
                    myResponseByProposal.put(resp.Proposal__c, resp);
                } else if (resp.Status__c == 'Submitted' && resp.Eligible_For_Prelim__c == 'Eligible') {
                    eligibleFromOthers.add(resp.Proposal__c);
                }
                if (resp.Status__c == 'Submitted') {
                    if (resp.Eligible_For_Prelim__c == 'Conflict') {
                        conflictProposals.add(resp.Proposal__c);
                    } else {
                        Integer n = submittedNonConflict.get(resp.Proposal__c);
                        submittedNonConflict.put(resp.Proposal__c, n == null ? 1 : n + 1);
                    }
                }
            }
        }

        List<RMApplicationWrapper> results = new List<RMApplicationWrapper>();
        for (Proposal__c p : proposals) {
            RMApplicationWrapper row = new RMApplicationWrapper();
            row.proposalId = p.Id;
            row.proposalName = p.Name;
            row.proposalIdDisplay = String.isNotBlank(p.Proposal_Id__c) ? p.Proposal_Id__c : p.Name;
            row.recordTypeName = p.RecordType.Name;
            row.recordTypeDeveloperName = p.RecordType.DeveloperName;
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
                row.myVerdict = mine.Status__c == 'Submitted' ? mine.Eligible_For_Prelim__c : null;
            }
            row.eligible = p.Eligible__c == true;
            row.eligibleFromOthers = eligibleFromOthers.contains(p.Id);
            row.hasConflict = conflictProposals.contains(p.Id);
            row.submittedNonConflictCount = submittedNonConflict.containsKey(p.Id) ? submittedNonConflict.get(p.Id) : 0;
            results.add(row);
        }
        return results;
    }

    // Dropdown options = the RM Proposal record types (value = DeveloperName, label = record type name),
    // whether or not they have proposals yet.
    @AuraEnabled(cacheable=true)
    public static List<SchemeItemOption> getRMSchemeItems() {
        List<SchemeItemOption> options = new List<SchemeItemOption>();
        for (RecordType rt : [
            SELECT DeveloperName, Name
            FROM RecordType
            WHERE SobjectType = 'Proposal__c' AND IsActive = true
            AND DeveloperName IN :RMProposalStageService.RM_RECORD_TYPES
            ORDER BY Name
        ]) {
            SchemeItemOption option = new SchemeItemOption();
            option.value = rt.DeveloperName;
            option.label = rt.Name;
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