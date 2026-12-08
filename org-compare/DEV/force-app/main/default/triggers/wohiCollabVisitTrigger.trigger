trigger wohiCollabVisitTrigger on WOHI_Collaborator_Visit__c (before insert, before update, after update) {
    if (Trigger.isBefore) {
        ServiceRequestStatusDateHandler.stamp(Trigger.new, Trigger.oldMap);
    }
    if (Trigger.isAfter) {
            if (Trigger.isUpdate) {
                FieldHistoryTrackerUtil.trackChanges(Trigger.new, Trigger.oldMap);
            }
    }
}