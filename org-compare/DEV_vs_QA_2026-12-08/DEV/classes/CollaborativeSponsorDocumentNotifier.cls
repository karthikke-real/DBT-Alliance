// Notifications for Collaborative Grants (MCG / CDG / CCG) when a Sponsor submits their Full-stage
// document. Called from CollaborativeSponsorDocumentTrigger (after insert / after update).
// Same notification mechanism as the other handlers (NotificationHandler, ResubmitNotificationHandler):
// a Notification__c per recipient Contact, which the existing notification read-tracking picks up.
// The same recipients also get an email (template MCG_Sponsor_Document_Submitted) sent through
// SESService by CollabSponsorDocumentEmailJob.
public without sharing class CollaborativeSponsorDocumentNotifier {
    private static final String SPONSOR_ROLE = 'Sponsor';
    private static final String SUBMITTED = 'Submitted';
    private static final String TEAM_PI = 'Team PI';
    private static final String TEAM_LEAD_PI = 'Team Lead PI';
    private static final String TITLE = 'Sponsor Document Submitted';

    public static void createNotifications(List<Proposal_Participant_Association__c> newRows, Map<Id, Proposal_Participant_Association__c> oldMap) {
        Set<Id> candidateIds = new Set<Id>();
        for (Proposal_Participant_Association__c row : newRows) {
            Proposal_Participant_Association__c oldRow = oldMap == null ? null : oldMap.get(row.Id);
            Boolean becameSubmitted = row.Document_Status_for_Full__c == SUBMITTED
                && (oldRow == null || oldRow.Document_Status_for_Full__c != SUBMITTED);
            // Only Sponsor rows whose Full-stage document has just become Submitted (with a document URL).
            if (row.Roles__c == SPONSOR_ROLE && becameSubmitted && String.isNotBlank(row.Document_URL_for_Full__c)
                && row.Proposal__c != null && row.Participant__c != null) {
                candidateIds.add(row.Id);
            }
        }
        if (candidateIds.isEmpty()) {
            return;
        }

        List<Proposal_Participant_Association__c> sponsors = [
            SELECT Id, Proposal__c, Participant__r.Name, Participant__r.AccountId, Participant__r.Account.Name,
                   Proposal__r.Proposal_Id__c
            FROM Proposal_Participant_Association__c
            WHERE Id IN :candidateIds
            AND Roles__c = :SPONSOR_ROLE
            AND Proposal__r.RecordType.DeveloperName IN :CollaborativeSponsorRules.SCHEMES
        ];
        if (sponsors.isEmpty()) {
            return;
        }

        Set<Id> proposalIds = new Set<Id>();
        for (Proposal_Participant_Association__c sponsor : sponsors) {
            proposalIds.add(sponsor.Proposal__c);
        }

        // Team PIs (matched by institution) and the Team Lead PI of each proposal.
        Map<Id, List<Applicant_Proposal_Association__c>> teamPIsByProposal = new Map<Id, List<Applicant_Proposal_Association__c>>();
        Map<Id, Applicant_Proposal_Association__c> leadByProposal = new Map<Id, Applicant_Proposal_Association__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Proposal__c, Contact__c, Contact__r.AccountId, Contact__r.Title__c, Contact__r.Salutation,
                   Contact__r.FirstName, Contact__r.LastName, Contact__r.Email, PI_Role__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds
            AND Type__c = 'Applicant'
            AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES
            AND Contact__c != null
            ORDER BY CreatedDate ASC
        ]) {
            if (apa.PI_Role__c == TEAM_LEAD_PI) {
                if (!leadByProposal.containsKey(apa.Proposal__c)) {
                    leadByProposal.put(apa.Proposal__c, apa);
                }
            } else {
                if (!teamPIsByProposal.containsKey(apa.Proposal__c)) {
                    teamPIsByProposal.put(apa.Proposal__c, new List<Applicant_Proposal_Association__c>());
                }
                teamPIsByProposal.get(apa.Proposal__c).add(apa);
            }
        }

        List<Notification__c> notifications = new List<Notification__c>();
        List<CollabSponsorDocumentEmailJob.EmailData> emails = new List<CollabSponsorDocumentEmailJob.EmailData>();
        String portalLinkHtml = CollabSponsorDocumentEmailJob.buildPortalLinkHtml();
        Set<String> created = new Set<String>();
        for (Proposal_Participant_Association__c sponsor : sponsors) {
            String description = buildDescription(sponsor);

            // Team PI(s) belonging to the sponsor's institution.
            Id sponsorAccountId = sponsor.Participant__r.AccountId;
            if (sponsorAccountId != null && teamPIsByProposal.containsKey(sponsor.Proposal__c)) {
                for (Applicant_Proposal_Association__c pi : teamPIsByProposal.get(sponsor.Proposal__c)) {
                    if (pi.Contact__r.AccountId == sponsorAccountId) {
                        addRecipient(notifications, emails, created, sponsor, pi, description, portalLinkHtml);
                    }
                }
            }

            // Team Lead PI - one notification (and email) for every submitted Sponsor document.
            Applicant_Proposal_Association__c lead = leadByProposal.get(sponsor.Proposal__c);
            if (lead != null) {
                addRecipient(notifications, emails, created, sponsor, lead, description, portalLinkHtml);
            }
        }

        if (!notifications.isEmpty()) {
            insert notifications;
        }
        // SES is a callout, so the emails go out from a queueable once this transaction commits.
        if (!emails.isEmpty() && !System.isFuture() && !System.isBatch()) {
            System.enqueueJob(new CollabSponsorDocumentEmailJob(emails));
        }
    }

    private static void addRecipient(
        List<Notification__c> notifications,
        List<CollabSponsorDocumentEmailJob.EmailData> emails,
        Set<String> created,
        Proposal_Participant_Association__c sponsor,
        Applicant_Proposal_Association__c recipient,
        String description,
        String portalLinkHtml
    ) {
        String key = sponsor.Id + '|' + recipient.Contact__c;
        if (!created.add(key)) {
            return;
        }

        Notification__c notif = new Notification__c();
        notif.Contact__c = recipient.Contact__c;
        notif.Title__c = TITLE;
        notif.Description__c = description;
        notif.Expiry_Date__c = Date.today().addDays(30);
        notifications.add(notif);

        if (String.isNotBlank(recipient.Contact__r.Email)) {
            CollabSponsorDocumentEmailJob.EmailData email = new CollabSponsorDocumentEmailJob.EmailData();
            email.toAddress = recipient.Contact__r.Email;
            email.mergeValues = new Map<String, String>{
                'Title' => String.isNotBlank(recipient.Contact__r.Title__c) ? recipient.Contact__r.Title__c : recipient.Contact__r.Salutation,
                'FirstName' => recipient.Contact__r.FirstName,
                'LastName' => recipient.Contact__r.LastName,
                'SponsorName' => sponsor.Participant__r.Name,
                'SponsorOrganisation' => sponsor.Participant__r.Account != null ? sponsor.Participant__r.Account.Name : '',
                'ProposalId' => sponsor.Proposal__r != null ? sponsor.Proposal__r.Proposal_Id__c : '',
                'PortalLink_HTML' => portalLinkHtml
            };
            emails.add(email);
        }
    }

    private static String buildDescription(Proposal_Participant_Association__c sponsor) {
        String institution = sponsor.Participant__r.Account != null ? sponsor.Participant__r.Account.Name : null;
        String proposalId = sponsor.Proposal__r != null ? sponsor.Proposal__r.Proposal_Id__c : null;
        return 'Sponsor ' + sponsor.Participant__r.Name
            + (String.isNotBlank(institution) ? ' (' + institution + ')' : '')
            + ' has submitted their document'
            + (String.isNotBlank(proposalId) ? ' for proposal ' + proposalId : '') + '.';
    }
}