trigger OtherGrantTrigger on Other_Grants__c (after update) {
  if (Trigger.isAfter && Trigger.isUpdate) {
       ResubmitNotificationHandler.createNotifications(Trigger.new,Trigger.oldMap,'Status__c','other grant');
       DocumentResubmittedHandler.notifyGrantsTeam(Trigger.new, Trigger.oldMap, 'Other_Grants__c');
    }
}