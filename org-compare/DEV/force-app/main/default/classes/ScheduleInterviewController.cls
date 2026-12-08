public with sharing class ScheduleInterviewController {

    // Fallback status when the caller doesn't send one.
    private static final String DEFAULT_INTERVIEW_STATUS = 'Upcoming';
    private static final String INTERVIEW_STAGE_SCHEDULED = 'Interview Scheduled';

    @AuraEnabled
    public static Result scheduleInterview(
        Id proposalId, Datetime startDateTime, Datetime endDateTime, String status, Boolean online, String venue
    ) {

        if (proposalId == null) {
            throw new AuraHandledException('Please select a Proposal.');
        }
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

        // Every committee member tied to this proposal - one evaluation row per member.
        // (Type__c = 'DCM' filter removed per instruction - was previously limiting this
        // to DCM-type members only.)
        List<Proposal_Committee__c> dcmMembers = [
            SELECT Id
            FROM Proposal_Committee__c
            WHERE Proposal__c = :proposalId
        ];

        if (dcmMembers.isEmpty()) {
            throw new AuraHandledException('No committee members found');
        }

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
            Online__c = online == true,
            Venue__c = String.isBlank(venue) ? null : venue.trim()
        );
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

    public class Result {
        @AuraEnabled public Id interviewId;
        @AuraEnabled public Integer evaluationCount;

        public Result(Id interviewId, Integer evaluationCount) {
            this.interviewId = interviewId;
            this.evaluationCount = evaluationCount;
        }
    }
}