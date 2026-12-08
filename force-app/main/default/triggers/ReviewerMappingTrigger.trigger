/*
    1. This trigger is used to copy the Question Line Items from Yearly Scheme to Request Reviewer Response Line Items.
    2. For Ex-Grantee reviewers, all questions are copied.
    3. For Peer reviewers (International), only questions marked as visible to peer reviewers are copied.
*/

trigger ReviewerMappingTrigger on Reviewer_Mapping__c (after insert,after update) {
    if (Trigger.isAfter && Trigger.isInsert) {
        ReviewerMappingTriggerHandler.createReviewerResponseLineItems(Trigger.new);
        NotificationHandler.handleReminderTracker(Trigger.new, Trigger.oldMap, true);
        ReviewerMappingTriggerHandler.handleRejectedStatus(Trigger.new,null);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
         ReviewerMappingTriggerHandler.handleAfterUpdate(Trigger.new, Trigger.oldMap);
        NotificationHandler.handleReminderTracker(Trigger.new, Trigger.oldMap, false);
        ReviewerMappingTriggerHandler.handleRejectedStatus(Trigger.new,Trigger.oldMap);
        // Outcome Review: notification + email when Outcome_Review_Status__c becomes 'Initiate'.
        OutcomeReviewHandler.onMappingInitiated(Trigger.new, Trigger.oldMap);
        // Outcome Review: task on the Proposal + bell notification to its Grants Team Members when it becomes 'Reviewed'.
        OutcomeReviewHandler.onMappingReviewed(Trigger.new, Trigger.oldMap);
    }
    
}