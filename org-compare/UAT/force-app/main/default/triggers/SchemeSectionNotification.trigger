trigger SchemeSectionNotification on Scheme_Section__c (after update) {
    NotificationHandler.createNotificationForSchemeSection(Trigger.new, Trigger.oldMap);
    SchemeSectionTriggerHandler.handleAfterUpdateofReopen(Trigger.new, Trigger.oldMap);
    // Reverse of the above: Reopen_Status__c going back to 'Closed' means the Applicant
    // resubmitted - alerts the Grants Team, not the Applicant.
    NotificationHandler.notifyGrantsTeamOnSectionResubmission(Trigger.new, Trigger.oldMap);
        // Nominee's Applicant CV completed - alerts the Supervisor(s) on the Proposal.
    NotificationHandler.notifySupervisorOnNomineeCVCompletion(Trigger.new, Trigger.oldMap);

}