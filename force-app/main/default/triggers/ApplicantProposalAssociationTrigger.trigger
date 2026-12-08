trigger ApplicantProposalAssociationTrigger on Applicant_Proposal_Association__c(before insert, before update, after insert, after update) {

    if (Trigger.isAfter) {
        if (Trigger.isUpdate) {
            FieldHistoryTrackerUtil.trackChanges(Trigger.new, Trigger.oldMap);
            // Sends only when Notify_through_Email__c flips to true
            ApplicantProposalAssociationHandler.sendNomineeInvitationEmails(Trigger.new, Trigger.oldMap);
            MCGTeamPIInvitationHandler.sendTeamPIInvitationEmails(Trigger.new, Trigger.oldMap);
            // MCG / CCG / CDG: tell the Team Lead PI when an invited Team PI / Co-Investigator declines
            CollaborativeInvitationDeclineNotifier.onDeclined(Trigger.new, Trigger.oldMap);
            // Last applicant submits Pre-Interview documentation -> Task + bell notification for the Primary GT
            PreInterviewDocsSubmittedHandler.onSubmitted(Trigger.new, Trigger.oldMap);
        }

        if (Trigger.isInsert) {
            ApplicantProposalAssociationHandler.copyDocumentsFromYearlyScheme(Trigger.new);
            // Sends only when created with Notify_through_Email__c = true
            ApplicantProposalAssociationHandler.sendNomineeInvitationEmails(Trigger.new, null);
            MCGTeamPIInvitationHandler.sendTeamPIInvitationEmails(Trigger.new, null);
            // MCG / CCG / CDG Team Lead PI -> create their Applicant_Host_Association__c
            CollaborativeHostAssociationCreator.createForTeamLeadPI(Trigger.new);
        }
    }
}