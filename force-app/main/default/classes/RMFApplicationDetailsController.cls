public with sharing class RMFApplicationDetailsController {

    // Same data as the RMG / RMTB pages plus the nominee and the Salary / Training / Miscellaneous
    // budget split, guarded to the RM Fellowships record type.
    @AuraEnabled(cacheable=true)
    public static RMGApplicationDetailsController.DetailsWrapper getRMFApplicationDetails(Id proposalId) {
        return RMGApplicationDetailsController.buildDetails(proposalId, 'RM_Fellowships_RMF');
    }
}