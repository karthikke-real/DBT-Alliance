trigger ProposalCommiteeTrigger on Proposal_Committee__c (after insert,after update) {
     if (Trigger.isAfter && Trigger.isInsert) {
         NotificationHandler.createNotifications('Proposal_Committee__c', Trigger.new);
         ProposalCommitteeTriggerHandler.updateAllCommitteeResponseSubmitted(Trigger.new, null);
         // Committee assignment email now fires once, right here at creation (Peer Review) -
         // see ProposalTrigger, where the old Committee Review-transition email was removed.
         ProposalCommitteeTriggerHandler.sendCommitteeAssignmentEmailsOnCreate(Trigger.new);
          ProposalCommitteeTriggerHandler.enqueueCommitteeMasterEmail(Trigger.new,Trigger.oldMap);
     }
    if (Trigger.isAfter && Trigger.isUpdate) {
        NotificationHandler.createNotifications('Proposal_Committee__c', Trigger.new);
        // Sets Committee_Review_Submitted__c once 2+ Committee_Reviewer__c = true members have
        // submitted - does NOT touch Proposal_Status__c, that move to 'Chair/Co-Chair' (or
        // 'Rejected') stays a manual decision on the Committee Evaluation Responses screen.
        ProposalCommitteeTriggerHandler.updateCommitteeReviewSubmittedStatus(Trigger.new, Trigger.oldMap);
        ProposalCommitteeTriggerHandler.updateAllCommitteeResponseSubmitted(Trigger.new, Trigger.oldMap);
        ProposalCommitteeTriggerHandler.sendReviewerAssignmentEmails(Trigger.new, Trigger.oldMap);
        // Interview rating submitted -> when all No Conflict members have rated: flag on Proposal + Task/notification for Primary GT
        CommitteeRatingsCompletedHandler.onRatingSubmitted(Trigger.new, Trigger.oldMap);
        ProposalCommitteeTriggerHandler.enqueueCommitteeMasterEmail(Trigger.new,Trigger.oldMap);
    }
}