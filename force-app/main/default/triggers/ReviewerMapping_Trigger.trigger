trigger ReviewerMapping_Trigger on Reviewer_Mapping__c (after insert) {
    
     if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            NotificationHandler.createNotifications('Reviewer_Mapping__c', Trigger.new);
        }
    }

}