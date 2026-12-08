// Shared sponsor invitations for MCG, CCG and CDG.
// Lead institution keeps the existing portal queueable; other institutions use a scoped direct-link job.
public with sharing class MCGSponsorInvitationHandler {
    private static final Set<String> SCHEME_TYPES = new Set<String>{
        'Multi_institutional_Collaborative_Grants_MCG',
        'Catalytic_Collaborative_Grants_CCG',
        'Career_Development_Grants_CDG'
    };
    private static final String TEMPLATE = 'MCG_Sponsor_Invitation';

    private static Set<Id> managedProposals(List<Proposal_Participant_Association__c> records) {
        Set<Id> ids = new Set<Id>();
        for (Proposal_Participant_Association__c record : records) {
            if (record.Roles__c == 'Sponsor' && record.Proposal__c != null) ids.add(record.Proposal__c);
        }
        Set<Id> result = new Set<Id>();
        if (!ids.isEmpty()) {
            for (Proposal__c proposal : [SELECT Id FROM Proposal__c WHERE Id IN :ids AND RecordType.DeveloperName IN :SCHEME_TYPES]) result.add(proposal.Id);
        }
        return result;
    }

    // Call this at the top of BOTH existing generic invitation methods so an
    // managed Sponsor can never also enter the initial/Full Host invitation paths.
    public static List<Proposal_Participant_Association__c> excludingManagedSponsors(
        List<Proposal_Participant_Association__c> records
    ) {
        Set<Id> managed = managedProposals(records);
        List<Proposal_Participant_Association__c> result = new List<Proposal_Participant_Association__c>();
        for (Proposal_Participant_Association__c record : records) {
            if (record.Roles__c != 'Sponsor' || !managed.contains(record.Proposal__c)) result.add(record);
        }
        return result;
    }

    @TestVisible private static Boolean shouldQueue(
        Proposal_Participant_Association__c record, Proposal_Participant_Association__c previous
    ) {
        if (record.Roles__c != 'Sponsor' || record.Proposal__c == null || record.Participant__c == null || record.Notify_through_Email__c != true) return false;
        if (previous == null || previous.Notify_through_Email__c != true) return true;
        Decimal nextCount = record.Re_Notify_Count__c == null ? 0 : record.Re_Notify_Count__c;
        Decimal oldCount = previous.Re_Notify_Count__c == null ? 0 : previous.Re_Notify_Count__c;
        return nextCount > oldCount;
    }

    public static void sendSponsorInvitationEmails(
        List<Proposal_Participant_Association__c> records,
        Map<Id, Proposal_Participant_Association__c> oldMap
    ) {
        List<Proposal_Participant_Association__c> candidates = new List<Proposal_Participant_Association__c>();
        for (Proposal_Participant_Association__c record : records) {
            if (shouldQueue(record, oldMap == null ? null : oldMap.get(record.Id))) candidates.add(record);
        }
        if (candidates.isEmpty()) return;
        Set<Id> managed = managedProposals(candidates);
        Set<Id> contacts = new Set<Id>();
        for (Proposal_Participant_Association__c record : candidates) {
            if (managed.contains(record.Proposal__c)) contacts.add(record.Participant__c);
        }
        if (contacts.isEmpty()) return;
        Set<Id> candidateIds=new Set<Id>();for(Proposal_Participant_Association__c row:candidates)if(managed.contains(row.Proposal__c))candidateIds.add(row.Id);
        Map<Id,CollaborativeSponsorEndorsementRules.Context> routes=CollaborativeSponsorEndorsementRules.contexts(candidateIds);
        Map<Id,Decimal> directRequests=new Map<Id,Decimal>();
        List<SObject> directTemplates=Database.query('SELECT HtmlValue FROM EmailTemplate WHERE DeveloperName = \'Collaborative_Sponsor_Endorsement\' AND IsActive=true');
        Boolean directTemplateReady=directTemplates.size()==1&&String.valueOf(directTemplates[0].get('HtmlValue')).contains('{{InvitationLink_HTML}}');
        URL_s__mdt portal = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = portal == null ? null : portal.URL_Value__c;
        if (!String.isBlank(baseUrl)) {
            baseUrl = baseUrl.trim();
            if (!baseUrl.endsWith('/')) baseUrl += '/';
        }
        Boolean validConfiguration = !String.isBlank(baseUrl) && baseUrl.startsWith('https://') &&
            [SELECT count() FROM EmailTemplate WHERE DeveloperName = :TEMPLATE AND IsActive = true] == 1;
        Map<Id, Contact> people = new Map<Id, Contact>([SELECT Id, Email, Firebase_UID__c FROM Contact WHERE Id IN :contacts]);
        List<Id> ids = new List<Id>();
        Map<Id, String> links = new Map<Id, String>();
        for (Proposal_Participant_Association__c record : candidates) {
            if (!managed.contains(record.Proposal__c)) continue;
            Contact person = people.get(record.Participant__c);
            CollaborativeSponsorEndorsementRules.Context route=routes.get(record.Id);
            if(route==null||!route.valid){record.addError('Verify one Team Lead PI and a Sponsor at a current Research Team institution before inviting.');continue;}
            if(route.direct){
                if(!directTemplateReady||String.isBlank(baseUrl)||!baseUrl.startsWith('https://')){record.addError('Configure the active Collaborative Sponsor Endorsement HTML template with {{InvitationLink_HTML}} and HTTPS portal URL.');continue;}
                if(person==null||String.isBlank(person.Email)){record.addError('The selected Sponsor Contact needs an email address.');continue;}
                directRequests.put(record.Id,record.Re_Notify_Count__c==null?0:record.Re_Notify_Count__c);continue;
            }
            if (!validConfiguration) { record.addError('Configure the active MCG Sponsor template and HTTPS React_Site_Link before notifying.'); continue; }
            if (person == null || String.isBlank(person.Email)) { record.addError('The selected Sponsor Contact needs an email address.'); continue; }
            String link;
            if (String.isBlank(person.Firebase_UID__c)) {
                String url = baseUrl + 'host-verify-email';
                link = url + (url.contains('?') ? '&' : '?') + 'contactId=' + person.Id + '&type=Host&Email=' + EncodingUtil.urlEncode(person.Email, 'UTF-8');
            } else {
                // Preserve the existing ECF Host login payload until the actual
                // recipient workflow is verified. Payloads do not grant access.
                String payload = EncodingUtil.urlEncode(EncodingUtil.base64Encode(Blob.valueOf(JSON.serialize(
                    new Map<String, Object>{'contactId' => person.Id, 'type' => 'Host', 'email' => person.Email}
                ))), 'UTF-8');
                String url = baseUrl + 'login';
                link = url + (url.contains('?') ? '&' : '?') + 'data=' + payload;
            }
            ids.add(record.Id);
            links.put(record.Id, link);
        }
        if(!directRequests.isEmpty())System.enqueueJob(new CollaborativeSponsorEndorsementJob(directRequests));
        if (!ids.isEmpty()) System.enqueueJob(new EmailNotificationQueueable('PROPOSAL_PARTICIPANT_HOST', ids, links, TEMPLATE));
    }
}