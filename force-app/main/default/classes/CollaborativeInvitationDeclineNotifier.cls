/*
 * Tells the Team Lead PI when an invited Team PI / Co-Investigator declines the invitation.
 *
 * "Declines" = Applicant_Proposal_Association__c.Team_Participation_Status__c becomes 'Not Interested'
 * (that is how CollaborativeTeamInvitationAPI records a decline). Called from
 * ApplicantProposalAssociationTrigger (after update), so any path that records the decline is covered.
 *
 * The email template follows the scheme of the proposal:
 *   MCG        -> MCG_Team_PI_Invitation_Declined                  (the invitee is a "Team PI")
 *   CCG / CDG  -> CCG_CDG_Co_Investigator_Invitation_Declined      (the invitee is a "Co-Investigator")
 *
 * The email goes to the proposal's Team Lead PI. Names are written Salutation (Contact.Title__c) + First name + Last name.
 */
public without sharing class CollaborativeInvitationDeclineNotifier {

    private static final String DECLINED_STATUS = 'Not Interested';
    private static final Integer CHUNK_SIZE = 50; // one SES callout per decline, well inside the callout limit

    @TestVisible private static final String MCG_TEMPLATE = 'MCG_Team_PI_Invitation_Declined';
    @TestVisible private static final String CO_INVESTIGATOR_TEMPLATE = 'CCG_CDG_Co_Investigator_Invitation_Declined';

    @TestVisible
    private static String templateFor(String proposalRecordTypeDeveloperName) {
        if (proposalRecordTypeDeveloperName == MCGTeamPIInvitationHandler.MCG_RECORD_TYPE) {
            return MCG_TEMPLATE;
        }
        if (proposalRecordTypeDeveloperName == 'Catalytic_Collaborative_Grants_CCG'
            || proposalRecordTypeDeveloperName == 'Career_Development_Grants_CDG') {
            return CO_INVESTIGATOR_TEMPLATE;
        }
        return null;
    }

    // Trigger entry point (after update).
    public static void onDeclined(List<Applicant_Proposal_Association__c> newRecords, Map<Id, Applicant_Proposal_Association__c> oldMap) {
        if (newRecords == null || oldMap == null) {
            return;
        }
        Set<Id> declinedIds = new Set<Id>();
        for (Applicant_Proposal_Association__c record : newRecords) {
            Applicant_Proposal_Association__c previous = oldMap.get(record.Id);
            if (previous != null
                && record.Team_Participation_Status__c == DECLINED_STATUS
                && previous.Team_Participation_Status__c != DECLINED_STATUS
                && record.Type__c == 'Applicant'
                && CollaborativeRoles.isMember(record.PI_Role__c)) {
                declinedIds.add(record.Id);
            }
        }
        if (!declinedIds.isEmpty()) {
            System.enqueueJob(new Job(declinedIds));
        }
    }

    // Salutation + First name + Last name. The salutation is the Contact's own Title__c field (not the
    // standard Salutation); the picklist's "Other (not listed - please specify)" is a placeholder, so it is left out.
    @TestVisible
    private static String fullName(Contact contact) {
        String title = (String.isBlank(contact.Title__c) || contact.Title__c.startsWith('Other')) ? null : contact.Title__c;
        List<String> parts = new List<String>();
        for (String part : new List<String>{title, contact.FirstName, contact.LastName}) {
            if (String.isNotBlank(part)) {
                parts.add(part);
            }
        }
        return String.join(parts, ' ');
    }

    public class Job implements Queueable, Database.AllowsCallouts {
        private List<Id> pending;

        public Job(Set<Id> declinedIds) {
            this.pending = new List<Id>(declinedIds);
        }

        public void execute(QueueableContext context) {
            Set<Id> thisRun = new Set<Id>();
            List<Id> later = new List<Id>();
            for (Id recordId : pending) {
                if (thisRun.size() < CHUNK_SIZE) {
                    thisRun.add(recordId);
                } else {
                    later.add(recordId);
                }
            }

            List<Applicant_Proposal_Association__c> declined = new List<Applicant_Proposal_Association__c>();
            Set<Id> proposalIds = new Set<Id>();
            for (Applicant_Proposal_Association__c record : [
                SELECT Id, Proposal__c, Proposal__r.Proposal_Id__c, Proposal__r.RecordType.DeveloperName, Proposal__r.RecordType.Name,
                       Contact__r.Title__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email,
                       Team_Participation_Status__c
                FROM Applicant_Proposal_Association__c
                WHERE Id IN :thisRun
            ]) {
                if (record.Team_Participation_Status__c == DECLINED_STATUS
                    && record.Contact__r != null
                    && templateFor(record.Proposal__r.RecordType.DeveloperName) != null) {
                    declined.add(record);
                    proposalIds.add(record.Proposal__c);
                }
            }

            // The Team Lead PI of each proposal (the first one created).
            Map<Id, Contact> leadByProposal = new Map<Id, Contact>();
            for (Applicant_Proposal_Association__c lead : [
                SELECT Proposal__c, Contact__r.Title__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds AND PI_Role__c = 'Team Lead PI' AND Type__c = 'Applicant' AND Contact__c != null
                ORDER BY CreatedDate ASC
            ]) {
                if (!leadByProposal.containsKey(lead.Proposal__c)) {
                    leadByProposal.put(lead.Proposal__c, lead.Contact__r);
                }
            }

            for (Applicant_Proposal_Association__c record : declined) {
                Contact lead = leadByProposal.get(record.Proposal__c);
                if (lead == null || String.isBlank(lead.Email)) {
                    System.debug('Decline notice skipped for ' + record.Id + ': the proposal has no Team Lead PI with an email address.');
                    continue;
                }
                try {
                    SESService.sendEmail(lead.Email, templateFor(record.Proposal__r.RecordType.DeveloperName), new Map<String, String>{
                        'LeadPIName' => fullName(lead),
                        'InviteeName' => fullName(record.Contact__r),
                        'ProposalId' => record.Proposal__r.Proposal_Id__c == null ? '' : record.Proposal__r.Proposal_Id__c,
                        'SchemeName' => record.Proposal__r.RecordType.Name,
                        'Email' => record.Contact__r.Email == null ? '' : record.Contact__r.Email
                    });
                } catch (Exception ex) {
                    // Never block or roll back the invitee's decline.
                    System.debug('Decline notice failed for ' + record.Id + ': ' + ex.getMessage());
                }
            }

            if (!later.isEmpty()) {
                System.enqueueJob(new Job(new Set<Id>(later)));
            }
        }
    }
}