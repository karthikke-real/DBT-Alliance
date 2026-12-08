/*
 * Emails the applicant about delayed project milestones.
 *
 *   Run once right now:
 *   Database.executeBatch(new ProjectMilestoneDelayedEmailJob(), 20);
 *
 * Settings come from the Notification Step custom metadata record whose Purpose is
 * 'Project Milestone Delayed' (Timing, Days, Repeat Every Days, Max Sends, Email Template).
 * If there is no such record, or it is not Active, the job ends without doing anything.
 *
 * A milestone is picked up when Milestone Delayed is ticked (see ProjectMilestoneDelayedJob),
 * Project Milestone Status is 'Active' and Status is not 'Completed'.
 *
 * Progress is kept on Email_Reminder_Tracker__c (one per milestone and purpose): how many emails
 * went out, when the last one went, and when the next one is due. Nothing is sent after Max Sends.
 * Completed is ticked with the last email; a Completed tracker gets nothing more.
 * Unticking Active on a tracker stops the reminders for that record only.
 * A send that fails for every recipient is not counted and is tried again on the next run.
 *
 * Recipients: the proposal's Applicant_Proposal_Association__c rows where Is_Coordinator__c = true
 * or PI_Role__c = 'Team Lead PI' (one email per email address).
 */
public without sharing class ProjectMilestoneDelayedEmailJob
    implements Schedulable, Database.Batchable<SObject>, Database.AllowsCallouts {

    public static final String PURPOSE = 'Project Milestone Delayed';
    // A few recipients per milestone, one SES callout each: stays inside the callout limit.
    private static final Integer BATCH_SIZE = 20;

    // Tests supply their own metadata records; null means "read the org's records".
    @TestVisible private List<Notification_Step__mdt> testSteps;

    public void execute(SchedulableContext context) {
        if (activeStep() != null) {
            Database.executeBatch(new ProjectMilestoneDelayedEmailJob(), BATCH_SIZE);
        }
    }

    public Database.QueryLocator start(Database.BatchableContext context) {
        if (activeStep() == null) {
            System.debug('No active Notification Step for "' + PURPOSE + '": nothing to do.');
            return Database.getQueryLocator([SELECT Id FROM Project_Milestone__c WHERE Id = null]);
        }
        return Database.getQueryLocator([
            SELECT Id, Name, Milestone__c, Deliverables_mapped_to_the_objective__c, Start_Date__c, End_Date__c,
                   Location_Expected_to_Deliver_Milestone__c, Proposal__c,
                   Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c, Proposal__r.RecordType.Name,
                   Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Project_Milestone__c
            WHERE Milestone_Delayed__c = true
            AND Project_Milestone_Status__c = 'Active'
            AND Status__c != 'Completed'
            AND Proposal__c != null
            AND End_Date__c != null
        ]);
    }

    public void execute(Database.BatchableContext context, List<Project_Milestone__c> scope) {
        Notification_Step__mdt step = activeStep();
        if (step == null) {
            return;
        }
        Integer maxSends = step.Max_Sends__c == null ? 1 : step.Max_Sends__c.intValue();
        Date today = Date.today();

        Map<Id, Email_Reminder_Tracker__c> trackers = existingTrackers(scope);

        List<Project_Milestone__c> due = new List<Project_Milestone__c>();
        Set<Id> proposalIds = new Set<Id>();
        for (Project_Milestone__c milestone : scope) {
            Email_Reminder_Tracker__c tracker = trackers.get(milestone.Id);
            if (tracker != null && (!tracker.Active__c || tracker.Completed__c)) {
                continue;
            }
            if (sentCount(tracker) >= maxSends) {
                continue;
            }
            Date dueOn = dueDate(tracker, milestone, step);
            if (dueOn != null && dueOn <= today) {
                due.add(milestone);
                proposalIds.add(milestone.Proposal__c);
            }
        }
        if (due.isEmpty()) {
            return;
        }

        Map<Id, Map<String, Contact>> recipients = applicantsByProposal(proposalIds);

        // All callouts first, the one DML at the end.
        List<Email_Reminder_Tracker__c> changed = new List<Email_Reminder_Tracker__c>();
        for (Project_Milestone__c milestone : due) {
            Boolean delivered = false;
            List<String> errors = new List<String>();
            Map<String, Contact> people = recipients.get(milestone.Proposal__c);
            if (people == null) {
                errors.add('No coordinator / Team Lead PI with an email on the proposal.');
            } else {
                Map<String, String> values = milestoneValues(milestone);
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

            Email_Reminder_Tracker__c existing = trackers.get(milestone.Id);
            Integer count = sentCount(existing);
            Email_Reminder_Tracker__c tracker = new Email_Reminder_Tracker__c(
                Unique_Key__c = uniqueKey(milestone.Id),
                Project_Milestone__c = milestone.Id,
                Parent_Record_Id__c = milestone.Id,
                Purpose__c = PURPOSE,
                Reference_Date__c = milestone.End_Date__c,
                Last_Error__c = errors.isEmpty() ? null : String.join(errors, '\n')
            );
            // Set on new trackers only, so an update never overrides a user who has unticked it.
            if (existing == null) {
                tracker.Active__c = true;
            }
            if (delivered) {
                count++;
                Boolean more = count < maxSends && step.Repeat_Every_Days__c != null && step.Repeat_Every_Days__c > 0;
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

    // The active metadata record for this purpose (the first by name if there are several), or null.
    private Notification_Step__mdt activeStep() {
        List<Notification_Step__mdt> steps = testSteps != null ? testSteps : Notification_Step__mdt.getAll().values();
        Notification_Step__mdt found;
        for (Notification_Step__mdt step : steps) {
            if (step.Active__c && step.Purpose__c == PURPOSE && String.isNotBlank(step.Email_Template__c)
                    && (found == null || step.DeveloperName < found.DeveloperName)) {
                found = step;
            }
        }
        return found;
    }

    private static String uniqueKey(Id milestoneId) {
        return milestoneId + '|' + PURPOSE;
    }

    private static Map<Id, Email_Reminder_Tracker__c> existingTrackers(List<Project_Milestone__c> milestones) {
        Map<String, Id> milestoneByKey = new Map<String, Id>();
        for (Project_Milestone__c milestone : milestones) {
            milestoneByKey.put(uniqueKey(milestone.Id), milestone.Id);
        }
        Map<Id, Email_Reminder_Tracker__c> trackers = new Map<Id, Email_Reminder_Tracker__c>();
        for (Email_Reminder_Tracker__c tracker : [
            SELECT Unique_Key__c, Active__c, Completed__c, Emails_Sent_Count__c, Last_Sent_On__c, Next_Send_Date__c
            FROM Email_Reminder_Tracker__c
            WHERE Unique_Key__c IN :milestoneByKey.keySet()
        ]) {
            trackers.put(milestoneByKey.get(tracker.Unique_Key__c), tracker);
        }
        return trackers;
    }

    private static Integer sentCount(Email_Reminder_Tracker__c tracker) {
        return tracker == null || tracker.Emails_Sent_Count__c == null ? 0 : tracker.Emails_Sent_Count__c.intValue();
    }

    // When the next email is due: the tracker's Next Send Date; for the first email, End Date plus
    // (or minus) Days; otherwise the last send plus the repeat gap. Null means nothing more is due.
    private static Date dueDate(Email_Reminder_Tracker__c tracker, Project_Milestone__c milestone, Notification_Step__mdt step) {
        if (tracker != null && tracker.Next_Send_Date__c != null) {
            return tracker.Next_Send_Date__c;
        }
        if (tracker == null || tracker.Last_Sent_On__c == null) {
            Integer days = step.Days__c == null || step.Timing__c == 'On' ? 0 : step.Days__c.intValue();
            return milestone.End_Date__c.addDays(step.Timing__c == 'Before' ? -days : days);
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
            'DaysDelayed' => String.valueOf(Math.max(0, milestone.End_Date__c.daysBetween(Date.today()))),
            'Location' => orDash(milestone.Location_Expected_to_Deliver_Milestone__c)
        };
    }

    // The deliverables can hold formatted (HTML) text; the email shows it as plain text.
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