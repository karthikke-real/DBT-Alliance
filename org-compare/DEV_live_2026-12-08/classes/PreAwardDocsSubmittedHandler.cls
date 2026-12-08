/**
 * Pre-Award documents: when the applicant submits the Pre-Award documents (Proposal__c.Pre_Award_Docs_Verification_Status__c
 * changes to 'Submitted'), the proposal's Primary GT member gets a Task and a Salesforce (bell) notification that
 * opens the Proposal, asking them to verify the documents.
 *
 * Primary GT = the user behind the Grants_Team_Response__c of the proposal that has Primary_GT__c = true. When the
 * proposal has no Primary GT, the first assigned Grants Team member is used instead (one recipient).
 * An open Task with the same subject for the same user and proposal is not duplicated. Failures are logged and
 * never block the save of the Proposal.
 */
public with sharing class PreAwardDocsSubmittedHandler {

    private static final String NOTIFICATION_TYPE = 'Pre_Award_Docs_Submitted_Alert';
    private static final Integer TASK_DUE_DAYS = 2;
    // Apex allows a limited number of CustomNotification.send calls per transaction.
    private static final Integer MAX_SENDS_PER_TRANSACTION = 10;

    @TestVisible private static Integer sentCount = 0;

    public static void onSubmitted(List<Proposal__c> newRecords, Map<Id, Proposal__c> oldMap) {
        if (newRecords == null || oldMap == null) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c proposal : newRecords) {
            Proposal__c old = oldMap.get(proposal.Id);
            if (old != null && proposal.Pre_Award_Docs_Verification_Status__c == 'Submitted'
                && old.Pre_Award_Docs_Verification_Status__c != 'Submitted') {
                proposalIds.add(proposal.Id);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }
        try {
            notifyGrantsTeam(proposalIds);
        } catch (Exception e) {
            System.debug('Pre-Award documents submitted alert failed: ' + e.getMessage());
        }
    }

    private static void notifyGrantsTeam(Set<Id> proposalIds) {
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id IN :proposalIds
        ]);
        Map<Id, Set<Id>> recipientsByProposal = primaryGtUsers(proposalIds);
        if (recipientsByProposal.isEmpty()) {
            return;
        }

        List<Task> tasks = new List<Task>();
        for (Id proposalId : recipientsByProposal.keySet()) {
            String proposalNo = proposalNumber(proposals.get(proposalId));
            for (Id userId : recipientsByProposal.get(proposalId)) {
                tasks.add(new Task(
                    OwnerId = userId,
                    WhatId = proposalId,
                    Subject = 'Pre-Award documents submitted - ' + proposalNo,
                    Description = 'The applicant of proposal ' + proposalNo + ' has submitted the Pre-Award documents. '
                        + 'Please verify the documents.',
                    ActivityDate = Date.today().addDays(TASK_DUE_DAYS),
                    Status = 'Not Started',
                    Priority = 'Normal'
                ));
            }
        }
        FinanceTaskHelper.insertIfNotOpen(tasks);

        List<CustomNotificationType> types = [
            SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIFICATION_TYPE LIMIT 1
        ];
        if (types.isEmpty()) {
            System.debug('Notification type not configured: ' + NOTIFICATION_TYPE);
            return;
        }
        for (Id proposalId : recipientsByProposal.keySet()) {
            if (sentCount >= MAX_SENDS_PER_TRANSACTION) {
                return;
            }
            Set<String> userIds = new Set<String>();
            for (Id userId : recipientsByProposal.get(proposalId)) {
                userIds.add(userId);
            }
            Messaging.CustomNotification notification = new Messaging.CustomNotification();
            notification.setTitle('Pre-Award documents submitted');
            notification.setBody('The applicant has submitted the Pre-Award documents for proposal '
                + proposalNumber(proposals.get(proposalId)) + '. Please verify them.');
            notification.setNotificationTypeId(types[0].Id);
            notification.setTargetId(proposalId); // opens the Proposal record page
            notification.send(userIds);
            sentCount++;
        }
    }

    /** Primary GT user(s) per proposal; a proposal without a Primary GT falls back to its first Grants Team member. */
    private static Map<Id, Set<Id>> primaryGtUsers(Set<Id> proposalIds) {
        Map<Id, Set<Id>> primary = new Map<Id, Set<Id>>();
        Map<Id, Id> firstMember = new Map<Id, Id>();
        for (Grants_Team_Response__c response : [
            SELECT Proposal__c, Primary_GT__c, Grants_Team_Members__r.User__c
            FROM Grants_Team_Response__c
            WHERE Proposal__c IN :proposalIds AND Grants_Team_Members__r.User__c != null
            ORDER BY CreatedDate ASC, Id ASC
        ]) {
            Id userId = response.Grants_Team_Members__r.User__c;
            if (response.Primary_GT__c == true) {
                if (!primary.containsKey(response.Proposal__c)) {
                    primary.put(response.Proposal__c, new Set<Id>());
                }
                primary.get(response.Proposal__c).add(userId);
            } else if (!firstMember.containsKey(response.Proposal__c)) {
                firstMember.put(response.Proposal__c, userId);
            }
        }
        for (Id proposalId : firstMember.keySet()) {
            if (!primary.containsKey(proposalId)) {
                primary.put(proposalId, new Set<Id>{ firstMember.get(proposalId) });
            }
        }
        return primary;
    }

    private static String proposalNumber(Proposal__c proposal) {
        return proposal != null && String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : 'the proposal';
    }
}