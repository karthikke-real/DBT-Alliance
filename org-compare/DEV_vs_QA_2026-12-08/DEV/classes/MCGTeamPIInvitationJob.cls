// Draft: standalone queueable using the existing SESService.
public with sharing class MCGTeamPIInvitationJob implements Queueable, Database.AllowsCallouts {
    private Map<Id, Decimal> requests;
    private static final Integer CHUNK_SIZE = 10;
    private static final String TEMPLATE = 'MCG_Team_PI_Invitation';
    // CCG and CDG invite Co-Investigators with their own wording; MCG keeps the Team PI template.
    private static final String CO_I_TEMPLATE = 'CCG_CDG_Co_Investigator_Invitation';
    private static final Set<String> CO_I_SCHEMES = new Set<String>{'Catalytic_Collaborative_Grants_CCG', 'Career_Development_Grants_CDG'};

    @TestVisible
    private static String templateFor(String schemeDeveloperName) {
        return CO_I_SCHEMES.contains(schemeDeveloperName) ? CO_I_TEMPLATE : TEMPLATE;
    }

    public MCGTeamPIInvitationJob(Map<Id, Decimal> requests) {
        this.requests = new Map<Id, Decimal>(requests);
    }

    private static Decimal requestCount(Applicant_Proposal_Association__c record) {
        return record.Re_Notify_Count__c == null ? 0 : record.Re_Notify_Count__c;
    }

    private static String html(String value) {
        return value == null ? '' : value.escapeHtml4();
    }

    // The salutation is stored in the Contact's own Title__c field (not the standard Salutation).
    // The picklist's "Other (not listed - please specify)" entry is a placeholder, not a title.
    @TestVisible
    private static String title(Contact contact) {
        if (contact == null || String.isBlank(contact.Title__c) || contact.Title__c.startsWith('Other')) {
            return '';
        }
        return contact.Title__c;
    }

    public void execute(QueueableContext context) {
        if (requests.isEmpty()) return;
        Set<Id> selected = new Set<Id>();
        Map<Id, Decimal> remaining = new Map<Id, Decimal>();
        for (Id recordId : requests.keySet()) {
            if (selected.size() < CHUNK_SIZE) selected.add(recordId);
            else remaining.put(recordId, requests.get(recordId));
        }

        URL_s__mdt portal = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = portal == null ? null : portal.URL_Value__c;
        if (!String.isBlank(baseUrl)) baseUrl = baseUrl.trim();
        if (baseUrl != null && !baseUrl.endsWith('/')) baseUrl += '/';
        Boolean portalConfigured = !String.isBlank(baseUrl) && baseUrl.startsWith('https://');
        Set<String> activeTemplates = new Set<String>();
        for (EmailTemplate t : [
            SELECT DeveloperName FROM EmailTemplate WHERE DeveloperName IN (:TEMPLATE, :CO_I_TEMPLATE) AND IsActive = true
        ]) activeTemplates.add(t.DeveloperName);

        Map<Id, Applicant_Proposal_Association__c> attempted = new Map<Id, Applicant_Proposal_Association__c>();
        Map<Id, Applicant_Proposal_Association__c> source = new Map<Id, Applicant_Proposal_Association__c>();
        Set<String> supportedTypes = MCGTeamPIInvitationHandler.SUPPORTED_RECORD_TYPES;

        // Team Lead PI (name and email) per proposal, so invitees can tell who invited them.
        Set<Id> proposalIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c FROM Applicant_Proposal_Association__c WHERE Id IN :selected
        ]) proposalIds.add(apa.Proposal__c);
        Map<Id, Contact> leadByProposal = new Map<Id, Contact>();
        for (Applicant_Proposal_Association__c lead : [
            SELECT Proposal__c, Contact__r.Title__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds AND PI_Role__c = 'Team Lead PI' AND Type__c = 'Applicant' AND Contact__c != null
            ORDER BY CreatedDate DESC
        ]) leadByProposal.put(lead.Proposal__c, lead.Contact__r);
        for (Applicant_Proposal_Association__c record : [
            SELECT Id, Contact__c, Contact__r.Title__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email,
                Proposal__c, Proposal__r.Proposal_Id__c,Proposal__r.RecordType.Name, Proposal__r.RecordType.DeveloperName, PI_Role__c, Type__c,
                Team_Participation_Status__c, Team_Eligibility_Confirmed_At__c, Email_Sent__c, Proposal__r.Proposal_Status__c, Re_Notify_Count__c, Notify_through_Email__c
            FROM Applicant_Proposal_Association__c WHERE Id IN :selected
                AND Proposal__r.RecordType.DeveloperName IN :supportedTypes
        ]) {
            if (!CollaborativeTeamParticipation.canInvite(record) || record.Proposal__r.Proposal_Status__c!='Draft' || !CollaborativeRoles.isMember(record.PI_Role__c) || record.Type__c != 'Applicant' ||
                record.Contact__c == null || record.Notify_through_Email__c != true ||
                requestCount(record) != requests.get(record.Id)) continue;

            // A bearer invitation is scoped to this APA and the current recipient.
            // Reminders rotate the token. Only successful sends replace the old link.
            String token=EncodingUtil.convertToHex(Crypto.generateAesKey(256));
            Datetime expires=System.now().addDays(14);
            String link;
            String templateName = templateFor(record.Proposal__r.RecordType.DeveloperName);
            Boolean configured = portalConfigured && activeTemplates.contains(templateName);
            if(configured && !String.isBlank(record.Contact__r.Email)) link=baseUrl+'team-pi-invitation?apaId='+record.Id+'&token='+token;
            Boolean accepted = false;
            String failure;
            if (!configured) failure = 'Invitation template or HTTPS portal URL is not configured.';
            else if (String.isBlank(record.Contact__r.Email)) failure = 'The Team PI Contact has no email address.';
            else {
                try {
                    Contact leadPI = leadByProposal.get(record.Proposal__c);
                    String leadName = leadPI == null ? '' : ((title(leadPI) == '' ? '' : title(leadPI) + ' ') +
                        (leadPI.FirstName == null ? '' : leadPI.FirstName + ' ') + leadPI.LastName).trim();
                    HttpResponse response = SESService.sendEmail(record.Contact__r.Email, templateName,
                        new Map<String, String>{
                            'Salutation' => html(title(record.Contact__r)),
                            'LeadPIName' => html(leadName),
                            'LeadPIEmail' => html(leadPI == null ? null : leadPI.Email),
                            'FirstName' => html(record.Contact__r.FirstName),
                            'LastName' => html(record.Contact__r.LastName),
                            'Email' => html(record.Contact__r.Email),
                            'ProposalId' => html(record.Proposal__r.Proposal_Id__c),
							'SchemeName' => html(record.Proposal__r.RecordType.Name),
                            // SESService bypasses its own escaping for _HTML keys.
                            // Escape the URL exactly once here, as for Sponsors.
                            'InvitationLink_HTML' => html(link),
                            'DeclineLink_HTML' => html(link == null ? null : link + '&action=decline')
                        }
                    );
                    accepted = response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300;
                    if (!accepted) failure = response == null ? 'Email provider returned no response.' :
                        'Email provider returned HTTP ' + response.getStatusCode() + '.';
                } catch (Exception error) {
                    // Do not persist provider bodies, credentials or recipient data.
                    failure = 'Email provider request failed. Check restricted Salesforce debug logs.';
                }
            }
            Datetime attemptedAt = System.now();
            attempted.put(record.Id, new Applicant_Proposal_Association__c(
                Id = record.Id, Email_Sent__c = accepted, Email_Last_Attempt_At__c = attemptedAt,
                Email_Last_Error__c = failure
            ));
            if (accepted) {
                Applicant_Proposal_Association__c sent=attempted.get(record.Id);
                sent.Email_Sent_At__c=attemptedAt;sent.Invitation_Link__c=link;
                sent.Team_Invitation_Token_Hash__c=CollaborativeTeamParticipation.digest(token,record);
                sent.Team_Invitation_Expires_At__c=expires;sent.Team_Participation_Status__c='Notified';
            }
            source.put(record.Id, record);
        }

        // Finish every callout before any DML. Recheck under lock so an older job
        // cannot replace the recorded result of a newer request or changed recipient.
        List<Applicant_Proposal_Association__c> updates = new List<Applicant_Proposal_Association__c>();
        Set<Id> attemptedIds = attempted.keySet();
        if (!attemptedIds.isEmpty()) {
            for (Applicant_Proposal_Association__c latest : [
                SELECT Id, Contact__c, Contact__r.Email, Proposal__c, PI_Role__c,
                    Type__c, Team_Participation_Status__c, Team_Eligibility_Confirmed_At__c, Email_Sent__c, Proposal__r.Proposal_Status__c, Notify_through_Email__c, Re_Notify_Count__c
                FROM Applicant_Proposal_Association__c WHERE Id IN :attemptedIds FOR UPDATE
            ]) {
                Applicant_Proposal_Association__c original = source.get(latest.Id);
                if (CollaborativeTeamParticipation.canInvite(latest) && latest.Proposal__r.Proposal_Status__c=='Draft' && latest.Contact__c == original.Contact__c && latest.Proposal__c == original.Proposal__c &&
                    latest.Contact__r.Email == original.Contact__r.Email && CollaborativeRoles.isMember(latest.PI_Role__c) &&
                    latest.Type__c == 'Applicant' && latest.Notify_through_Email__c == true &&
                    requestCount(latest) == requests.get(latest.Id)) updates.add(attempted.get(latest.Id));
            }
        }
        if (!updates.isEmpty()) update updates;
        if (!remaining.isEmpty()) System.enqueueJob(new MCGTeamPIInvitationJob(remaining));
    }
}