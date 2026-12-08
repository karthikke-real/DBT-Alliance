// Draft: standalone queueable using the existing SESService.
public with sharing class MCGTeamPIInvitationJob implements Queueable, Database.AllowsCallouts {
    private Map<Id, Decimal> requests;
    private static final Integer CHUNK_SIZE = 10;
    private static final String TEMPLATE = 'MCG_Team_PI_Invitation';

    public MCGTeamPIInvitationJob(Map<Id, Decimal> requests) {
        this.requests = new Map<Id, Decimal>(requests);
    }

    private static Decimal requestCount(Applicant_Proposal_Association__c record) {
        return record.Re_Notify_Count__c == null ? 0 : record.Re_Notify_Count__c;
    }

    private static String html(String value) {
        return value == null ? '' : value.escapeHtml4();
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
        Boolean configured = !String.isBlank(baseUrl) && baseUrl.startsWith('https://') && [
            SELECT count() FROM EmailTemplate WHERE DeveloperName = :TEMPLATE AND IsActive = true
        ] == 1;

        Map<Id, Applicant_Proposal_Association__c> attempted = new Map<Id, Applicant_Proposal_Association__c>();
        Map<Id, Applicant_Proposal_Association__c> source = new Map<Id, Applicant_Proposal_Association__c>();
        Set<String> supportedTypes = MCGTeamPIInvitationHandler.SUPPORTED_RECORD_TYPES;
        for (Applicant_Proposal_Association__c record : [
            SELECT Id, Contact__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email,
                Proposal__c, Proposal__r.Proposal_Id__c, Proposal__r.RecordType.Name, PI_Role__c, Type__c,
                Team_Participation_Status__c, Team_Eligibility_Confirmed_At__c, Email_Sent__c, Proposal__r.Proposal_Status__c, Re_Notify_Count__c, Notify_through_Email__c
            FROM Applicant_Proposal_Association__c WHERE Id IN :selected
                AND Proposal__r.RecordType.DeveloperName IN :supportedTypes
        ]) {
            if (!CollaborativeTeamParticipation.canInvite(record) || record.Proposal__r.Proposal_Status__c!='Draft' || record.PI_Role__c != 'Team PI' || record.Type__c != 'Applicant' ||
                record.Contact__c == null || record.Notify_through_Email__c != true ||
                requestCount(record) != requests.get(record.Id)) continue;

            // A bearer invitation is scoped to this APA and the current recipient.
            // Reminders rotate the token. Only successful sends replace the old link.
            String token=EncodingUtil.convertToHex(Crypto.generateAesKey(256));
            Datetime expires=System.now().addDays(14);
            String link;
            if(configured && !String.isBlank(record.Contact__r.Email)) link=baseUrl+'team-pi-invitation?apaId='+record.Id+'&token='+token;
            Boolean accepted = false;
            String failure;
            if (!configured) failure = 'Invitation template or HTTPS portal URL is not configured.';
            else if (String.isBlank(record.Contact__r.Email)) failure = 'The Team PI Contact has no email address.';
            else {
                try {
                    HttpResponse response = SESService.sendEmail(record.Contact__r.Email, TEMPLATE,
                        new Map<String, String>{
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
                    latest.Contact__r.Email == original.Contact__r.Email && latest.PI_Role__c == 'Team PI' &&
                    latest.Type__c == 'Applicant' && latest.Notify_through_Email__c == true &&
                    requestCount(latest) == requests.get(latest.Id)) updates.add(attempted.get(latest.Id));
            }
        }
        if (!updates.isEmpty()) update updates;
        if (!remaining.isEmpty()) System.enqueueJob(new MCGTeamPIInvitationJob(remaining));
    }
}