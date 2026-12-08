trigger InterviewTrigger on Interview__c (after insert) {
    // Interview-date invitation to the applicant - one per new Interview, so a reschedule
    // (a second Interview on the same Proposal) emails again.
    InterviewInvitationHandler.handleNewInterviews(Trigger.new);
}