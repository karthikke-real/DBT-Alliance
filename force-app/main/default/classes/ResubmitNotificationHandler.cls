public with sharing class ResubmitNotificationHandler {
    // Set by InterviewDocumentsController.notifyApplicant: that action sends ONE combined notification
    // + email for all the documents it re-submits, so the per-row notification below must not also fire.
    public static Boolean bypass = false;

    private static final String RESUBMIT_STATUS = 'Re-Submit';
    private static final String APA_FIELD = 'Applicant_Proposal_Association__c';
    private static final String TITLE_FIELD = 'Title__c';
    private static final String TITLE_FIELD_OTHER_GRANT = 'Ongoing_Project_Title__c';

    public static void createNotifications( List<SObject> newRecords,
        Map<Id, SObject> oldMap,
        String statusField,
        String entityLabel
    ) {
        if (bypass) {
            return;
        }

        List<SObject> changedRecords = new List<SObject>();
        Set<Id> apaIds = new Set<Id>();
        Map<Id, String> titleByRecordId = new Map<Id, String>();
        for (SObject rec : newRecords) {
            SObject oldRec = oldMap != null ? oldMap.get(rec.Id) : null;
            Id apaId = (Id) rec.get(APA_FIELD);

            if ((String) rec.get(statusField) == RESUBMIT_STATUS && (oldRec == null || (String) oldRec.get(statusField) != RESUBMIT_STATUS) && apaId != null) {
                changedRecords.add(rec);
                apaIds.add(apaId);
                String titleField = entityLabel == 'other grant' ? TITLE_FIELD_OTHER_GRANT : TITLE_FIELD;
                titleByRecordId.put(rec.Id, (String) rec.get(titleField));
            }
        }

        if (changedRecords.isEmpty()) {
            return;
        }

        Map<Id, Applicant_Proposal_Association__c> apaById = new Map<Id, Applicant_Proposal_Association__c>(
            [
                SELECT Id, Contact__c, Proposal__r.Proposal_Id__c
                FROM Applicant_Proposal_Association__c
                WHERE Id IN :apaIds
            ]
        );

        List<Notification__c> notificationsToInsert = new List<Notification__c>();

        for (SObject rec : changedRecords) {
            Applicant_Proposal_Association__c apa = apaById.get((Id) rec.get(APA_FIELD));
            if (apa == null || apa.Contact__c == null) {
                continue;
            }

            String proposalId = apa.Proposal__r != null ? apa.Proposal__r.Proposal_Id__c : null;
            String recTitle = titleByRecordId.get(rec.Id);

            Notification__c notif = new Notification__c();
            notif.Contact__c = apa.Contact__c;
            notif.Title__c = 'Re-Submit Requested: ' + entityLabel;
            notif.Description__c =
                'Your ' + entityLabel + (String.isNotBlank(recTitle) ? ' "' + recTitle + '"' : '') + ' details' +
                (String.isNotBlank(proposalId) ? ' for proposal ' + proposalId : '') +
                ' require changes. Please review and re-submit.';
            notif.Expiry_Date__c = Date.today().addDays(10);
            notificationsToInsert.add(notif);
        }

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }
    }
}