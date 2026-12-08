public with sharing class RMTBApplicationDetailsController {

    // Same data as the RMG page (questionnaire, host, CV, budget, participants, attachments),
    // guarded to the RM Travel Bursaries record type.
    @AuraEnabled(cacheable=true)
    public static RMGApplicationDetailsController.DetailsWrapper getRMTBApplicationDetails(Id proposalId) {
        return RMGApplicationDetailsController.buildDetails(proposalId, 'RM_Travel_Bursaries_RMTB');
    }
}