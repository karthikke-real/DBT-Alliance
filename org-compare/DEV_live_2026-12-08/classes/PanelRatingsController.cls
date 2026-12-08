/**
 * Read-only backing for the "Panel Ratings" popup (Committee Pack tab, myEligibilityChecks) -
 * shows, per committee member assigned to the Proposal, their Committee Master name, Type,
 * I-DCM flag, and the rating they submitted via SubmitCommitteeInterviewRatingAPI
 * (Proposal_Committee__c.Committee_Interview_Rating__c / ...Rating_Submitted__c), plus the
 * Proposal's own Committee_Overall_Interview_Score__c.
 */
public with sharing class PanelRatingsController {

    @AuraEnabled(cacheable=true)
    public static PanelRatingsResponseWrapper getPanelRatings(Id proposalId) {
        PanelRatingsResponseWrapper response = new PanelRatingsResponseWrapper();
        if (proposalId == null) {
            return response;
        }

        Proposal__c proposal = [
            SELECT Committee_Overall_Interview_Score__c
            FROM Proposal__c
            WHERE Id = :proposalId
        ];
        response.overallScore = proposal.Committee_Overall_Interview_Score__c;

        for (Proposal_Committee__c pc : [
            SELECT Id, Type__c, I_DCM__c, Commitee_Member_Name__c, Conflict_Status__c,
                   Committee_Interview_Rating__c, Committee_Interview_Rating_Submitted__c,
                   Committee_Member__r.Committee_Master__r.First_Name__c,
                   Committee_Member__r.Committee_Master__r.Last_Name__c
            FROM Proposal_Committee__c
            WHERE Proposal__c = :proposalId
            ORDER BY Type__c ASC, Commitee_Member_Name__c ASC
        ]) {
            PanelRatingRowWrapper w = new PanelRatingRowWrapper();
            w.id = pc.Id;
            w.committeeMasterName = buildMasterName(pc);
            w.type = pc.Type__c;
            w.iDcm = pc.I_DCM__c;
            w.conflictStatus = pc.Conflict_Status__c;
            w.rating = pc.Committee_Interview_Rating__c;
            w.ratingSubmitted = pc.Committee_Interview_Rating_Submitted__c == true;
            response.rows.add(w);
        }
        return response;
    }

    // Falls back to Commitee_Member_Name__c (the Proposal_Committee__c's own denormalized name
    // field) when the Committee_Member__c -> Committee_Master__c chain isn't resolvable.
    private static String buildMasterName(Proposal_Committee__c pc) {
        String firstName = (pc.Committee_Member__r != null && pc.Committee_Member__r.Committee_Master__r != null)
            ? pc.Committee_Member__r.Committee_Master__r.First_Name__c
            : null;
        String lastName = (pc.Committee_Member__r != null && pc.Committee_Member__r.Committee_Master__r != null)
            ? pc.Committee_Member__r.Committee_Master__r.Last_Name__c
            : null;
        String fullName = (String.isNotBlank(firstName) ? firstName : '')
            + (String.isNotBlank(firstName) && String.isNotBlank(lastName) ? ' ' : '')
            + (String.isNotBlank(lastName) ? lastName : '');
        fullName = fullName.trim();
        return String.isNotBlank(fullName) ? fullName : pc.Commitee_Member_Name__c;
    }

    public class PanelRatingRowWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String committeeMasterName;
        @AuraEnabled public String type;
        @AuraEnabled public Boolean iDcm;
        @AuraEnabled public String conflictStatus;
        @AuraEnabled public Decimal rating;
        @AuraEnabled public Boolean ratingSubmitted;
    }

    public class PanelRatingsResponseWrapper {
        @AuraEnabled public Decimal overallScore;
        @AuraEnabled public List<PanelRatingRowWrapper> rows = new List<PanelRatingRowWrapper>();
    }
}