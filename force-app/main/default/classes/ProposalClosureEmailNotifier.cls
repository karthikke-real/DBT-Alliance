/*
 * Tells the applicant that a proposal is being closed: emails when Proposal__c.Proposal_Status__c
 * becomes 'Closure', for every scheme.
 *
 * Recipients: the proposal's Applicant_Proposal_Association__c rows where Is_Coordinator__c = true or
 * PI_Role__c = 'Team Lead PI' (individual schemes mark a coordinator, collaborative schemes a Team
 * Lead PI). One email per email address.
 *
 * Called from ProposalClosureEmailTrigger (after insert, after update): an email goes only when the
 * status is newly set to 'Closure', so saving the proposal again does not send it twice.
 * Template: Proposal_Closure_Notification.
 */
public without sharing class ProposalClosureEmailNotifier {

    @TestVisible private static final String CLOSURE_STATUS = 'Closure';
    @TestVisible private static final String TEMPLATE = 'Proposal_Closure_Notification';
    private static final String TIME_ZONE = 'Asia/Kolkata';
    // Up to two recipients per proposal, one SES callout each: stays inside the callout and query limits.
    private static final Integer CHUNK_SIZE = 40;

    public static void handle(List<Proposal__c> newRecords, Map<Id, Proposal__c> oldMap) {
        List<Id> closed = new List<Id>();
        for (Proposal__c proposal : newRecords) {
            Proposal__c previous = oldMap == null ? null : oldMap.get(proposal.Id);
            if (proposal.Proposal_Status__c == CLOSURE_STATUS
                && (previous == null || previous.Proposal_Status__c != CLOSURE_STATUS)) {
                closed.add(proposal.Id);
            }
        }
        if (!closed.isEmpty() && Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new Job(closed));
        }
    }

    public class Job implements Queueable, Database.AllowsCallouts {
        private List<Id> pending;

        public Job(List<Id> proposalIds) {
            this.pending = proposalIds;
        }

        public void execute(QueueableContext context) {
            List<Id> thisRun = new List<Id>();
            List<Id> later = new List<Id>();
            for (Id proposalId : pending) {
                if (thisRun.size() < CHUNK_SIZE) {
                    thisRun.add(proposalId);
                } else {
                    later.add(proposalId);
                }
            }
            send(thisRun);
            if (!later.isEmpty()) {
                System.enqueueJob(new Job(later));
            }
        }
    }

    private static void send(List<Id> proposalIds) {
        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Id__c, Proposal_Status__c, Project_Title__c, RecordType.Name,
                   Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ];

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

        for (Proposal__c proposal : proposals) {
            Map<String, Contact> people = recipients.get(proposal.Id);
            // The status may have changed again before this job ran.
            if (proposal.Proposal_Status__c != CLOSURE_STATUS || people == null) {
                System.debug('Closure email skipped for ' + proposal.Id + ': status changed, or no coordinator / Team Lead PI with an email.');
                continue;
            }
            Map<String, String> values = proposalValues(proposal);
            for (Contact person : people.values()) {
                try {
                    Map<String, String> personal = values.clone();
                    personal.put('Recipient_Name', fullName(person));
                    HttpResponse response = SESService.sendEmail(person.Email, TEMPLATE, personal);
                    if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                        System.debug(LoggingLevel.ERROR, 'Closure email not accepted for ' + proposal.Id + ': '
                            + (response == null ? 'no response' : String.valueOf(response.getStatusCode())));
                    }
                } catch (Exception ex) {
                    // Never block the closure itself.
                    System.debug(LoggingLevel.ERROR, 'Closure email failed for ' + proposal.Id + ': ' + ex.getMessage());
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

    private static Map<String, String> proposalValues(Proposal__c proposal) {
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
            'ClosureDate' => System.now().format('dd MMMM yyyy', TIME_ZONE)
        };
    }

    private static String orDash(String value) {
        return String.isBlank(value) ? '-' : value;
    }
}