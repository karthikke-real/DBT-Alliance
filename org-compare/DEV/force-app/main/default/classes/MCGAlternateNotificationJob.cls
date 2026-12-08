public with sharing class MCGAlternateNotificationJob implements Queueable, Database.AllowsCallouts {
    private Map<Id, Decimal> requests;
    public MCGAlternateNotificationJob(Map<Id, Decimal> requests) { this.requests = requests.clone(); }

    // Hash stored in Invitation_Token_Hash__c; the token itself is only in the emailed link.
    // The react page / alternateInvitation endpoint recomputes the same value to verify a link.
    public static String digest(String token, Additional_Partcipant__c row) {
        String email = row.Email__c == null ? '' : row.Email__c.trim().toLowerCase();
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(token + ':' + row.Id + ':' + row.Proposal__c + ':' + row.Contact__c + ':' + email)));
    }

    public class PiSummary {
        public List<String> names = new List<String>();
        public List<String> institutions = new List<String>();
    }

    // All PIs on each proposal (Team Lead PI first) and their distinct host institutions.
    public static Map<Id, PiSummary> piSummaries(Set<Id> proposalIds) {
        Map<Id, PiSummary> result = new Map<Id, PiSummary>();
        List<Applicant_Proposal_Association__c> pis = new List<Applicant_Proposal_Association__c>();
        List<Applicant_Proposal_Association__c> leads = new List<Applicant_Proposal_Association__c>();
        for (Applicant_Proposal_Association__c pi : [SELECT Proposal__c, PI_Role__c, Contact__r.Name, Contact__r.Account.Name FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds AND Type__c = 'Applicant' AND PI_Role__c IN ('Team Lead PI', 'Team PI') AND Contact__c != null ORDER BY CreatedDate, Id]) {
            if (pi.PI_Role__c == 'Team Lead PI') leads.add(pi); else pis.add(pi);
        }
        leads.addAll(pis);
        for (Applicant_Proposal_Association__c pi : leads) {
            if (!result.containsKey(pi.Proposal__c)) result.put(pi.Proposal__c, new PiSummary());
            PiSummary summary = result.get(pi.Proposal__c);
            if (!summary.names.contains(pi.Contact__r.Name)) summary.names.add(pi.Contact__r.Name);
            String institution = pi.Contact__r.Account == null ? null : pi.Contact__r.Account.Name;
            if (String.isNotBlank(institution) && !summary.institutions.contains(institution)) summary.institutions.add(institution);
        }
        return result;
    }

    private static Integer expirationDays() {
        try { return Integer.valueOf(Label.Alternate_PI_Link_Expiration_Days.trim()); }
        catch (Exception ex) { return 5; }
    }

    public void execute(QueueableContext context) {
        Set<Id> ids = requests.keySet();
        List<Additional_Partcipant__c> updates = new List<Additional_Partcipant__c>();
        Map<Id, Decimal> remaining = new Map<Id, Decimal>();
        Integer processed = 0;
        URL_s__mdt portal = URL_s__mdt.getInstance('React_Site_Link');
        // TODO: the Alternate PI react page does not exist yet - placeholder base URL until the real link is known.
        String baseUrl = portal == null || String.isBlank(portal.URL_Value__c) ? 'https://example.com/' : portal.URL_Value__c.trim();
        if (!baseUrl.endsWith('/')) baseUrl += '/';
        Integer days = expirationDays();
        Id mcgType = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        for (Additional_Partcipant__c row : [SELECT Id, Roles__c, Notify_through_Email__c, Re_Notify_Count__c,
            Email__c, Title__c, First_Name__c, Last_Name__c, Organisation__c, Proposal__c,
            Contact__c, Contact__r.Email, Contact__r.FirstName, Contact__r.LastName, Contact__r.AccountId,
            Applicant_Proposal_Association__r.Proposal__c, Applicant_Proposal_Association__r.PI_Role__c,
            Applicant_Proposal_Association__r.Contact__c, Applicant_Proposal_Association__r.Contact__r.AccountId, Applicant_Proposal_Association__r.Contact__r.Name, Applicant_Proposal_Association__r.Contact__r.Account.Name,
            First_Email_Sent_Date_and_Time__c, Proposal__r.RecordTypeId,
            Proposal__r.Proposal_Id__c FROM Additional_Partcipant__c WHERE Id IN :ids ORDER BY Id]) {
            Decimal count = row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c;
            if (row.Roles__c != 'Alternate PI' || row.Notify_through_Email__c != true || count != requests.get(row.Id)
                || row.Proposal__r == null || row.Proposal__r.RecordTypeId != mcgType) continue;
            if (processed >= 10) { remaining.put(row.Id, count); continue; }
            processed++;
            if (row.Contact__r == null || row.Applicant_Proposal_Association__r == null || row.Applicant_Proposal_Association__r.Contact__r == null
                || row.Applicant_Proposal_Association__r.Proposal__c != row.Proposal__c
                || (row.Applicant_Proposal_Association__r.PI_Role__c != 'Team Lead PI' && row.Applicant_Proposal_Association__r.PI_Role__c != 'Team PI')
                || row.Contact__c == row.Applicant_Proposal_Association__r.Contact__c
                || row.Contact__r.AccountId == null || row.Contact__r.AccountId != row.Applicant_Proposal_Association__r.Contact__r.AccountId
                || row.Contact__r.Email != row.Email__c) continue;
            Boolean accepted = false;
            String token = EncodingUtil.convertToHex(Crypto.generateAesKey(256));
            String link = baseUrl + 'team-pi-alternate-invitation?participantId=' + row.Id + '&token=' + token;
            if (String.isNotBlank(row.Email__c)) {
                try {
                    HttpResponse response = SESService.sendEmail(row.Email__c, 'MCG_Team_PI_Alternate_Notification', new Map<String, String>{
                        'Title' => row.Title__c, 'FirstName' => row.Contact__r.FirstName, 'LastName' => row.Contact__r.LastName,
                        'PIName' => row.Applicant_Proposal_Association__r.Contact__r.Name, 'Organisation' => row.Organisation__c, 'ProposalId' => row.Proposal__r.Proposal_Id__c,
                        // Only the PI this person is the Alternate for, and that PI's institution.
                        'PIInstitution' => row.Applicant_Proposal_Association__r.Contact__r.Account == null ? '' : row.Applicant_Proposal_Association__r.Contact__r.Account.Name,
                        'ExpiryDays' => String.valueOf(days),
                        // SESService bypasses its own escaping for _HTML keys, so escape the URL once here.
                        'InvitationLink_HTML' => link.escapeHtml4()
                    });
                    accepted = response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300;
                } catch (Exception ex) { accepted = false; }
            }
            Additional_Partcipant__c saved = new Additional_Partcipant__c(Id = row.Id, Email_Sent__c = accepted);
            if (accepted && row.First_Email_Sent_Date_and_Time__c == null) saved.First_Email_Sent_Date_and_Time__c = System.now();
            if (accepted) {
                // Each send (including reminders) issues a new token, so older links stop working.
                Datetime sentAt = System.now();
                saved.Invite_Send_AT__c = sentAt;
                saved.Invitation_Expires_At__c = sentAt.addDays(days);
                saved.Invitation_Token_Hash__c = digest(token, row);
                saved.Invitation_Link__c = link;
                saved.Participation_Status__c = 'Invited';
            }
            updates.add(saved);
        }
        if (!updates.isEmpty()) update updates;
        if (!remaining.isEmpty()) System.enqueueJob(new MCGAlternateNotificationJob(remaining));
    }
}