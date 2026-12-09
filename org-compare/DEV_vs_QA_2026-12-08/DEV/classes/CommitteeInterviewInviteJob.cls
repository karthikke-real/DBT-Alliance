/*
 * Daily job: sends the "Interview Schedule" email (and a portal notification) to the committee members
 * (panel members) whose interviews are becoming visible to them.
 *
 *   Schedule once (runs every day at 07:00) - safe to run again, it never creates a duplicate:
 *   CommitteeInterviewInviteJob.scheduleDaily();
 *   Run once right now:
 *   Database.executeBatch(new CommitteeInterviewInviteJob(), 1);
 *
 * An Interview__c is picked up when ALL of these hold:
 *   - Status__c = 'Upcoming'
 *   - the Proposal Status is 'Interview' and its Interview Stage is 'Schedule Interview' or
 *     'Interview Scheduled' (the Schedule Interview screen moves a proposal to 'Interview Scheduled'
 *     before it creates the interview) - see ELIGIBLE_STAGES
 *   - the interview itself (Start_Date_Time__c) is still ahead
 *   - the invite has not been sent yet (Committee_Invite_Sent_At__c is blank)
 *
 * The daily job sends one email per panel member for each scheme and interview date; the "Email to Committee Member"
 * button sends one email per panel member for everything selected (any scheme or date). Either way the email lists
 * every interview it covers (Interview_Details_HTML), only those the member sits on, and
 * Number of interviews = how many of those proposals they are on.
 * Only a proposal's latest Interview__c (newest record) is ever emailed: earlier ones are superseded, so when the
 * latest one does not qualify (e.g. Cancelled) nothing is sent for that proposal.
 * Panel members are the committee members of the proposal (Proposal_Committee__c -> Committee Member ->
 * Committee Master). The notification is a Notification__c on the Committee Master.
 * An interview for which no email at all went out is not stamped and is tried again on the next run.
 */
