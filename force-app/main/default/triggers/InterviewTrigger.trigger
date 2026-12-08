trigger InterviewTrigger on Interview__c (after insert) {
    // Old: Interview-date invitation to the applicant - one per new Interview, so a reschedule
    // (a second Interview on the same Proposal) emailed again automatically.
    // Now the invitation is sent only manually, from the "Send Email" button on the Interview Scheduled tab
    // (MyEligibilityChecksController.sendInterviewInvitationEmails), so creating an Interview sends nothing.
    // InterviewInvitationHandler is kept as-is; re-enable by restoring the call below.
    // InterviewInvitationHandler.handleNewInterviews(Trigger.new);
}