/**
 * Verify Docs follow-up: the Grants team asked the applicant to re-submit a document (status 'Re-Submit',
 * see InterviewDocumentsController.notifyApplicant); when the applicant hands it back in (the portal's Submit
 * sets 'Submitted/Uploaded'), the Grants Members of that proposal get a Salesforce (bell) notification that
 * opens the Proposal. Bell only - no email.
 *
 * Fires on the transition 'Re-Submit' -> 'Submitted/Uploaded' (no separate "Re-Submitted" status exists) for
 * User_Documents__c, Publications__c, Patents__c and Other_Grants__c. Host institution documents
 * (Account_Document__c) are NOT covered: they belong to the institution, not to one proposal, so the
 * proposal cannot be identified.
 *
 * One notification per re-submitted document. Messaging.CustomNotification.send is limited per transaction, so
 * when one transaction re-submits more documents than the remaining budget, they are summarised as ONE
 * notification per proposal instead. Recipients = the Grants Members assigned to THAT proposal, i.e. the
 * Grants_Team_Members__c.User__c behind each of the proposal's Grants_Team_Response__c records (not every
 * member of the Yearly Scheme). Failures are logged, never block the save.
 */
public with sharing class DocumentResubmittedHandler {

    private static final String RESUBMIT_STATUS = 'Re-Submit';
    private static final Set<String> SUBMITTED_STATUSES = new Set<String>{ 'Submitted/Uploaded', 'Submitted/uploaded', 'Submitted' };
    private static final String NOTIFICATION_TYPE = 'Document_Resubmitted_Alert';
    // Apex allows a limited number of CustomNotification.send calls per transaction.
    private static final Integer MAX_SENDS_PER_TRANSACTION = 10;

    @TestVisible private static Integer sentCount = 0;

    private class Resubmitted {
        Id apaId;
        String title;
        String typeLabel;
    }

    public static void notifyGrantsTeam(List<SObject> newRecords, Map<Id, SObject> oldMap, String objectName) {
        if (newRecords == null || newRecords.isEmpty() || oldMap == null) {
            return;
        }

        List<Resubmitted> resubmitted = new List<Resubmitted>();
        Set<Id> apaIds = new Set<Id>();
        for (SObject record : newRecords) {
            SObject oldRecord = oldMap.get(record.Id);
            if (oldRecord == null) {
                continue;
            }
            String statusField = statusField(objectName);
            String newStatus = (String) record.get(statusField);
            if ((String) oldRecord.get(statusField) != RESUBMIT_STATUS || newStatus == null || !SUBMITTED_STATUSES.contains(newStatus)) {
                continue;
            }
            Id apaId = (Id) record.get('Applicant_Proposal_Association__c');
            if (apaId == null) {
                continue;
            }
            Resubmitted item = new Resubmitted();
            item.apaId = apaId;
            item.title = title(record, objectName);
            item.typeLabel = typeLabel(record, objectName);
            resubmitted.add(item);
            apaIds.add(apaId);
        }
        if (resubmitted.isEmpty()) {
            return;
        }

        try {
            send(resubmitted, apaIds);
        } catch (Exception e) {
            System.debug('Document re-submitted notification failed: ' + e.getMessage());
        }
    }

    private static void send(List<Resubmitted> resubmitted, Set<Id> apaIds) {
        Map<Id, Applicant_Proposal_Association__c> apaById = new Map<Id, Applicant_Proposal_Association__c>([
            SELECT Id, Contact__r.Name, Proposal__c, Proposal__r.Proposal_Id__c
            FROM Applicant_Proposal_Association__c
            WHERE Id IN :apaIds AND Proposal__c != null
        ]);
        if (apaById.isEmpty()) {
            return;
        }

        Set<Id> proposalIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : apaById.values()) {
            proposalIds.add(apa.Proposal__c);
        }
        // The Grants Members of each proposal = the members its Grants_Team_Response__c records belong to.
        Map<Id, Set<String>> userIdsByProposal = new Map<Id, Set<String>>();
        for (Grants_Team_Response__c response : [
            SELECT Proposal__c, Grants_Team_Members__r.User__c
            FROM Grants_Team_Response__c
            WHERE Proposal__c IN :proposalIds AND Grants_Team_Members__r.User__c != null
        ]) {
            if (!userIdsByProposal.containsKey(response.Proposal__c)) {
                userIdsByProposal.put(response.Proposal__c, new Set<String>());
            }
            userIdsByProposal.get(response.Proposal__c).add(response.Grants_Team_Members__r.User__c);
        }
        if (userIdsByProposal.isEmpty()) {
            return;
        }

        List<CustomNotificationType> notificationTypes = [
            SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIFICATION_TYPE LIMIT 1
        ];
        if (notificationTypes.isEmpty()) {
            System.debug('Notification type not configured: ' + NOTIFICATION_TYPE);
            return;
        }
        Id notificationTypeId = notificationTypes[0].Id;

        Integer budget = MAX_SENDS_PER_TRANSACTION - sentCount;
        if (resubmitted.size() <= budget) {
            // one notification per document
            for (Resubmitted item : resubmitted) {
                Applicant_Proposal_Association__c apa = apaById.get(item.apaId);
                if (apa == null) {
                    continue;
                }
                notify(notificationTypeId, userIdsByProposal.get(apa.Proposal__c), apa,
                    applicantName(apa) + ' has re-submitted "' + item.title + '" (' + item.typeLabel + ') for proposal '
                        + apa.Proposal__r.Proposal_Id__c + '.');
            }
            return;
        }

        // too many for one transaction: one summary per proposal
        Map<Id, List<Resubmitted>> byApa = new Map<Id, List<Resubmitted>>();
        for (Resubmitted item : resubmitted) {
            if (!byApa.containsKey(item.apaId)) {
                byApa.put(item.apaId, new List<Resubmitted>());
            }
            byApa.get(item.apaId).add(item);
        }
        for (Id apaId : byApa.keySet()) {
            Applicant_Proposal_Association__c apa = apaById.get(apaId);
            if (apa == null) {
                continue;
            }
            List<Resubmitted> items = byApa.get(apaId);
            notify(notificationTypeId, userIdsByProposal.get(apa.Proposal__c), apa,
                applicantName(apa) + ' has re-submitted ' + items.size() + ' documents for proposal '
                    + apa.Proposal__r.Proposal_Id__c + ' (including "' + items[0].title + '").');
        }
    }

    private static void notify(Id notificationTypeId, Set<String> recipientIds, Applicant_Proposal_Association__c apa, String body) {
        if (recipientIds == null || recipientIds.isEmpty() || sentCount >= MAX_SENDS_PER_TRANSACTION) {
            return;
        }
        Messaging.CustomNotification notification = new Messaging.CustomNotification();
        notification.setTitle('Document Re-Submitted');
        notification.setBody(body.length() > 750 ? body.substring(0, 747) + '...' : body);
        notification.setNotificationTypeId(notificationTypeId);
        notification.setTargetId(apa.Proposal__c); // opens the Proposal record page
        notification.send(recipientIds);
        sentCount++;
    }

    private static String applicantName(Applicant_Proposal_Association__c apa) {
        return apa.Contact__r != null && String.isNotBlank(apa.Contact__r.Name) ? apa.Contact__r.Name : 'The applicant';
    }

    private static String statusField(String objectName) {
        // Patents and User_Documents keep the document status in Upload_Status__c.
        return (objectName == 'User_Documents__c' || objectName == 'Patents__c') ? 'Upload_Status__c' : 'Status__c';
    }

    private static String typeLabel(SObject record, String objectName) {
        if (objectName == 'Publications__c') {
            return 'Publication';
        }
        if (objectName == 'Patents__c') {
            return 'Patent';
        }
        if (objectName == 'Other_Grants__c') {
            String grantsType = (String) record.get('Grants_Type__c');
            return grantsType != null && grantsType.trim().toLowerCase() == 'previous dbt grants' ? 'DBT IA Grant' : 'Other Grant';
        }
        return 'Document';
    }

    private static String title(SObject record, String objectName) {
        String value;
        if (objectName == 'User_Documents__c') {
            value = (String) record.get('Documen_type__c');
            if (String.isBlank(value)) {
                value = (String) record.get('User_Document_Name__c');
            }
        } else if (objectName == 'Other_Grants__c') {
            Boolean previous = typeLabel(record, objectName) == 'DBT IA Grant';
            value = (String) record.get(previous ? 'Previous_Application_Project_Title__c' : 'Ongoing_Project_Title__c');
            if (previous && String.isBlank(value)) {
                value = (String) record.get('Previous_Scheme__c');
            }
        } else {
            value = (String) record.get('Title__c');
        }
        if (String.isBlank(value)) {
            return 'a document';
        }
        // some of these are rich text
        value = value.replaceAll('<[^>]+>', ' ').replace('&nbsp;', ' ').replaceAll('\\s+', ' ').trim();
        return value.length() > 120 ? value.substring(0, 117) + '...' : value;
    }
}