/*
 * Emails the applicant about quarterly reports that are due soon or overdue.
 *
 *   Run once right now:
 *   Database.executeBatch(new QuarterReportReminderJob(), 20);
 *
 * Only quarters with Status 'Active' and a blank Report Status get an email. Each email type has its
 * own Notification Step custom metadata record, matched by Purpose; a type with no record, or an
 * inactive one, sends nothing.
 *
 *   'Quarter Report Due Soon'  - sent once, on the day that is Days before Period End Date, while the
 *                                quarter is not marked Overdue.
 *   'Quarter Report Overdue'   - for quarters marked Overdue (see QuarterOverdueJob): first Days after
 *                                Period End Date, then every Repeat Every Days, up to Max Sends.
 *
 * Progress is kept on Email_Reminder_Tracker__c (one per quarter and purpose). Completed is ticked
 * with the last email; an inactive or Completed tracker gets nothing more. A send that fails for
 * every recipient is not counted; an overdue one is tried again on the next run.
 *
 * Recipients: the proposal's Applicant_Proposal_Association__c rows where Is_Coordinator__c = true
 * or PI_Role__c = 'Team Lead PI' (one email per email address).
 */
public without sharing class QuarterReportReminderJob implements Database.Batchable<SObject>, Database.AllowsCallouts {

    public static final String DUE_SOON_PURPOSE = 'Quarter Report Due Soon';
    public static final String OVERDUE_PURPOSE = 'Quarter Report Overdue';
    // A few recipients per quarter, one SES callout each: stays inside the callout limit.
    public static final Integer BATCH_SIZE = 20;

    // Tests supply their own metadata records; null means "read the org's records".
    @TestVisible private List<Notification_Step__mdt> testSteps;

    public Database.QueryLocator start(Database.BatchableContext context) {
        Notification_Step__mdt dueSoon = activeStep(DUE_SOON_PURPOSE);
        if (dueSoon == null && activeStep(OVERDUE_PURPOSE) == null) {
            System.debug('No active Notification Step for quarter reports: nothing to do.');
            return Database.getQueryLocator([SELECT Id FROM Quarter__c WHERE Id = null]);
        }
        // The Period End Date for which the "due soon" email goes out today.
        Date dueSoonEnd = dueSoon == null ? null : Date.today().addDays(-offset(dueSoon));
        return Database.getQueryLocator([
            SELECT Id, Name, Overdue__c, Quarter_Number__c, FY_Quarter__c, Financial_Year__c, Period_Start_Date__c,
                   Period_End_Date__c, Proposal__c, Yearly_Installment__r.Proposal__c
            FROM Quarter__c
            WHERE Status__c = 'Active'
            AND Report_Status__c = null
            AND Period_End_Date__c != null
            AND (Overdue__c = true OR Period_End_Date__c = :dueSoonEnd)
        ]);
    }

    public void execute(Database.BatchableContext context, List<Quarter__c> scope) {
        Notification_Step__mdt dueSoon = activeStep(DUE_SOON_PURPOSE);
        Notification_Step__mdt overdue = activeStep(OVERDUE_PURPOSE);
        Date today = Date.today();

        Map<Id, Notification_Step__mdt> stepByQuarter = new Map<Id, Notification_Step__mdt>();
        List<String> keys = new List<String>();
        for (Quarter__c quarter : scope) {
            Notification_Step__mdt step = quarter.Overdue__c ? overdue : dueSoon;
            if (step != null) {
                stepByQuarter.put(quarter.Id, step);
                keys.add(uniqueKey(quarter.Id, step.Purpose__c));
            }
        }
        Map<String, Email_Reminder_Tracker__c> trackers = new Map<String, Email_Reminder_Tracker__c>();
        for (Email_Reminder_Tracker__c tracker : [
            SELECT Unique_Key__c, Active__c, Completed__c, Emails_Sent_Count__c, Last_Sent_On__c, Next_Send_Date__c
            FROM Email_Reminder_Tracker__c
            WHERE Unique_Key__c IN :keys
        ]) {
            trackers.put(tracker.Unique_Key__c.toLowerCase(), tracker);
        }

        List<Quarter__c> due = new List<Quarter__c>();
        for (Quarter__c quarter : scope) {
            Notification_Step__mdt step = stepByQuarter.get(quarter.Id);
            if (step == null) {
                continue;
            }
            Email_Reminder_Tracker__c tracker = trackers.get(uniqueKey(quarter.Id, step.Purpose__c).toLowerCase());
            if (tracker != null && (!tracker.Active__c || tracker.Completed__c)) {
                continue;
            }
            if (sentCount(tracker) >= maxSends(step)) {
                continue;
            }
            if (quarter.Overdue__c) {
                Date dueOn = dueDate(tracker, quarter, step);
                if (dueOn != null && dueOn <= today) {
                    due.add(quarter);
                }
            } else if (quarter.Period_End_Date__c.addDays(offset(step)) == today
                    && (tracker == null || tracker.Last_Sent_On__c == null || tracker.Last_Sent_On__c.date() != today)) {
                due.add(quarter);
            }
        }
        if (due.isEmpty()) {
            return;
        }

        // A quarter normally holds its proposal; the Yearly Installment's proposal is the fallback.
        Map<Id, Id> proposalByQuarter = new Map<Id, Id>();
        for (Quarter__c quarter : due) {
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
        Map<Id, Map<String, Contact>> recipients = applicantsByProposal(proposalIds);

        // All callouts first, the one DML at the end.
        List<Email_Reminder_Tracker__c> changed = new List<Email_Reminder_Tracker__c>();
        for (Quarter__c quarter : due) {
            Notification_Step__mdt step = stepByQuarter.get(quarter.Id);
            Boolean delivered = false;
            List<String> errors = new List<String>();
            Proposal__c proposal = proposals.get(proposalByQuarter.get(quarter.Id));
            Map<String, Contact> people = proposal == null ? null : recipients.get(proposal.Id);
            if (people == null) {
                errors.add('No coordinator / Team Lead PI with an email on the proposal.');
            } else {
                Map<String, String> values = quarterValues(quarter, proposal);
                for (Contact person : people.values()) {
                    try {
                        Map<String, String> personal = values.clone();
                        personal.put('Recipient_Name', fullName(person));
                        HttpResponse response = SESService.sendEmail(person.Email, step.Email_Template__c, personal);
                        if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                            delivered = true;
                        } else {
                            errors.add(person.Email + ': ' + (response == null ? 'no response'
                                : 'email service returned ' + response.getStatusCode()));
                        }
                    } catch (Exception ex) {
                        errors.add(person.Email + ': ' + ex.getMessage());
                    }
                }
            }

            String key = uniqueKey(quarter.Id, step.Purpose__c);
            Email_Reminder_Tracker__c existing = trackers.get(key.toLowerCase());
            Integer count = sentCount(existing);
            Email_Reminder_Tracker__c tracker = new Email_Reminder_Tracker__c(
                Unique_Key__c = key,
                Quarter__c = quarter.Id,
                Parent_Record_Id__c = quarter.Id,
                Purpose__c = step.Purpose__c,
                Reference_Date__c = quarter.Period_End_Date__c,
                Last_Error__c = errors.isEmpty() ? null : String.join(errors, '\n')
            );
            // Set on new trackers only, so an update never overrides a user who has unticked it.
            if (existing == null) {
                tracker.Active__c = true;
            }
            if (delivered) {
                count++;
                Boolean more = quarter.Overdue__c && count < maxSends(step)
                    && step.Repeat_Every_Days__c != null && step.Repeat_Every_Days__c > 0;
                tracker.Last_Status__c = 'Sent';
                tracker.Last_Sent_On__c = Datetime.now();
                tracker.Next_Send_Date__c = more ? today.addDays(step.Repeat_Every_Days__c.intValue()) : null;
                tracker.Completed__c = !more;
            } else {
                tracker.Last_Status__c = 'Failed';
                tracker.Last_Sent_On__c = existing == null ? null : existing.Last_Sent_On__c;
                tracker.Next_Send_Date__c = today;
            }
            tracker.Emails_Sent_Count__c = count;
            changed.add(tracker);
        }

        for (Database.UpsertResult result : Database.upsert(changed, Email_Reminder_Tracker__c.Unique_Key__c, false)) {
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Email reminder tracker not saved: ' + result.getErrors());
            }
        }
    }

    public void finish(Database.BatchableContext context) {
    }

    // The active metadata record for a purpose (the first by name if there are several), or null.
    private Notification_Step__mdt activeStep(String purpose) {
        List<Notification_Step__mdt> steps = testSteps != null ? testSteps : Notification_Step__mdt.getAll().values();
        Notification_Step__mdt found;
        for (Notification_Step__mdt step : steps) {
            if (step.Active__c && step.Purpose__c == purpose && String.isNotBlank(step.Email_Template__c)
                    && (found == null || step.DeveloperName < found.DeveloperName)) {
                found = step;
            }
        }
        return found;
    }

    // Days from Period End Date to the first email: negative for 'Before'.
    private static Integer offset(Notification_Step__mdt step) {
        Integer days = step.Days__c == null || step.Timing__c == 'On' ? 0 : step.Days__c.intValue();
        return step.Timing__c == 'Before' ? -days : days;
    }

    private static Integer maxSends(Notification_Step__mdt step) {
        return step.Max_Sends__c == null ? 1 : step.Max_Sends__c.intValue();
    }

    private static String uniqueKey(Id quarterId, String purpose) {
        return quarterId + '|' + purpose;
    }

    private static Integer sentCount(Email_Reminder_Tracker__c tracker) {
        return tracker == null || tracker.Emails_Sent_Count__c == null ? 0 : tracker.Emails_Sent_Count__c.intValue();
    }

    // When the next overdue email is due: the tracker's Next Send Date; for the first email, Period End
    // Date plus Days; otherwise the last send plus the repeat gap. Null means nothing more is due.
    private static Date dueDate(Email_Reminder_Tracker__c tracker, Quarter__c quarter, Notification_Step__mdt step) {
        if (tracker != null && tracker.Next_Send_Date__c != null) {
            return tracker.Next_Send_Date__c;
        }
        if (tracker == null || tracker.Last_Sent_On__c == null) {
            return quarter.Period_End_Date__c.addDays(offset(step));
        }
        if (step.Repeat_Every_Days__c == null || step.Repeat_Every_Days__c <= 0) {
            return null;
        }
        return tracker.Last_Sent_On__c.date().addDays(step.Repeat_Every_Days__c.intValue());
    }

    // Proposal -> recipient email -> contact (the coordinator and / or the Team Lead PI).
    private static Map<Id, Map<String, Contact>> applicantsByProposal(Set<Id> proposalIds) {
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
        return recipients;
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

    private static Map<String, String> quarterValues(Quarter__c quarter, Proposal__c proposal) {
        String scheme;
        if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
            scheme = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
        }
        if (String.isBlank(scheme) && proposal.RecordType != null) {
            scheme = proposal.RecordType.Name;
        }
        // "Q1 (2026-27)"; without a financial quarter, "Quarter 1"; otherwise the record name.
        String label = quarter.FY_Quarter__c;
        if (String.isBlank(label)) {
            label = quarter.Quarter_Number__c == null ? quarter.Name : 'Quarter ' + quarter.Quarter_Number__c.intValue();
        }
        if (String.isNotBlank(quarter.Financial_Year__c)) {
            label += ' (' + quarter.Financial_Year__c + ')';
        }
        String period = quarter.Period_Start_Date__c == null ? '-'
            : formatDate(quarter.Period_Start_Date__c) + ' to ' + formatDate(quarter.Period_End_Date__c);
        return new Map<String, String>{
            'ProposalId' => orDash(proposal.Proposal_Id__c),
            'SchemeName' => orDash(scheme),
            'ProjectTitle' => orDash(proposal.Project_Title__c),
            'QuarterLabel' => orDash(label),
            'ReportPeriod' => period,
            'PeriodEndDate' => formatDate(quarter.Period_End_Date__c),
            'DaysOverdue' => String.valueOf(Math.max(0, quarter.Period_End_Date__c.daysBetween(Date.today())))
        };
    }

    private static String formatDate(Date value) {
        return value == null ? '-' : Datetime.newInstance(value, Time.newInstance(12, 0, 0, 0)).format('dd MMMM yyyy');
    }

    private static String orDash(String value) {
        return String.isBlank(value) ? '-' : value;
    }
}