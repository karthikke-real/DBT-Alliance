/**
 * Finance hand-over when a Proposal is awarded: as soon as Proposal_Status__c changes to 'Award', the Finance Officer
 *  - gets ONE Task on the Proposal (due in FinanceTaskHelper.DUE_DAYS days),
 *  - gets a bell notification (custom notification type Finance_Officer_Notification) that opens the Proposal,
 *  - is emailed (SES template 'Finance_Officer_Proposal_Awarded', sent by EmailNotificationQueueable).
 * Finance Officer = the first active user of the 'Finance Officer' profile (FinanceTeamUsers).
 * Called from ProposalTrigger (after update). Each step is best effort and never blocks the save or the other steps.
 */
public with sharing class ProposalAwardFinanceHandler {

    private static final String AWARD = 'Award';
    private static final String NOTIFICATION_TYPE = 'Finance_Officer_Notification';
    // Apex allows a limited number of CustomNotification.send calls per transaction.
    private static final Integer MAX_NOTIFICATIONS = 10;

    public static void notifyFinanceOfficer(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        if (newProposals == null || oldMap == null) {
            return;
        }
        List<Proposal__c> awarded = new List<Proposal__c>();
        List<Id> awardedIds = new List<Id>();
        for (Proposal__c proposal : newProposals) {
            Proposal__c oldProposal = oldMap.get(proposal.Id);
            if (oldProposal != null && proposal.Proposal_Status__c == AWARD && oldProposal.Proposal_Status__c != AWARD) {
                awarded.add(proposal);
                awardedIds.add(proposal.Id);
            }
        }
        if (awarded.isEmpty()) {
            return;
        }

        try {
            createTasksAndNotify(awarded);
        } catch (Exception e) {
            System.debug('Finance Officer award Task / notification failed: ' + e.getMessage());
        }
        try {
            System.enqueueJob(new EmailNotificationQueueable('FINANCE_PROPOSAL_AWARD', awardedIds));
        } catch (Exception e) {
            System.debug('Finance Officer award email could not be queued: ' + e.getMessage());
        }
    }

    private static void createTasksAndNotify(List<Proposal__c> awarded) {
        User officer = FinanceTeamUsers.officer();
        if (officer == null) {
            System.debug('No active Finance Officer found for the award Task / notification.');
            return;
        }

        List<Task> tasks = new List<Task>();
        for (Proposal__c proposal : awarded) {
            tasks.add(new Task(
                OwnerId = officer.Id,
                WhatId = proposal.Id,
                Subject = 'Proposal awarded - review yearly installments',
                Description = 'Proposal ' + proposalNumber(proposal) + ' has been awarded. Review its yearly installments, '
                    + 'revise the amounts where required and submit them to the Finance Manager.',
                ActivityDate = Date.today().addDays(FinanceTaskHelper.DUE_DAYS),
                Status = 'Not Started',
                Priority = 'Normal'
            ));
        }
        FinanceTaskHelper.insertIfNotOpen(tasks);

        List<CustomNotificationType> types = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIFICATION_TYPE LIMIT 1];
        if (types.isEmpty()) {
            System.debug('Notification type not configured: ' + NOTIFICATION_TYPE);
            return;
        }
        Integer sent = 0;
        for (Proposal__c proposal : awarded) {
            if (sent >= MAX_NOTIFICATIONS) {
                return;
            }
            Messaging.CustomNotification notification = new Messaging.CustomNotification();
            notification.setTitle('Proposal awarded');
            notification.setBody('Proposal ' + proposalNumber(proposal) + ' has been awarded. Please review its yearly installments.');
            notification.setNotificationTypeId(types[0].Id);
            notification.setTargetId(proposal.Id); // opens the Proposal record page
            notification.send(new Set<String>{ officer.Id });
            sent++;
        }
    }

    private static String proposalNumber(Proposal__c proposal) {
        return String.isBlank(proposal.Proposal_Id__c) ? proposal.Name : proposal.Proposal_Id__c;
    }
}