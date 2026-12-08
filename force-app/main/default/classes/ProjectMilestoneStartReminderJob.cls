/*
 * Daily job: emails the applicant 3 days before a project milestone starts
 * (Project_Milestone__c.Start_Date__c), for every scheme.
 *
 *   Schedule once (runs every day at 07:00) - safe to run again, it never creates a duplicate:
 *   ProjectMilestoneStartReminderJob.scheduleDaily();
 *   Run once right now:
 *   Database.executeBatch(new ProjectMilestoneStartReminderJob(), 20);
 *
 * A milestone is picked up when:
 *   - its Start Date is 1 to 3 days from today. Normally it goes 3 days before; the 1 and 2 day cases
 *     catch up a missed run, or a milestone added late
 *   - it is not 'Completed' (Status__c) and not 'In-Active' (Project_Milestone_Status__c)
 *   - no reminder has been sent for that Start Date (Start_Reminder_Sent_For__c); a changed Start Date
 *     is reminded again
 *
 * Recipients: the proposal's Applicant_Proposal_Association__c rows where Is_Coordinator__c = true or
 * PI_Role__c = 'Team Lead PI' (one email per email address).
 * A milestone for which no email at all went out is not stamped, so the next run tries again.
 * Template: Project_Milestone_Start_Reminder.
 */
public without sharing class ProjectMilestoneStartReminderJob
    implements Schedulable, Database.Batchable<SObject>, Database.AllowsCallouts {

    public static final String JOB_NAME = 'Project Milestone Start Reminder Daily';
    public static final String DEFAULT_CRON = '0 0 7 * * ?';

    @TestVisible private static final String TEMPLATE = 'Project_Milestone_Start_Reminder';
    @TestVisible private static final Integer DAYS_BEFORE = 3;
    // Up to two recipients per milestone, one SES callout each: stays inside the callout and query limits.
    private static final Integer BATCH_SIZE = 20;

    public void execute(SchedulableContext context) {
        Database.executeBatch(new ProjectMilestoneStartReminderJob(), BATCH_SIZE);
    }

    // Schedules the daily run. If it is already scheduled, the existing job Id is returned.
    public static Id scheduleDaily() {
        return scheduleDaily(DEFAULT_CRON);
    }

    public static Id scheduleDaily(String cronExpression) {
        List<CronTrigger> existing = [
            SELECT Id FROM CronTrigger
            WHERE CronJobDetail.Name = :JOB_NAME AND State IN ('WAITING', 'ACQUIRED', 'EXECUTING', 'PAUSED', 'BLOCKED')
            LIMIT 1
        ];
        if (!existing.isEmpty()) {
            return existing[0].Id;
        }
        return System.schedule(JOB_NAME, String.isBlank(cronExpression) ? DEFAULT_CRON : cronExpression,
            new ProjectMilestoneStartReminderJob());
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        Date today = Date.today();
        Date lastDay = today.addDays(DAYS_BEFORE);
        return Database.getQueryLocator([
            SELECT Id, Name, Milestone__c, Deliverables_mapped_to_the_objective__c, Start_Date__c, End_Date__c,
                   Location_Expected_to_Deliver_Milestone__c, Start_Reminder_Sent_For__c, Proposal__c,
                   Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c, Proposal__r.RecordType.Name,
                   Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Project_Milestone__c
            WHERE Start_Date__c > :today AND Start_Date__c <= :lastDay
            AND Proposal__c != null
            AND Status__c != 'Completed'
            AND Project_Milestone_Status__c != 'In-Active'
        ]);
    }

    public void execute(Database.BatchableContext context, List<Project_Milestone__c> scope) {
        List<Project_Milestone__c> due = new List<Project_Milestone__c>();
        Set<Id> proposalIds = new Set<Id>();
        for (Project_Milestone__c milestone : scope) {
            if (milestone.Start_Reminder_Sent_For__c != milestone.Start_Date__c) {
                due.add(milestone);
                proposalIds.add(milestone.Proposal__c);
            }
        }
        if (due.isEmpty()) {
            return;
        }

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

        // All callouts first, the one DML at the end.
        List<Project_Milestone__c> reminded = new List<Project_Milestone__c>();
        for (Project_Milestone__c milestone : due) {
            Map<String, Contact> people = recipients.get(milestone.Proposal__c);
            if (people == null) {
                System.debug('Milestone reminder skipped for ' + milestone.Id + ': no coordinator / Team Lead PI with an email.');
                continue;
            }
            Map<String, String> values = milestoneValues(milestone);
            Boolean delivered = false;
            for (Contact person : people.values()) {
                try {
                    Map<String, String> personal = values.clone();
                    personal.put('Recipient_Name', fullName(person));
                    HttpResponse response = SESService.sendEmail(person.Email, TEMPLATE, personal);
                    if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                        delivered = true;
                    } else {
                        System.debug(LoggingLevel.ERROR, 'Milestone reminder not accepted for ' + milestone.Id + ': '
                            + (response == null ? 'no response' : String.valueOf(response.getStatusCode())));
                    }
                } catch (Exception ex) {
                    System.debug(LoggingLevel.ERROR, 'Milestone reminder failed for ' + milestone.Id + ': ' + ex.getMessage());
                }
            }
            if (delivered) {
                reminded.add(new Project_Milestone__c(Id = milestone.Id, Start_Reminder_Sent_For__c = milestone.Start_Date__c));
            }
        }

        for (Database.SaveResult result : Database.update(reminded, false)) {
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Milestone reminder stamp not saved: ' + result.getErrors());
            }
        }
    }

    public void finish(Database.BatchableContext context) {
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

    private static Map<String, String> milestoneValues(Project_Milestone__c milestone) {
        Proposal__c proposal = milestone.Proposal__r;
        String scheme;
        if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
            scheme = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
        }
        if (String.isBlank(scheme) && proposal.RecordType != null) {
            scheme = proposal.RecordType.Name;
        }
        return new Map<String, String>{
            'ProposalId' => orDash(proposal.Proposal_Id__c),
            'SchemeName' => orDash(scheme),
            'ProjectTitle' => orDash(proposal.Project_Title__c),
            'MilestoneName' => orDash(String.isBlank(milestone.Milestone__c) ? milestone.Name : milestone.Milestone__c),
            'Deliverables' => orDash(plainText(milestone.Deliverables_mapped_to_the_objective__c)),
            'StartDate' => formatDate(milestone.Start_Date__c),
            'EndDate' => formatDate(milestone.End_Date__c),
            'Location' => orDash(milestone.Location_Expected_to_Deliver_Milestone__c)
        };
    }

    // The deliverables can hold formatted (HTML) text; the email shows it as plain text.
    @TestVisible
    private static String plainText(String value) {
        if (value == null) {
            return null;
        }
        return value.replaceAll('<[^>]+>', ' ').unescapeHtml4().replaceAll('\\s+', ' ').trim();
    }

    private static String formatDate(Date value) {
        return value == null ? '-' : Datetime.newInstance(value, Time.newInstance(12, 0, 0, 0)).format('dd MMMM yyyy');
    }

    private static String orDash(String value) {
        return String.isBlank(value) ? '-' : value;
    }
}