/**
 * Committee interview ratings: when a committee member's Proposal_Committee__c.Committee_Interview_Rating_Submitted__c
 * becomes true, check the proposal's committee members that have Conflict_Status__c = 'No Conflict'. When every one of
 * them has submitted the rating (members with a conflict, or no conflict answer yet, are not waited for) the proposal's
 * All_Committee_Rating_Submitted__c is set to true.
 *
 * The moment that flag flips to true, the proposal's Primary GT member gets a Task and a Salesforce (bell)
 * notification that opens the Proposal. Primary GT = the user behind the Grants_Team_Response__c of the proposal with
 * Primary_GT__c = true; when none is marked, the first assigned Grants Team member is used (one recipient).
 *
 * The flag is only ever set here (never cleared), so the Task / notification happen once per proposal. An open Task
 * with the same subject for the same user and proposal is not duplicated. Runs without sharing because the rating is
 * submitted from the committee portal. Failures are logged and never block the rating from being saved.
 */
public without sharing class CommitteeRatingsCompletedHandler {

    private static final String NO_CONFLICT = 'No Conflict';
    private static final String NOTIFICATION_TYPE = 'Committee_Ratings_Submitted_Alert';
    private static final Integer TASK_DUE_DAYS = 2;
    // Apex allows a limited number of CustomNotification.send calls per transaction.
    private static final Integer MAX_SENDS_PER_TRANSACTION = 10;

    @TestVisible private static Integer sentCount = 0;

    public static void onRatingSubmitted(List<Proposal_Committee__c> newRecords, Map<Id, Proposal_Committee__c> oldMap) {
        if (newRecords == null || oldMap == null) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal_Committee__c pc : newRecords) {
            Proposal_Committee__c old = oldMap.get(pc.Id);
            if (old != null && pc.Proposal__c != null
                && pc.Committee_Interview_Rating_Submitted__c == true && old.Committee_Interview_Rating_Submitted__c != true) {
                proposalIds.add(pc.Proposal__c);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }
        try {
            Set<Id> completed = markCompleted(proposalIds);
            if (!completed.isEmpty()) {
                alertPrimaryGt(completed);
            }
        } catch (Exception e) {
            System.debug('Committee ratings completed check failed: ' + e.getMessage());
        }
    }

    /** Sets All_Committee_Rating_Submitted__c on the proposals whose No Conflict members have all rated; returns those newly set. */
    private static Set<Id> markCompleted(Set<Id> proposalIds) {
        Map<Id, Integer> noConflictCount = new Map<Id, Integer>();
        Set<Id> hasPending = new Set<Id>();
        for (Proposal_Committee__c pc : [
            SELECT Proposal__c, Committee_Interview_Rating_Submitted__c
            FROM Proposal_Committee__c
            WHERE Proposal__c IN :proposalIds AND Conflict_Status__c = :NO_CONFLICT
        ]) {
            noConflictCount.put(pc.Proposal__c, (noConflictCount.containsKey(pc.Proposal__c) ? noConflictCount.get(pc.Proposal__c) : 0) + 1);
            if (pc.Committee_Interview_Rating_Submitted__c != true) {
                hasPending.add(pc.Proposal__c);
            }
        }
        List<Proposal__c> toUpdate = new List<Proposal__c>();
        Set<Id> completed = new Set<Id>();
        for (Proposal__c proposal : [
            SELECT Id FROM Proposal__c WHERE Id IN :noConflictCount.keySet() AND All_Committee_Rating_Submitted__c != true
        ]) {
            if (!hasPending.contains(proposal.Id)) {
                toUpdate.add(new Proposal__c(Id = proposal.Id, All_Committee_Rating_Submitted__c = true));
                completed.add(proposal.Id);
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
        return completed;
    }

    private static void alertPrimaryGt(Set<Id> proposalIds) {
        Map<Id, Set<Id>> recipientsByProposal = primaryGtUsers(proposalIds);
        if (recipientsByProposal.isEmpty()) {
            return;
        }
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id IN :recipientsByProposal.keySet()
        ]);

        List<Task> tasks = new List<Task>();
        for (Id proposalId : recipientsByProposal.keySet()) {
            String proposalNo = proposalNumber(proposals.get(proposalId));
            for (Id userId : recipientsByProposal.get(proposalId)) {
                tasks.add(new Task(
                    OwnerId = userId,
                    WhatId = proposalId,
                    Subject = 'Committee interview ratings submitted - ' + proposalNo,
                    Description = 'All committee members without a conflict have submitted their interview rating for proposal '
                        + proposalNo + '. Please review the ratings.',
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
            notification.setTitle('Committee interview ratings submitted');
            notification.setBody('All committee members without a conflict have submitted their interview rating for proposal '
                + proposalNumber(proposals.get(proposalId)) + '.');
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