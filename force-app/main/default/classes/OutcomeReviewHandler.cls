/*
 * Outcome Review trigger hooks.
 *
 * 1. initiateReviewerMappings (Proposal after update): when Proposal__c.Outcome_Review_Status__c
 *    changes to 'Initiate', every Reviewer_Mapping__c of that proposal with
 *    Grant_Member_Status__c = 'Approved' gets Outcome_Review_Status__c = 'Initiate'.
 *    PENDING DECISION: no stage / reviewer-type filter yet - every Approved mapping qualifies,
 *    whatever stage it came from. Add the filter in mappingQualifies() once decided.
 *
 * 2. onMappingInitiated (Reviewer_Mapping__c after update): when the mapping's
 *    Outcome_Review_Status__c changes to 'Initiate', creates the reviewer's in-app notification
 *    and queues the reviewer email.
 */
public without sharing class OutcomeReviewHandler {

    public static final String STATUS_INITIATE = 'Initiate';

    private static Boolean mappingQualifies(Reviewer_Mapping__c mapping) {
        return mapping.Grant_Member_Status__c == 'Approved';
    }

    public static void initiateReviewerMappings(List<Proposal__c> newList, Map<Id, Proposal__c> oldMap) {
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c proposal : newList) {
            Proposal__c oldRec = oldMap == null ? null : oldMap.get(proposal.Id);
            if (proposal.Outcome_Review_Status__c == STATUS_INITIATE
                && (oldRec == null || oldRec.Outcome_Review_Status__c != STATUS_INITIATE)) {
                proposalIds.add(proposal.Id);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        List<Reviewer_Mapping__c> toUpdate = new List<Reviewer_Mapping__c>();
        for (Reviewer_Mapping__c mapping : [
            SELECT Id, Grant_Member_Status__c
            FROM Reviewer_Mapping__c
            WHERE Proposal__c IN :proposalIds
            AND Outcome_Review_Status__c != :STATUS_INITIATE
            AND Outcome_Review_Status__c != 'Reviewed'
        ]) {
            if (mappingQualifies(mapping)) {
                toUpdate.add(new Reviewer_Mapping__c(Id = mapping.Id, Outcome_Review_Status__c = STATUS_INITIATE));
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    private static final String STATUS_REVIEWED = 'Reviewed';
    private static final String NOTIFICATION_TYPE = 'Outcome_Review_Submitted';
    // Messaging.CustomNotification.send is limited per transaction.
    private static final Integer MAX_NOTIFICATIONS_PER_TRANSACTION = 10;

    /*
     * 3. onMappingReviewed (Reviewer_Mapping__c after update): when a reviewer's Outcome_Review_Status__c
     *    changes to 'Reviewed', every Grants Team Member assigned to that proposal (the users behind the
     *    proposal's Grants_Team_Response__c records) gets a Task related to the Proposal and a Salesforce
     *    (bell) notification that opens the Proposal. Failures are logged, never block the reviewer's submit.
     */
    public static void onMappingReviewed(List<Reviewer_Mapping__c> newList, Map<Id, Reviewer_Mapping__c> oldMap) {
        Set<Id> reviewedIds = new Set<Id>();
        for (Reviewer_Mapping__c mapping : newList) {
            Reviewer_Mapping__c oldRec = oldMap == null ? null : oldMap.get(mapping.Id);
            if (mapping.Outcome_Review_Status__c == STATUS_REVIEWED
                && (oldRec == null || oldRec.Outcome_Review_Status__c != STATUS_REVIEWED)) {
                reviewedIds.add(mapping.Id);
            }
        }
        if (reviewedIds.isEmpty()) {
            return;
        }

        try {
            List<Reviewer_Mapping__c> reviewed = [
                SELECT Id, Proposal__c, Proposal__r.Proposal_Id__c, Reviewer__r.First_Name__c, Reviewer__r.Last_Name__c,
                       Outcome_Review_Recommendation__c
                FROM Reviewer_Mapping__c
                WHERE Id IN :reviewedIds AND Proposal__c != null
            ];
            Set<Id> proposalIds = new Set<Id>();
            for (Reviewer_Mapping__c mapping : reviewed) {
                proposalIds.add(mapping.Proposal__c);
            }

            Map<Id, Set<Id>> userIdsByProposal = new Map<Id, Set<Id>>();
            for (Grants_Team_Response__c response : [
                SELECT Proposal__c, Grants_Team_Members__r.User__c
                FROM Grants_Team_Response__c
                WHERE Proposal__c IN :proposalIds AND Grants_Team_Members__r.User__c != null
            ]) {
                if (!userIdsByProposal.containsKey(response.Proposal__c)) {
                    userIdsByProposal.put(response.Proposal__c, new Set<Id>());
                }
                userIdsByProposal.get(response.Proposal__c).add(response.Grants_Team_Members__r.User__c);
            }
            if (userIdsByProposal.isEmpty()) {
                return;
            }

            List<Task> tasks = new List<Task>();
            for (Reviewer_Mapping__c mapping : reviewed) {
                Set<Id> userIds = userIdsByProposal.get(mapping.Proposal__c);
                if (userIds == null) {
                    continue;
                }
                for (Id userId : userIds) {
                    tasks.add(new Task(
                        OwnerId = userId,
                        WhatId = mapping.Proposal__c,
                        Subject = 'Outcome review submitted - ' + nz(mapping.Proposal__r.Proposal_Id__c),
                        Description = reviewerName(mapping) + ' has submitted the outcome review for proposal '
                            + nz(mapping.Proposal__r.Proposal_Id__c)
                            + (String.isBlank(mapping.Outcome_Review_Recommendation__c)
                                ? '.' : '. Recommendation: ' + mapping.Outcome_Review_Recommendation__c + '.'),
                        Status = 'Not Started',
                        Priority = 'Normal'
                    ));
                }
            }
            if (!tasks.isEmpty()) {
                insert tasks;
            }

            sendReviewedNotifications(reviewed, userIdsByProposal);
        } catch (Exception e) {
            System.debug('Outcome review submitted task/notification failed: ' + e.getMessage());
        }
    }

    private static void sendReviewedNotifications(List<Reviewer_Mapping__c> reviewed, Map<Id, Set<Id>> userIdsByProposal) {
        List<CustomNotificationType> types = [
            SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIFICATION_TYPE LIMIT 1
        ];
        if (types.isEmpty()) {
            System.debug('Notification type not configured: ' + NOTIFICATION_TYPE);
            return;
        }

        Integer sent = 0;
        for (Reviewer_Mapping__c mapping : reviewed) {
            Set<Id> userIds = userIdsByProposal.get(mapping.Proposal__c);
            if (userIds == null || userIds.isEmpty()) {
                continue;
            }
            if (sent >= MAX_NOTIFICATIONS_PER_TRANSACTION) {
                System.debug('Outcome review notification limit reached; skipped mapping ' + mapping.Id);
                continue;
            }
            Messaging.CustomNotification notification = new Messaging.CustomNotification();
            notification.setNotificationTypeId(types[0].Id);
            notification.setTitle('Outcome Review Submitted');
            notification.setBody(reviewerName(mapping) + ' has submitted the outcome review for proposal '
                + nz(mapping.Proposal__r.Proposal_Id__c) + '.');
            notification.setTargetId(mapping.Proposal__c); // opens the Proposal record page
            notification.send(toStrings(userIds));
            sent++;
        }
    }

    private static Set<String> toStrings(Set<Id> ids) {
        Set<String> result = new Set<String>();
        for (Id value : ids) {
            result.add(String.valueOf(value));
        }
        return result;
    }

    private static String reviewerName(Reviewer_Mapping__c mapping) {
        String name = ((mapping.Reviewer__r == null ? '' : nz(mapping.Reviewer__r.First_Name__c)) + ' '
            + (mapping.Reviewer__r == null ? '' : nz(mapping.Reviewer__r.Last_Name__c))).trim();
        return String.isBlank(name) ? 'A reviewer' : name;
    }

    private static String nz(String value) {
        return value == null ? '' : value;
    }

    public static void onMappingInitiated(List<Reviewer_Mapping__c> newList, Map<Id, Reviewer_Mapping__c> oldMap) {
        List<Reviewer_Mapping__c> initiated = new List<Reviewer_Mapping__c>();
        for (Reviewer_Mapping__c mapping : newList) {
            Reviewer_Mapping__c oldRec = oldMap == null ? null : oldMap.get(mapping.Id);
            if (mapping.Outcome_Review_Status__c == STATUS_INITIATE
                && (oldRec == null || oldRec.Outcome_Review_Status__c != STATUS_INITIATE)) {
                initiated.add(mapping);
            }
        }
        if (initiated.isEmpty()) {
            return;
        }

        List<Notification__c> notifications = new List<Notification__c>();
        List<Id> mappingIds = new List<Id>();
        for (Reviewer_Mapping__c mapping : initiated) {
            mappingIds.add(mapping.Id);
            notifications.add(new Notification__c(
                Reviewer__c = mapping.Reviewer__c,
                Reviewer_Mapping__c = mapping.Id,
                Title__c = 'Outcome Review Assigned.',
                Description__c = 'The outcomes of proposal ' + (mapping.Proposal_Id__c == null ? '' : mapping.Proposal_Id__c) + ' are ready for your review.',
                Expiry_Date__c = Date.today().addDays(50)
            ));
        }
        insert notifications;
        System.enqueueJob(new OutcomeReviewEmailQueueable(OutcomeReviewEmailQueueable.JOB_REVIEWER, mappingIds));
    }
}