public without sharing class CommitteeInterviewInviteJob
    implements Schedulable, Database.Batchable<SObject>, Database.AllowsCallouts, Database.Stateful {

    public static final String JOB_NAME = 'Committee Interview Invite Daily';
    public static final String DEFAULT_CRON = '0 0 7 * * ?';

    @TestVisible private static final String TEMPLATE = 'Committee_Interview_Meeting_Invite';
    @TestVisible private static final String INTERVIEW_STATUS = 'Upcoming';
    // The buttons email about interviews that are booked: 'Upcoming' or 'Scheduled'.
    private static final Set<String> BUTTON_INTERVIEW_STATUSES = new Set<String>{'Upcoming', 'Scheduled'};
    @TestVisible private static final String PROPOSAL_STATUS = 'Interview';
    @TestVisible private static final Set<String> ELIGIBLE_STAGES = new Set<String>{'Schedule Interview', 'Interview Scheduled'};
    // Where the email's "Login" button goes, after the React site link.
    @TestVisible private static final String COMMITTEE_PORTAL_PATH = 'login';
    private static final String TIME_ZONE = 'Asia/Kolkata';
    private static final String TIME_ZONE_LABEL = 'IST';
    private static final Integer IST_OFFSET_MINUTES = 330;

    // Scheme + date groups already handled in this run (kept across batch chunks).
    private Set<String> handledGroups = new Set<String>();

    private class Member {
        String name;
        String email;
        Id committeeMasterId;
        List<Interview__c> interviews = new List<Interview__c>();
    }

    // ---------------- scheduling ----------------

    public void execute(SchedulableContext context) {
        Database.executeBatch(new CommitteeInterviewInviteJob(), 1);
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
            new CommitteeInterviewInviteJob());
    }

    // ---------------- batch ----------------

    public Database.QueryLocator start(Database.BatchableContext context) {
        Datetime now = System.now();
        return Database.getQueryLocator([
            SELECT Id, Start_Date_Time__c, Proposal__r.RecordTypeId
            FROM Interview__c
            WHERE Status__c = :INTERVIEW_STATUS
            AND Proposal__r.Proposal_Status__c = :PROPOSAL_STATUS
            AND Proposal__r.Interview_Stage__c IN :ELIGIBLE_STAGES
            AND Committee_Invite_Sent_At__c = null
            AND Start_Date_Time__c > :now
            ORDER BY Start_Date_Time__c
        ]);
    }

    public void execute(Database.BatchableContext context, List<Interview__c> scope) {
        // All callouts first, for every group in this chunk; every DML after that.
        List<Interview__c> results = new List<Interview__c>();
        List<Notification__c> notifications = new List<Notification__c>();

        for (Interview__c due : scope) {
            String day = due.Start_Date_Time__c.format('yyyy-MM-dd', TIME_ZONE);
            Id schemeId = due.Proposal__r.RecordTypeId;
            String groupKey = schemeId + '|' + day;
            if (handledGroups.contains(groupKey)) {
                continue;
            }
            handledGroups.add(groupKey);
            sendGroup(dueInterviews(schemeId, day), results, notifications, null);
        }

        if (!notifications.isEmpty()) {
            insert notifications;
        }
        if (!results.isEmpty()) {
            for (Database.SaveResult result : Database.update(results, false)) {
                if (!result.isSuccess()) {
                    System.debug(LoggingLevel.ERROR, 'Committee invite result not saved: ' + result.getErrors());
                }
            }
        }
    }

    public void finish(Database.BatchableContext context) {
    }

    // ---------------- sending ----------------

    // Every due, unsent interview of one scheme on one (Indian time) date.
    private static List<Interview__c> dueInterviews(Id schemeId, String day) {
        Datetime dayStart = Datetime.valueOfGmt(day + ' 00:00:00').addMinutes(-IST_OFFSET_MINUTES);
        Datetime dayEnd = dayStart.addDays(1);
        Datetime now = System.now();
        return latestOnly([
            SELECT Id, Start_Date_Time__c, Online__c, Venue__c, Street__c, City__c, State__c, Postal_Code__c, Country__c,
                   Proposal__c, Proposal__r.RecordType.Name, Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c
            FROM Interview__c
            WHERE Proposal__r.RecordTypeId = :schemeId
            AND Start_Date_Time__c >= :dayStart AND Start_Date_Time__c < :dayEnd AND Start_Date_Time__c > :now
            AND Status__c = :INTERVIEW_STATUS
            AND Proposal__r.Proposal_Status__c = :PROPOSAL_STATUS
            AND Proposal__r.Interview_Stage__c IN :ELIGIBLE_STAGES
            AND Committee_Invite_Sent_At__c = null
            ORDER BY Start_Date_Time__c
        ]);
    }

    // Drops every interview that is no longer its proposal's latest one; the order of the rest is kept.
    private static List<Interview__c> latestOnly(List<Interview__c> interviews) {
        Set<Id> proposalIds = new Set<Id>();
        for (Interview__c interview : interviews) {
            proposalIds.add(interview.Proposal__c);
        }
        Map<Id, Id> latestByProposal = new Map<Id, Id>();
        for (Interview__c interview : [
            SELECT Id, Proposal__c FROM Interview__c
            WHERE Proposal__c IN :proposalIds
            ORDER BY CreatedDate DESC, Id DESC
        ]) {
            if (!latestByProposal.containsKey(interview.Proposal__c)) {
                latestByProposal.put(interview.Proposal__c, interview.Id);
            }
        }
        List<Interview__c> latest = new List<Interview__c>();
        for (Interview__c interview : interviews) {
            if (latestByProposal.get(interview.Proposal__c) == interview.Id) {
                latest.add(interview);
            }
        }
        return latest;
    }

    // stampField = null for the daily job. Sent with an "Email to Committee Member" button, it is the Interview__c date/time field to stamp
    // (Committee_Invite_Sent_At__c); the result then also records Last_Email_Status__c / Show_to_Committee_Member__c.
    private static void sendGroup(List<Interview__c> interviews, List<Interview__c> results, List<Notification__c> notifications, String stampField) {
        if (interviews.isEmpty()) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Interview__c interview : interviews) {
            proposalIds.add(interview.Proposal__c);
        }
        Map<Id, Map<String, Member>> membersByProposal = committeeMembers(proposalIds);

        // One entry per person, with the interviews of this group that person sits on.
        Map<String, Member> panel = new Map<String, Member>();
        Map<Id, List<String>> errors = new Map<Id, List<String>>();
        for (Interview__c interview : interviews) {
            errors.put(interview.Id, new List<String>());
            Map<String, Member> onProposal = membersByProposal.get(interview.Proposal__c);
            if (onProposal == null) {
                errors.get(interview.Id).add('No committee member with an email address or Committee Master on this proposal.');
                continue;
            }
            for (String key : onProposal.keySet()) {
                if (!panel.containsKey(key)) {
                    panel.put(key, onProposal.get(key));
                }
                panel.get(key).interviews.add(interview);
            }
        }

        String portalLink = portalUrl();
        Set<Id> delivered = new Set<Id>();
        for (Member person : panel.values()) {
            Map<String, String> values = panelValues(person.interviews);
            values.put('Panel_Member_Name', person.name);
            values.put('Portal_URL_HTML', portalLink.escapeHtml4());
            String failure;
            if (String.isBlank(person.email)) {
                failure = person.name + ': no email address';
            } else {
                try {
                    HttpResponse response = SESService.sendEmail(person.email, TEMPLATE, values);
                    if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                        failure = person.email + ': HTTP ' + (response == null ? 'no response' : String.valueOf(response.getStatusCode()));
                    }
                } catch (Exception ex) {
                    failure = person.email + ': ' + ex.getMessage();
                }
            }
            for (Interview__c interview : person.interviews) {
                if (failure == null) {
                    delivered.add(interview.Id);
                } else {
                    errors.get(interview.Id).add(failure);
                }
            }
        }

        // Notifications for everyone on an interview that went out.
        for (Member person : panel.values()) {
            Boolean onDelivered = false;
            for (Interview__c interview : person.interviews) {
                onDelivered = onDelivered || delivered.contains(interview.Id);
            }
            if (!onDelivered || person.committeeMasterId == null) {
                continue;
            }
            Map<String, String> values = panelValues(person.interviews);
            notifications.add(new Notification__c(
                Committee_Master__c = person.committeeMasterId,
                Title__c = 'Interview Schedule',
                Description__c = notificationText(person.interviews, values)
                    .abbreviate(Notification__c.Description__c.getDescribe().getLength()),
                // Interviews are in start order, so the notification stays until after the last one.
                Expiry_Date__c = person.interviews[person.interviews.size() - 1].Start_Date_Time__c.date().addDays(1)
            ));
        }

        for (Interview__c interview : interviews) {
            List<String> failures = errors.get(interview.Id);
            Interview__c result = new Interview__c(Id = interview.Id,
                Committee_Invite_Error__c = failures.isEmpty() ? null : String.join(failures, '\n').abbreviate(32768));
            // Nothing went out for this interview: leave it unstamped so the next run tries again.
            if (stampField == null && delivered.contains(interview.Id)) {
                result.Committee_Invite_Sent_At__c = System.now();
            }
            if (stampField != null) {
                result.Last_Email_Status__c = failures.isEmpty() ? 'Success' : 'Failed';
                result.put(stampField, System.now());
                result.Show_to_Committee_Member__c = true;
            }
            results.add(result);
        }
    }

    // ---------------- button ----------------

    public class SendSummary {
        public Integer interviews = 0;
        public Integer succeeded = 0;
        public Integer failed = 0;
    }

    // "Email to Committee Member" button: sends the same "Interview Schedule" email (and portal notification) to every committee
    // member of the given proposals' latest interview (when it is Upcoming / Scheduled) right now (again each time it is used) - ONE email per member,
    // listing all of those interviews the member sits on - and records the outcome on each
    // Interview__c: Last_Email_Status__c = Success / Failed (Failed when any member's email failed or there was nobody to email),
    // Committee_Invite_Sent_At__c = now and Show_to_Committee_Member__c = true.
    public static SendSummary sendToCommitteeMembers(Set<Id> proposalIds) {
        return sendToCommitteeMembers(proposalIds, 'Committee_Invite_Sent_At__c');
    }

    // stampField: the Interview__c date/time field set to now (Committee_Invite_Sent_At__c by default).
    public static SendSummary sendToCommitteeMembers(Set<Id> proposalIds, String stampField) {
        // The status is checked after picking the latest, so a cancelled latest interview never brings back an older one.
        List<Interview__c> interviews = new List<Interview__c>();
        for (Interview__c interview : latestOnly([
            SELECT Id, Status__c, Start_Date_Time__c, Online__c, Venue__c, Street__c, City__c, State__c, Postal_Code__c, Country__c,
                   Proposal__c, Proposal__r.RecordTypeId, Proposal__r.RecordType.Name, Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c
            FROM Interview__c
            WHERE Proposal__c IN :proposalIds
            ORDER BY Start_Date_Time__c
        ])) {
            if (BUTTON_INTERVIEW_STATUSES.contains(interview.Status__c) && interview.Start_Date_Time__c != null) {
                interviews.add(interview);
            }
        }
        List<Interview__c> results = new List<Interview__c>();
        List<Notification__c> notifications = new List<Notification__c>();
        // All of them as one group: each member gets a single email however many proposals, schemes or dates are involved.
        sendGroup(interviews, results, notifications, stampField);
        if (!notifications.isEmpty()) {
            insert notifications;
        }
        if (!results.isEmpty()) {
            update results;
        }
        SendSummary summary = new SendSummary();
        summary.interviews = results.size();
        for (Interview__c result : results) {
            if (result.Last_Email_Status__c == 'Success') {
                summary.succeeded++;
            } else {
                summary.failed++;
            }
        }
        return summary;
    }

    // ---------------- helpers ----------------

    // The values of one panel member's email, from the interviews (in start order) they sit on.
    @TestVisible
    private static Map<String, String> panelValues(List<Interview__c> interviews) {
        Datetime earliest;
        Set<String> candidates = new Set<String>();
        Set<String> venues = new Set<String>();
        Set<String> dates = new Set<String>();
        Set<String> schemes = new Set<String>();
        List<String> details = new List<String>();
        for (Interview__c interview : interviews) {
            if (earliest == null || interview.Start_Date_Time__c < earliest) {
                earliest = interview.Start_Date_Time__c;
            }
            candidates.add(interview.Proposal__c == null ? String.valueOf(interview.Id) : String.valueOf(interview.Proposal__c));
            venues.add(venueOf(interview));
            dates.add(dateOf(interview));
            if (String.isNotBlank(schemeOf(interview))) {
                schemes.add(schemeOf(interview));
            }
            details.add(detailBlock(interview));
        }
        return new Map<String, String>{
            'Interview_Date' => readableList(dates),
            'Scheme_Name' => readableList(schemes),
            'Interview_Details_HTML' => String.join(details, ''),
            'Panel_Reporting_Time' => earliest.format('hh:mm a', TIME_ZONE),
            'Time_Zone' => TIME_ZONE_LABEL,
            'Interview_Venue' => String.join(new List<String>(venues), '; '),
            'Number_Of_Candidates' => String.valueOf(candidates.size())
        };
    }

    private static String dateOf(Interview__c interview) {
        return interview.Start_Date_Time__c.format('dd MMMM yyyy', TIME_ZONE);
    }

    private static String timeOf(Interview__c interview) {
        return interview.Start_Date_Time__c.format('hh:mm a', TIME_ZONE);
    }

    private static String schemeOf(Interview__c interview) {
        Proposal__c proposal = interview.Proposal__r;
        return proposal == null || proposal.RecordType == null ? '' : proposal.RecordType.Name;
    }

    // "A", "A and B", "A, B and C".
    private static String readableList(Set<String> values) {
        List<String> items = new List<String>(values);
        if (items.size() < 2) {
            return items.isEmpty() ? '' : items[0];
        }
        String last = items.remove(items.size() - 1);
        return String.join(items, ', ') + ' and ' + last;
    }

    // One interview in the email. Sent as HTML, so every value is escaped here.
    private static String detailBlock(Interview__c interview) {
        Proposal__c proposal = interview.Proposal__r;
        List<String> application = new List<String>();
        if (proposal != null) {
            for (String part : new List<String>{ proposal.Proposal_Id__c, proposal.Project_Title__c }) {
                if (String.isNotBlank(part)) {
                    application.add(part);
                }
            }
        }
        List<String> lines = new List<String>();
        if (!application.isEmpty()) {
            lines.add(detailLine('Application', String.join(application, ' - ')));
        }
        if (String.isNotBlank(schemeOf(interview))) {
            lines.add(detailLine('Scheme', schemeOf(interview)));
        }
        lines.add(detailLine('Date', dateOf(interview)));
        lines.add(detailLine('Time', timeOf(interview) + ' (' + TIME_ZONE_LABEL + ')'));
        lines.add(detailLine('Venue', venueOf(interview)));
        return '<p style="margin:0 0 12px;padding:16px 18px;background-color:#fce8ec;border-left:4px solid #b82348;color:#421428;">'
            + String.join(lines, '<br>') + '</p>';
    }

    private static String detailLine(String label, String value) {
        return '<strong>' + label + ':</strong> ' + value.escapeHtml4();
    }

    private static String notificationText(List<Interview__c> interviews, Map<String, String> values) {
        if (interviews.size() == 1) {
            return 'You are a panel member for the ' + values.get('Scheme_Name') + ' interviews on '
                + values.get('Interview_Date') + '. Reporting time: ' + values.get('Panel_Reporting_Time') + ' ('
                + values.get('Time_Zone') + '). Venue: ' + values.get('Interview_Venue')
                + '. Number of interviews: ' + values.get('Number_Of_Candidates') + '.';
        }
        List<String> schedule = new List<String>();
        for (Interview__c interview : interviews) {
            String applicationId = interview.Proposal__r == null ? null : interview.Proposal__r.Proposal_Id__c;
            schedule.add((String.isBlank(applicationId) ? '' : applicationId + ': ')
                + dateOf(interview) + ', ' + timeOf(interview) + ' (' + TIME_ZONE_LABEL + '), ' + venueOf(interview));
        }
        return 'You are a panel member for interviews. Number of interviews: ' + values.get('Number_Of_Candidates')
            + '. Schedule - ' + String.join(schedule, '; ') + '.';
    }

    private static String venueOf(Interview__c interview) {
        String venue = interview.Venue__c;
        if (String.isBlank(venue)) {
            List<String> parts = new List<String>();
            for (String part : new List<String>{interview.Street__c, interview.City__c, interview.State__c, interview.Postal_Code__c, interview.Country__c}) {
                if (String.isNotBlank(part)) {
                    parts.add(part.trim());
                }
            }
            venue = String.join(parts, ', ');
        }
        if (String.isBlank(venue)) {
            venue = interview.Online__c == true ? 'Online' : 'To be confirmed';
        }
        return venue;
    }

    @TestVisible
    private static String portalUrl() {
        URL_s__mdt site = URL_s__mdt.getInstance('React_Site_Link');
        String base = site == null || String.isBlank(site.URL_Value__c) ? '' : site.URL_Value__c.trim();
        if (String.isNotBlank(base) && !base.endsWith('/')) {
            base += '/';
        }
        return String.isBlank(base) ? '' : base + COMMITTEE_PORTAL_PATH;
    }

    // Proposal -> its committee members, one per person (keyed by email); the Committee Master's details
    // come first, the Committee Member record is the fallback.
    private static Map<Id, Map<String, Member>> committeeMembers(Set<Id> proposalIds) {
        Map<Id, Map<String, Member>> byProposal = new Map<Id, Map<String, Member>>();
        for (Proposal_Committee__c row : [
            SELECT Proposal__c,
                   Committee_Member__r.Title__c, Committee_Member__r.First_Name__c, Committee_Member__r.Last_Name__c,
                   Committee_Member__r.Email__c, Committee_Member__r.Committee_Master__c,
                   Committee_Member__r.Committee_Master__r.Title__c, Committee_Member__r.Committee_Master__r.First_Name__c,
                   Committee_Member__r.Committee_Master__r.Last_Name__c, Committee_Member__r.Committee_Master__r.Email__c
            FROM Proposal_Committee__c
            WHERE Proposal__c IN :proposalIds AND Committee_Member__c != null
        ]) {
            Committee_Member__c record = row.Committee_Member__r;
            Committee_Master__c master = record.Committee_Master__r;
            Member person = new Member();
            person.committeeMasterId = record.Committee_Master__c;
            person.email = master != null && String.isNotBlank(master.Email__c) ? master.Email__c : record.Email__c;
            person.name = master != null && String.isNotBlank(master.Last_Name__c)
                ? joinName(master.Title__c, master.First_Name__c, master.Last_Name__c)
                : joinName(record.Title__c, record.First_Name__c, record.Last_Name__c);
            if (String.isBlank(person.name)) {
                person.name = 'Panel Member';
            }
            if (String.isBlank(person.email) && person.committeeMasterId == null) {
                continue;
            }
            String key = String.isNotBlank(person.email) ? person.email.trim().toLowerCase() : String.valueOf(person.committeeMasterId);
            if (!byProposal.containsKey(row.Proposal__c)) {
                byProposal.put(row.Proposal__c, new Map<String, Member>());
            }
            if (!byProposal.get(row.Proposal__c).containsKey(key)) {
                byProposal.get(row.Proposal__c).put(key, person);
            }
        }
        return byProposal;
    }

    private static String joinName(String title, String firstName, String lastName) {
        List<String> parts = new List<String>();
        // "Other (not listed - please specify)" is a picklist placeholder, not a title.
        for (String part : new List<String>{title != null && title.startsWith('Other') ? null : title, firstName, lastName}) {
            if (String.isNotBlank(part)) {
                parts.add(part.trim());
            }
        }
        return String.join(parts, ' ');
    }
}