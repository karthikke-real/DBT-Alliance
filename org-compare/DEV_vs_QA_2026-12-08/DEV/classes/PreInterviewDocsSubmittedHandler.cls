/**
 * Pre-Interview documents: when the LAST applicant of a proposal submits their Pre-Interview documentation
 * (Applicant_Proposal_Association__c.Pre_Interview_Documentation_Submitted__c flips to true and no other APA of the
 * proposal is still unsubmitted), the proposal's Primary GT member gets a Task and a Salesforce (bell) notification
 * that opens the Proposal.
 *
 * Primary GT = the user behind the Grants_Team_Response__c of the proposal that has Primary_GT__c = true. When the
 * proposal has no Primary GT, the first assigned Grants Team member is used instead (one recipient).
 * An open Task with the same subject for the same user and proposal is not duplicated. Failures are logged and
 * never block the save of the APA.
 */
public with sharing class PreInterviewDocsSubmittedHandler {

    private static final String NOTIFICATION_TYPE = 'Pre_Interview_Docs_Submitted_Alert';
    private static final Integer TASK_DUE_DAYS = 2;
    // Apex allows a limited number of CustomNotification.send calls per transaction.
    private static final Integer MAX_SENDS_PER_TRANSACTION = 10;

    @TestVisible private static Integer sentCount = 0;

    public static void onSubmitted(List<Applicant_Proposal_Association__c> newRecords, Map<Id, Applicant_Proposal_Association__c> oldMap) {
        if (newRecords == null || oldMap == null) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : newRecords) {
            Applicant_Proposal_Association__c old = oldMap.get(apa.Id);
            if (old != null && apa.Proposal__c != null
                && apa.Pre_Interview_Documentation_Submitted__c == true && old.Pre_Interview_Documentation_Submitted__c != true) {
                proposalIds.add(apa.Proposal__c);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }
        try {
            notifyCompleted(proposalIds);
        } catch (Exception e) {
            System.debug('Pre-Interview documents submitted alert failed: ' + e.getMessage());
        }
    }

    private static void notifyCompleted(Set<Id> proposalIds) {
        // keep only the proposals where every APA has now submitted
        Set<Id> pending = new Set<Id>();
        for (AggregateResult row : [
            SELECT Proposal__c proposalId
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds AND Pre_Interview_Documentation_Submitted__c != true
            GROUP BY Proposal__c
        ]) {
            pending.add((Id) row.get('proposalId'));
        }
        Set<Id> completed = new Set<Id>();
        for (Id proposalId : proposalIds) {
            if (!pending.contains(proposalId)) {
                completed.add(proposalId);
            }
        }
        if (completed.isEmpty()) {
            return;
        }

        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id IN :completed
        ]);
        Map<Id, Set<Id>> recipientsByProposal = primaryGtUsers(completed);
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
                    Subject = 'Pre-Interview documents submitted - ' + proposalNo,
                    Description = 'All applicants of proposal ' + proposalNo + ' have submitted their Pre-Interview documents. '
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
            notification.setTitle('Pre-Interview documents submitted');
            notification.setBody('All applicants of proposal ' + proposalNumber(proposals.get(proposalId))
                + ' have submitted their Pre-Interview documents. Please verify them.');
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