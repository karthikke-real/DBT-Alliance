trigger UserDocumentsTrigger on User_Documents__c (after update) {
    // Grants Members are notified when the applicant hands a document back in after a Re-Submit request.
    DocumentResubmittedHandler.notifyGrantsTeam(Trigger.new, Trigger.oldMap, 'User_Documents__c');
}