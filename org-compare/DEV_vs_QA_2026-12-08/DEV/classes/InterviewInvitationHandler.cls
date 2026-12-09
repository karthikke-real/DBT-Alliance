public class InterviewInvitationHandler {

    // Called from InterviewTrigger (after insert). The FIRST Interview__c for a proposal no longer
    // emails automatically - that invitation is now sent manually, from the Interview Scheduled
    // tab's own "Send Email" button (MyEligibilityChecksController.sendInterviewInvitationEmails),
    // per instruction. A RESCHEDULE (a proposal that already had an earlier Interview__c before this
    // one) still emails automatically here, with its own new date - unchanged from before.
    public static void handleNewInterviews(List<Interview__c> newInterviews) {
        Set<Id> proposalIds = new Set<Id>();
        Set<Id> newInterviewIds = new Set<Id>();
        for (Interview__c interview : newInterviews) {
            if (interview.Proposal__c != null) {
                proposalIds.add(interview.Proposal__c);
            }
            newInterviewIds.add(interview.Id);
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        // Reschedule detection: a proposal only qualifies for the automatic email if it already had
        // an Interview__c record before this trigger batch - i.e. this is at least its second one.
        Set<Id> rescheduledProposalIds = new Set<Id>();
        for (Interview__c priorInterview : [
            SELECT Proposal__c
            FROM Interview__c
            WHERE Proposal__c IN :proposalIds
            AND Id NOT IN :newInterviewIds
        ]) {
            rescheduledProposalIds.add(priorInterview.Proposal__c);
        }
        if (rescheduledProposalIds.isEmpty()) {
            return;
        }

        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c, Project_Title__c, Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id IN :rescheduledProposalIds
            AND Proposal_Status__c = 'Interview'
            AND Interview_Stage__c = 'Interview Scheduled'
        ]);
        if (proposals.isEmpty()) {
            return;
        }

        Map<Id, Applicant_Proposal_Association__c> apaByProposal = new Map<Id, Applicant_Proposal_Association__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Proposal__c, Contact__c, Contact__r.Email, Contact__r.LastName
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposals.keySet()
            AND Is_Coordinator__c = true
            AND Contact__c != null
        ]) {
            if (!apaByProposal.containsKey(apa.Proposal__c)) {
                apaByProposal.put(apa.Proposal__c, apa);
            }
        }

        // Interview_Acknowledgement_Valid_Till__c is a formula (CreatedDate + 3) - read it back from the
        // database rather than trusting Trigger.new.
        Map<Id, Interview__c> acknowledgementByInterview = new Map<Id, Interview__c>([
            SELECT Id, Interview_Acknowledgement_Valid_Till__c
            FROM Interview__c
            WHERE Id IN :newInterviews
        ]);

        String senderName = UserInfo.getName();
        List<InterviewInvitationQueueable.EmailData> emails = new List<InterviewInvitationQueueable.EmailData>();

        for (Interview__c interview : newInterviews) {
            Proposal__c proposal = proposals.get(interview.Proposal__c);
            Applicant_Proposal_Association__c apa = apaByProposal.get(interview.Proposal__c);

            if (proposal == null || apa == null || String.isBlank(apa.Contact__r.Email)) {
                continue;
            }

            InterviewInvitationQueueable.EmailData email = new InterviewInvitationQueueable.EmailData();
            email.email = apa.Contact__r.Email;
            email.applicantLastName = apa.Contact__r.LastName;
            email.applicationId = proposal.Proposal_Id__c;
            email.schemeName = proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name : '';
            email.projectTitle = proposal.Project_Title__c;
            email.interviewDate = formatInterviewDate(interview.Start_Date_Time__c, interview.End_Date_Time__c);
            email.interviewLocation = formatLocation(interview.Online__c, interview.Venue__c);
            email.interviewDateRange = formatDateRange(interview.Start_Date_Time__c, interview.End_Date_Time__c);
            email.acknowledgementValidTill = formatDate(
                acknowledgementByInterview.get(interview.Id)?.Interview_Acknowledgement_Valid_Till__c
            );
            email.senderName = senderName;
            emails.add(email);
        }

        if (!emails.isEmpty()) {
            System.enqueueJob(new InterviewInvitationQueueable(emails));
        }
    }

    // Fills "The interviews will be held {Interview_Location} {Interview_Date_Range}."
    private static String formatLocation(Boolean online, String venue) {
        String cleanVenue = String.isBlank(venue) ? null : venue.trim();
        if (online == true) {
            return cleanVenue == null ? 'online' : 'online (' + cleanVenue + ')';
        }
        return cleanVenue == null ? 'in-person (venue to be communicated)' : 'in-person in ' + cleanVenue;
    }

    private static String formatDateRange(Datetime startDateTime, Datetime endDateTime) {
        if (startDateTime == null) {
            return '';
        }
        String startDate = startDateTime.format('d MMMM yyyy');
        String startTime = startDateTime.format('h:mm a');
        if (endDateTime == null) {
            return 'on ' + startDate + ' at ' + startTime;
        }
        String endDate = endDateTime.format('d MMMM yyyy');
        String endTime = endDateTime.format('h:mm a');
        if (startDate == endDate) {
            return 'on ' + startDate + ', from ' + startTime + ' to ' + endTime;
        }
        return 'between ' + startDate + ' at ' + startTime + ' and ' + endDate + ' at ' + endTime;
    }

    private static String formatDate(Date value) {
        return value == null ? '' : Datetime.newInstance(value, Time.newInstance(0, 0, 0, 0)).format('d MMMM yyyy');
    }

    private static String formatInterviewDate(Datetime startDateTime, Datetime endDateTime) {
        if (startDateTime == null) {
            return '';
        }

        String result = startDateTime.format('dd/MM/yyyy h:mm a');
        if (endDateTime != null) {
            result += ' - ' + endDateTime.format('h:mm a');
        }
        return result;
    }
}