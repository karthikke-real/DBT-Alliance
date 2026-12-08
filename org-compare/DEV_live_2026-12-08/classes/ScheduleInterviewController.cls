public with sharing class ScheduleInterviewController {

    // Fallback status when the caller doesn't send one.
    private static final String DEFAULT_INTERVIEW_STATUS = 'Scheduled';
    private static final String INTERVIEW_STAGE_SCHEDULED = 'Interview Scheduled';
    private static final String CANCELLED_STATUS = 'Cancelled';
    // Only an interview that has not started being evaluated can be rescheduled or cancelled.
    private static final Set<String> CHANGEABLE_STATUSES = new Set<String>{ 'Upcoming', 'Scheduled' };

    @AuraEnabled
    public static Result scheduleInterview(
        Id proposalId, Datetime startDateTime, Datetime endDateTime, String status, Boolean online,
        String street, String city, String state, String postalCode, String country
    ) {

        if (proposalId == null) {
            throw new AuraHandledException('Please select a Proposal.');
        }
        validateDates(startDateTime, endDateTime);

        // Every committee member tied to this proposal - one evaluation row per member.
        // (Type__c = 'DCM' filter removed per instruction - was previously limiting this
        // to DCM-type members only.)
        List<Proposal_Committee__c> dcmMembers = [
            SELECT Id
            FROM Proposal_Committee__c
            WHERE Proposal__c = :proposalId
        ];

        // The Proposal must already be 'Interview Scheduled' when the Interview is inserted:
        // InterviewTrigger -> InterviewInvitationHandler only emails the applicant for proposals in
        // that stage. Staying in that stage on a reschedule is fine - the email fires per new
        // Interview record, not on the stage change.
        update new Proposal__c(Id = proposalId, Interview_Stage__c = INTERVIEW_STAGE_SCHEDULED);

        Interview__c interview = new Interview__c(
            Proposal__c = proposalId,
            Start_Date_Time__c = startDateTime,
            End_Date_Time__c = endDateTime,
            Status__c = String.isBlank(status) ? DEFAULT_INTERVIEW_STATUS : status,
            Online__c = online == true
        );
        applyAddress(interview, street, city, state, postalCode, country);
        insert interview;

        List<Proposal_Committee_Interview_Evaluation__c> evaluations =
            new List<Proposal_Committee_Interview_Evaluation__c>();
        for (Proposal_Committee__c member : dcmMembers) {
            evaluations.add(new Proposal_Committee_Interview_Evaluation__c(
                Interview__c = interview.Id,
                Proposal_Committee__c = member.Id
            ));
        }
        insert evaluations;

        return new Result(interview.Id, evaluations.size());
    }

    /** Prefill for the Reschedule form. */
    @AuraEnabled
    public static InterviewDetails getInterviewDetails(Id interviewId) {
        Interview__c interview = changeableInterview(interviewId);
        InterviewDetails details = new InterviewDetails();
        details.interviewId = interview.Id;
        details.proposalId = interview.Proposal__c;
        details.startDateTime = interview.Start_Date_Time__c;
        details.online = interview.Online__c;
        details.street = interview.Street__c;
        details.city = interview.City__c;
        details.state = interview.State__c;
        details.postalCode = interview.Postal_Code__c;
        details.country = interview.Country__c;
        return details;
    }

    /**
     * Reschedule: updates the same Interview__c. Its status, evaluation rows and the proposal's stage are left as they are.
     * An end time, when there is one, moves with the start so the duration is kept.
     */
    @AuraEnabled
    public static void updateInterview(
        Id interviewId, Datetime startDateTime, Boolean online,
        String street, String city, String state, String postalCode, String country
    ) {
        Interview__c interview = changeableInterview(interviewId);
        Datetime endDateTime = interview.End_Date_Time__c;
        if (endDateTime != null && startDateTime != null && interview.Start_Date_Time__c != null) {
            endDateTime = Datetime.newInstance(startDateTime.getTime() + endDateTime.getTime() - interview.Start_Date_Time__c.getTime());
        }
        validateDates(startDateTime, endDateTime);

        // A venue typed straight into Venue__c (no address parts, before or now) is not wiped.
        String venue = interview.Venue__c;
        Boolean hadAddress = String.isNotBlank(interview.Street__c) || String.isNotBlank(interview.City__c) || String.isNotBlank(interview.State__c)
            || String.isNotBlank(interview.Postal_Code__c) || String.isNotBlank(interview.Country__c);
        interview.Start_Date_Time__c = startDateTime;
        interview.End_Date_Time__c = endDateTime;
        interview.Online__c = online == true;
        applyAddress(interview, street, city, state, postalCode, country);
        if (interview.Venue__c == null && !hadAddress) {
            interview.Venue__c = venue;
        }
        save(interview);
    }

    /** Marks the interview Cancelled. The record, its evaluation rows and the proposal's stage stay. */
    @AuraEnabled
    public static void cancelInterview(Id interviewId) {
        Interview__c interview = changeableInterview(interviewId);
        interview.Status__c = CANCELLED_STATUS;
        save(interview);
    }

    private static Interview__c changeableInterview(Id interviewId) {
        List<Interview__c> interviews = [
            SELECT Id, Proposal__c, Status__c, Start_Date_Time__c, End_Date_Time__c, Online__c, Venue__c,
                   Street__c, City__c, State__c, Postal_Code__c, Country__c
            FROM Interview__c
            WHERE Id = :interviewId
        ];
        if (interviews.isEmpty()) {
            throw new AuraHandledException('The interview could not be found.');
        }
        if (!CHANGEABLE_STATUSES.contains(interviews[0].Status__c)) {
            throw new AuraHandledException('Only an Upcoming or Scheduled interview can be rescheduled or cancelled.');
        }
        return interviews[0];
    }

    private static void save(Interview__c interview) {
        try {
            update interview;
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        }
    }

    private static void validateDates(Datetime startDateTime, Datetime endDateTime) {
        if (startDateTime == null) {
            throw new AuraHandledException('Start Date & Time is required.');
        }
        // Compared as dates in the running user's time zone, so scheduling for later today is fine.
        Date today = Date.today();
        if (Date.valueOf(startDateTime.format('yyyy-MM-dd')) < today) {
            throw new AuraHandledException('Start Date cannot be earlier than today.');
        }
        if (endDateTime != null && Date.valueOf(endDateTime.format('yyyy-MM-dd')) < today) {
            throw new AuraHandledException('End Date cannot be earlier than today.');
        }
        if (endDateTime != null && endDateTime < startDateTime) {
            throw new AuraHandledException('End Date & Time cannot be before Start Date & Time.');
        }
    }

    // Street__c/City__c/State__c/Postal_Code__c/Country__c are the real storage - plain fields,
    // not the standard compound Address type, since UI API can't bind a form to a compound
    // field's generated component fields individually. Passed as flat parameters, not a wrapper
    // object - a nested Apex type as an @AuraEnabled parameter was silently arriving as all-null.
    // Venue__c is kept in sync as a flattened display string so InterviewInvitationHandler (email)
    // and InterviewHistoryController (UI) keep working unchanged.
    private static void applyAddress(
        Interview__c interview, String street, String city, String state, String postalCode, String country
    ) {
        interview.Street__c = street;
        interview.City__c = city;
        interview.State__c = state;
        interview.Postal_Code__c = postalCode;
        interview.Country__c = country;

        List<String> parts = new List<String>();
        for (String part : new List<String>{ street, city, state, postalCode, country }) {
            if (!String.isBlank(part)) {
                parts.add(part.trim());
            }
        }
        interview.Venue__c = parts.isEmpty() ? null : String.join(parts, ', ');
    }

    public class InterviewDetails {
        @AuraEnabled public Id interviewId;
        @AuraEnabled public Id proposalId;
        @AuraEnabled public Datetime startDateTime;
        @AuraEnabled public Boolean online;
        @AuraEnabled public String street;
        @AuraEnabled public String city;
        @AuraEnabled public String state;
        @AuraEnabled public String postalCode;
        @AuraEnabled public String country;
    }

    public class Result {
        @AuraEnabled public Id interviewId;
        @AuraEnabled public Integer evaluationCount;

        public Result(Id interviewId, Integer evaluationCount) {
            this.interviewId = interviewId;
            this.evaluationCount = evaluationCount;
        }
    }
}