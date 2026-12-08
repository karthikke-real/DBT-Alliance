trigger additionalParticipantTrigger on Additional_Partcipant__c(after insert, after update) {
    if (Trigger.isAfter && Trigger.isInsert) {
        additionalParticipantTriggerHandler.sendInvitationEmails(Trigger.new);
        MCGRACNotificationHandler.sendNotifications(Trigger.new, null);
        MCGCoordinatorNotificationHandler.sendNotifications(Trigger.new, null);
        MCGCollaboratorNotificationHandler.sendNotifications(Trigger.new, null);
        MCGAlternateNotificationHandler.sendNotifications(Trigger.new, null);
        additionalParticipantTriggerHandler.sendInvitationContactEmails(Trigger.new);
       // additionalParticipantTriggerHandler.sendFullInvitationEmails(Trigger.new); commented bcz(Not to trigger email for adding referee for full)
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        additionalParticipantTriggerHandler.sendInvitationEmails(Trigger.new, Trigger.oldMap);
        MCGRACNotificationHandler.sendNotifications(Trigger.new, Trigger.oldMap);
        MCGCoordinatorNotificationHandler.sendNotifications(Trigger.new, Trigger.oldMap);
        MCGCollaboratorNotificationHandler.sendNotifications(Trigger.new, Trigger.oldMap);
        MCGAlternateNotificationHandler.sendNotifications(Trigger.new, Trigger.oldMap);
        additionalParticipantTriggerHandler.sendInvitationContactEmails(Trigger.new, Trigger.oldMap);
       // additionalParticipantTriggerHandler.sendFullInvitationEmails(Trigger.new, Trigger.oldMap); commented bcz(Not to trigger email for adding referee for full)
    }
}






/*
trigger additionalParticipantTrigger on Additional_Partcipant__c(after insert, after update) {
    if (Trigger.isAfter && Trigger.isInsert) {
        additionalParticipantTriggerHandler.sendInvitationEmails(Trigger.new);
        additionalParticipantTriggerHandler.sendInvitationContactEmails(Trigger.new);
    }
    if (Trigger.isAfter && Trigger.isUpdate) {
        additionalParticipantTriggerHandler.sendInvitationEmails(Trigger.new, Trigger.oldMap);
        additionalParticipantTriggerHandler.sendInvitationContactEmails(Trigger.new, Trigger.oldMap);
    }
}*/









/*
trigger additionalParticipantTrigger on Additional_Partcipant__c(after insert) {
	 if (Trigger.isAfter && Trigger.isInsert) {
        additionalParticipantTriggerHandler.sendInvitationEmails(Trigger.new);
    }
}*/