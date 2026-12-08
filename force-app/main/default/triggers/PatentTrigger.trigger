trigger PatentTrigger on Patents__c (after insert,after update) {
if (Trigger.isAfter && Trigger.isInsert) {
        // Handler respects GenericApplicantAssociationHandler.bypassAssociationSync
        // (set by APIs that insert both APA-tagged and Contact-tagged records themselves)

        GenericApplicantAssociationHandler.syncAssociationRecords(
            'Patents__c',
            Trigger.new
        );
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
       ResubmitNotificationHandler.createNotifications(Trigger.new,Trigger.oldMap,'Upload_Status__c','patent');
       DocumentResubmittedHandler.notifyGrantsTeam(Trigger.new, Trigger.oldMap, 'Patents__c');
    }
}