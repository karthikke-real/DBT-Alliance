/*
 * "Report submission acknowledgement": emails the applicant when a quarter's report is submitted,
 * that is when Quarter__c.Report_Status__c becomes 'Submitted' (the applicant's report; the Host's
 * own report, Report_Status_Host__c, is not covered). A report submitted again after being returned
 * is acknowledged again.
 *
 * Recipients: the proposal's Applicant_Proposal_Association__c rows where Is_Coordinator__c = true or
 * PI_Role__c = 'Team Lead PI' (one email per email address).
 *
 * Called from QuarterReportEmailTrigger (after insert, after update).
 * Template: Report_Submission_Acknowledgement.
 */
public without sharing class QuarterReportEmailNotifier {

    @TestVisible private static final String SUBMITTED_VALUE = 'Submitted';
    @TestVisible private static final String TEMPLATE = 'Report_Submission_Acknowledgement';
    private static final String TIME_ZONE = 'Asia/Kolkata';
    // Up to two recipients per quarter, one SES callout each: stays inside the callout and query limits.
    private static final Integer CHUNK_SIZE = 40;

    public static void handle(List<Quarter__c> newRecords, Map<Id, Quarter__c> oldMap) {
        List<Id> submitted = new List<Id>();
        for (Quarter__c quarter : newRecords) {
            Quarter__c previous = oldMap == null ? null : oldMap.get(quarter.Id);
            if (quarter.Report_Status__c == SUBMITTED_VALUE
                && (previous == null || previous.Report_Status__c != SUBMITTED_VALUE)) {
                submitted.add(quarter.Id);
            }
        }
        if (!submitted.isEmpty() && Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new Job(submitted));
        }
    }

    public class Job implements Queueable, Database.AllowsCallouts {
        private List<Id> pending;

        public Job(List<Id> quarterIds) {
            this.pending = quarterIds;
        }

        public void execute(QueueableContext context) {
            List<Id> thisRun = new List<Id>();
            List<Id> later = new List<Id>();
            for (Id quarterId : pending) {
                if (thisRun.size() < CHUNK_SIZE) {
                    thisRun.add(quarterId);
                } else {
                    later.add(quarterId);
                }
            }
            send(thisRun);
            if (!later.isEmpty()) {
                System.enqueueJob(new Job(later));
            }
        }
    }

    private static void send(List<Id> quarterIds) {
        List<Quarter__c> quarters = [
            SELECT Id, Name, Report_Status__c, Report_Submitted_On__c, Quarter_Number__c, FY_Quarter__c, Financial_Year__c,
                   Period_Start_Date__c, Period_End_Date__c, Proposal__c, Yearly_Installment__r.Proposal__c
            FROM Quarter__c
            WHERE Id IN :quarterIds
        ];

        // A quarter normally holds its proposal; the Yearly Installment's proposal is the fallback.
        Map<Id, Id> proposalByQuarter = new Map<Id, Id>();
        for (Quarter__c quarter : quarters) {
            Id proposalId = quarter.Proposal__c != null ? quarter.Proposal__c
                : (quarter.Yearly_Installment__r == null ? null : quarter.Yearly_Installment__r.Proposal__c);
            if (proposalId != null) {
                proposalByQuarter.put(quarter.Id, proposalId);
            }
        }
        Set<Id> proposalIds = new Set<Id>(proposalByQuarter.values());
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c, Project_Title__c, RecordType.Name, Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ]);

        // Proposal -> recipient email -> contact (the coordinator and / or the Team Lead PI).
        Map<Id, Map<String, Contact>> recipients = new Map<Id, Map<String, Contact>>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__r.Title__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds AND (Is_Coordinator__c = true OR PI_Role__c = 'Team Lead PI') AND Contact__c != null
            ORDER BY CreatedDate
        ]) {
            if (String.isBlank(apa.Contact__r.Email)) {
                continue;
            }
            if (!recipients.containsKey(apa.Proposal__c)) {
                recipients.put(apa.Proposal__c, new Map<String, Contact>());
            }
            String key = apa.Contact__r.Email.trim().toLowerCase();
            if (!recipients.get(apa.Proposal__c).containsKey(key)) {
                recipients.get(apa.Proposal__c).put(key, apa.Contact__r);
            }
        }

        for (Quarter__c quarter : quarters) {
            Proposal__c proposal = proposals.get(proposalByQuarter.get(quarter.Id));
            Map<String, Contact> people = proposal == null ? null : recipients.get(proposal.Id);
            // The status may have changed again before this job ran.
            if (quarter.Report_Status__c != SUBMITTED_VALUE || people == null) {
                System.debug('Report acknowledgement skipped for ' + quarter.Id + ': status changed, or no coordinator / Team Lead PI with an email.');
                continue;
            }
            Map<String, String> values = reportValues(quarter, proposal);
            for (Contact person : people.values()) {
                try {
                    Map<String, String> personal = values.clone();
                    personal.put('Recipient_Name', fullName(person));
                    HttpResponse response = SESService.sendEmail(person.Email, TEMPLATE, personal);
                    if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                        System.debug(LoggingLevel.ERROR, 'Report acknowledgement not accepted for ' + quarter.Id + ': '
                            + (response == null ? 'no response' : String.valueOf(response.getStatusCode())));
                    }
                } catch (Exception ex) {
                    // Never block the report submission.
                    System.debug(LoggingLevel.ERROR, 'Report acknowledgement failed for ' + quarter.Id + ': ' + ex.getMessage());
                }
            }
        }
    }

    // Salutation (Contact.Title__c) + First name + Last name.
    private static String fullName(Contact person) {
        String title = (String.isBlank(person.Title__c) || person.Title__c.startsWith('Other')) ? null : person.Title__c;
        List<String> parts = new List<String>();
        for (String part : new List<String>{title, person.FirstName, person.LastName}) {
            if (String.isNotBlank(part)) {
                parts.add(part);
            }
        }
        return String.join(parts, ' ');
    }

    // "Q1 (2026-27)"; without a financial quarter, "Quarter 1"; otherwise the record name.
    @TestVisible
    private static String quarterLabel(Quarter__c quarter) {
        String label = quarter.FY_Quarter__c;
        if (String.isBlank(label)) {
            label = quarter.Quarter_Number__c == null ? quarter.Name : 'Quarter ' + quarter.Quarter_Number__c.intValue();
        }
        if (String.isNotBlank(quarter.Financial_Year__c)) {
            label += ' (' + quarter.Financial_Year__c + ')';
        }
        return label;
    }

    private static Map<String, String> reportValues(Quarter__c quarter, Proposal__c proposal) {
        String scheme;
        if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
            scheme = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
        }
        if (String.isBlank(scheme) && proposal.RecordType != null) {
            scheme = proposal.RecordType.Name;
        }
        String period = (quarter.Period_Start_Date__c == null || quarter.Period_End_Date__c == null) ? '-'
            : formatDate(quarter.Period_Start_Date__c) + ' to ' + formatDate(quarter.Period_End_Date__c);
        Datetime submittedOn = quarter.Report_Submitted_On__c == null ? System.now() : quarter.Report_Submitted_On__c;
        return new Map<String, String>{
            'ProposalId' => orDash(proposal.Proposal_Id__c),
            'SchemeName' => orDash(scheme),
            'ProjectTitle' => orDash(proposal.Project_Title__c),
            'QuarterLabel' => orDash(quarterLabel(quarter)),
            'ReportPeriod' => period,
            'SubmittedOn' => submittedOn.format('dd MMMM yyyy', TIME_ZONE)
        };
    }

    private static String formatDate(Date value) {
        return Datetime.newInstance(value, Time.newInstance(12, 0, 0, 0)).format('dd MMMM yyyy');
    }

    private static String orDash(String value) {
        return String.isBlank(value) ? '-' : value;
    }
}