trigger ProjectMilestoneTrigger on Project_Milestone__c(before insert, before update) {

    if (Trigger.isBefore) {
        ServiceRequestStatusDateHandler.stamp(Trigger.new, Trigger.oldMap);
    }
}