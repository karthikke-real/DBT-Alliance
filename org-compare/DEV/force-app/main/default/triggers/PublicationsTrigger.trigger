trigger PublicationsTrigger on Publications__c(before insert, before update, after update, after insert) {
	if (Trigger.isAfter) {
        if (Trigger.isUpdate) {
            FieldHistoryTrackerUtil.trackChanges(Trigger.new, Trigger.oldMap);
            DocumentResubmittedHandler.notifyGrantsTeam(Trigger.new, Trigger.oldMap, 'Publications__c');
            ResubmitNotificationHandler.createNotifications(Trigger.new,Trigger.oldMap,'Status__c','publication');
        }
    }
    if (Trigger.isAfter && Trigger.isInsert) {
        GenericApplicantAssociationHandler.syncAssociationRecords(
            'Publications__c',
            Trigger.new
        );
        
    }
}