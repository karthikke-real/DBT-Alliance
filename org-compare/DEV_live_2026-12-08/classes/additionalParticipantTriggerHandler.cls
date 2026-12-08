public class additionalParticipantTriggerHandler {

    private static final String REFEREE_REACT_APP_URL;
    static {
        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String reactBaseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c)) ? reactSiteLink.URL_Value__c : '';

        if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
            reactBaseUrl += '/';
        }
        REFEREE_REACT_APP_URL = reactBaseUrl;
    }
    public static void sendInvitationEmails(List<Additional_Partcipant__c> newRecords) {
        sendInvitationEmails(newRecords, null);
    }
    public static void sendInvitationContactEmails(List<Additional_Partcipant__c> newRecords) {
        sendInvitationContactEmails(newRecords, null);
    }

     /* commented bcz(Not to trigger email for adding referee for full)*/
    /*public static void sendFullInvitationEmails(List<Additional_Partcipant__c> newRecords) {
        sendFullInvitationEmails(newRecords, null);
    }*/

    // ---- Helpers ----
    private static Boolean isRefereeOrMentor(Additional_Partcipant__c ap) {
        return (ap.Roles__c == 'Referee' || ap.Roles__c == 'Mentor' || ap.Roles__c == 'Collaborator' || ap.Roles__c == 'Institutional Steering Committee') && ap.Proposal__c != null;
    }

    // true when Re_Notify_Count__c went up on this update (null treated as 0)
    private static Boolean isReNotified(Additional_Partcipant__c ap, Map<Id, Additional_Partcipant__c> oldMap) {
        if (oldMap == null) {
            return false;
        }
        Additional_Partcipant__c oldAp = oldMap.get(ap.Id);
        if (oldAp == null) {
            return false;
        }
        Decimal newCount = ap.Re_Notify_Count__c == null ? 0 : ap.Re_Notify_Count__c;
        Decimal oldCount = oldAp.Re_Notify_Count__c == null ? 0 : oldAp.Re_Notify_Count__c;
        return newCount > oldCount;
    }

    // ---- Notify_through_Email__c: Refferre_Invitation ----
    // Send when: flag is true AND (insert OR flag just flipped to true OR Re_Notify_Count__c increased)
    public static void sendInvitationEmails(List<Additional_Partcipant__c> newRecords, Map<Id, Additional_Partcipant__c> oldMap) {
        newRecords = MCGCollaboratorNotificationHandler.excludingManagedCollaborators(newRecords);
			if (newRecords.isEmpty()) return;
        
        List<Id> additionalParticipantIds = new List<Id>();
        Map<Id, String> invitationLinks = new Map<Id, String>();
        List<Additional_Partcipant__c> toSend = new List<Additional_Partcipant__c>();

        for (Additional_Partcipant__c ap : newRecords) {
            if (String.isBlank(ap.Email__c)) {
                continue;
            }
            if (!isRefereeOrMentor(ap) || ap.Notify_through_Email__c != true) {
                continue;
            }

            Boolean shouldSend = true; // insert case
            if (oldMap != null) {
                Additional_Partcipant__c oldAp = oldMap.get(ap.Id);
                Boolean flipped   = oldAp == null || oldAp.Notify_through_Email__c != true;
                Boolean reNotify  = isReNotified(ap, oldMap);
                shouldSend = flipped || reNotify;
            }

            if (shouldSend) {
                toSend.add(ap);
            }
        }

        if (!toSend.isEmpty()) {
            Set<Id> proposalIds = new Set<Id>();
            for (Additional_Partcipant__c ap : toSend) {
                proposalIds.add(ap.Proposal__c);
            }
            Map<Id, Proposal__c> proposalMap = new Map<Id, Proposal__c>([
                SELECT Id, Project_Title__c, Proposed_Research_highlighting_Elements__c
                FROM Proposal__c
                WHERE Id IN :proposalIds
            ]);
            // Coordinator contact name per proposal (APA.Is_Coordinator__c)
            Map<Id, String> coordinatorNames = new Map<Id, String>();
            for (Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c, Contact__r.Name
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds AND Is_Coordinator__c = true
                ORDER BY CreatedDate ASC
            ]) {
                if (apa.Contact__r != null && !coordinatorNames.containsKey(apa.Proposal__c)) {
                    coordinatorNames.put(apa.Proposal__c, apa.Contact__r.Name);
                }
            }
            for (Additional_Partcipant__c ap : toSend) {
                additionalParticipantIds.add(ap.Id);
                invitationLinks.put(ap.Id, buildInvitationLink(ap, proposalMap.get(ap.Proposal__c), coordinatorNames.get(ap.Proposal__c)));
            }
        }

        if (!additionalParticipantIds.isEmpty()) {
            System.enqueueJob(
                new EmailNotificationQueueable(
                    'REFEREE',
                    additionalParticipantIds,
                    invitationLinks,
                    'Refferre_Invitation'
                )
            );
        }
    }

    // ---- Referee_Added_For_Full__c: Refferre_Invitation_for_Full ----
    // Send when: flag is true AND (insert OR flag just flipped to true OR Re_Notify_Count__c increased)

   /* commented bcz(Not to trigger email for adding referee for full)*/
    /*public static void sendFullInvitationEmails(List<Additional_Partcipant__c> newRecords, Map<Id, Additional_Partcipant__c> oldMap) {
        List<Id> additionalParticipantIds = new List<Id>();
        Map<Id, String> invitationLinks = new Map<Id, String>();

        for (Additional_Partcipant__c ap : newRecords) {
            if (String.isBlank(ap.Email__c)) {
                continue;
            }
            if (!isRefereeOrMentor(ap) || ap.Referee_Added_For_Full__c != true) {
                continue;
            }

            Boolean shouldSend = true; // insert case
            if (oldMap != null) {
                Additional_Partcipant__c oldAp = oldMap.get(ap.Id);
                Boolean flipped   = oldAp == null || oldAp.Referee_Added_For_Full__c != true;
                Boolean reNotify  = isReNotified(ap, oldMap);
                shouldSend = flipped || reNotify;
            }

            if (shouldSend) {
                additionalParticipantIds.add(ap.Id);
                invitationLinks.put(ap.Id, buildFullInvitationLink(ap));
            }
        }

        if (!additionalParticipantIds.isEmpty()) {
            System.enqueueJob(
                new EmailNotificationQueueable(
                    'REFEREE',
                    additionalParticipantIds,
                    invitationLinks,
                    'Refferre_Invitation_for_Full'
                )
            );
        }
    }*/

    // ---- DocumentUploaded__c: RefereeContactEmail (unchanged behaviour, braces fixed) ----
    public static void sendInvitationContactEmails(List<Additional_Partcipant__c> newRecords, Map<Id, Additional_Partcipant__c> oldMap) {
        newRecords = MCGCollaboratorNotificationHandler.excludingManagedCollaborators(newRecords);
			if (newRecords.isEmpty()) return;
        
        List<Id> additionalParticipantIdsForContactEmail = new List<Id>();

        for (Additional_Partcipant__c ap : newRecords) {
            if (String.isBlank(ap.Email__c)) {
                continue;
            }
            if (isRefereeOrMentor(ap) && ap.DocumentUploaded__c != false) {
                if (oldMap != null) {
                    Additional_Partcipant__c oldAp = oldMap.get(ap.Id);
                    Boolean wasTrue = oldAp != null && oldAp.DocumentUploaded__c == true;
                    if (wasTrue) {
                        continue;
                    }
                }
                additionalParticipantIdsForContactEmail.add(ap.Id);
            }
        }

        if (!additionalParticipantIdsForContactEmail.isEmpty()) {
            System.enqueueJob(
                new EmailNotificationQueueable(
                    'CONREFEREE',
                    additionalParticipantIdsForContactEmail,
                    null,
                    'RefereeContactEmail'
                )
            );
        }
    }

    // ---- Used by Refferre_Invitation ----
    private static String buildInvitationLink(Additional_Partcipant__c ap, Proposal__c proposal, String applicantName) {
        Map<String, Object> payload = new Map<String, Object>{
            'additionalParticipantId' => ap.Id,
            'role' => ap.Roles__c,
            'firstName' => ap.First_Name__c,
            'lastName' => ap.Last_Name__c,
            'title' => ap.Title__c,
            'proposalId' => ap.Proposal_Id__c,
            'email'=>ap.Email__c,
            'scheme' => ap.Scheme_Name__c,
            'applicantName' => String.isBlank(applicantName) ? '' : applicantName,
            'projectTitle' => (proposal == null || proposal.Project_Title__c == null) ? '' : proposal.Project_Title__c
            // Abstract commented out for now (long text can make the link too long):
            // ,'abstract' => (proposal == null || proposal.Proposed_Research_highlighting_Elements__c == null) ? '' : proposal.Proposed_Research_highlighting_Elements__c
        };
        String jsonPayload = JSON.serialize(payload);
        String base64Payload = EncodingUtil.base64Encode(Blob.valueOf(jsonPayload));
        String urlSafePayload = EncodingUtil.urlEncode(base64Payload, 'UTF-8');
        String rolePath;

        if (ap.Roles__c == 'Referee') {
            rolePath = 'refree';
        } else if (ap.Roles__c == 'Mentor') {
            rolePath = 'mentor';
        } else if (ap.Roles__c == 'Collaborator') {
            rolePath = 'collaborator';//need to add page
        } else if (ap.Roles__c == 'Institutional Steering Committee') {
            rolePath = 'steering-committee-doc';
        } else {
            return null;
        }

        return REFEREE_REACT_APP_URL + rolePath + '?data=' + urlSafePayload;
    }

    // ---- Used by Refferre_Invitation_for_Full: same payload plus Referee_Added_For_Full__c ----
    private static String buildFullInvitationLink(Additional_Partcipant__c ap) {
        Map<String, Object> payload = new Map<String, Object>{
            'additionalParticipantId' => ap.Id,
            'role' => ap.Roles__c,
            'firstName' => ap.First_Name__c,
            'lastName' => ap.Last_Name__c,
            'title' => ap.Title__c,
            'proposalId' => ap.Proposal_Id__c,
            'email'=>ap.Email__c,
            'refereeAddedForFull' => ap.Referee_Added_For_Full__c
        };
        String jsonPayload = JSON.serialize(payload);
        String base64Payload = EncodingUtil.base64Encode(Blob.valueOf(jsonPayload));
        String urlSafePayload = EncodingUtil.urlEncode(base64Payload, 'UTF-8');
         String rolePath;

        if (ap.Roles__c == 'Referee') {
            rolePath = 'refree';
        } else if (ap.Roles__c == 'Mentor') {
            rolePath = 'mentor';
        } else if (ap.Roles__c == 'Collaborator') {
            rolePath = 'mentor';//need to add page
        } else if (ap.Roles__c == 'Institutional Steering Committee') {
            rolePath = 'steering-committee-doc';
        } else {
            return null;
        }
        return REFEREE_REACT_APP_URL + rolePath + '?data=' + urlSafePayload;
    }
}