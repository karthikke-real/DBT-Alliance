/**
 * Finance workflow reactions to Yearly_Installments__c.Status__c changes (YearlyInstallmentTrigger, after update):
 *
 *  - 'Reviewed by Financial Officer' -> Finance Manager gets an email (SES, via EmailNotificationQueueable) and a bell
 *                                       notification that opens the Yearly Installment;
 *  - 'Reviewed by Finance Manager'   -> a Task for the Finance Manager, a bell notification (opens the Proposal) and an email
 *                                       to the Finance Officer, and an email to the Applicant(s) of the proposal;
 *  - 'Re-Evaluate'                   -> a Task, a bell notification (opens the Yearly Installment) and an email for the
 *                                       Finance Officer, with the reason the Finance Manager gave.
 *
 * Finance Officer / Finance Manager = the first active user of that profile (FinanceTeamUsers). Yearly_Installments__c has
 * no activities, so Tasks are related to the Proposal (WhatId) and list the Yearly Installments in the description. Only ONE
 * Task is created per proposal and status change, however many installments changed (see FinanceTaskHelper).
 * Everything is best effort: a failure is logged and never blocks the save.
 */
public with sharing class YearlyInstallmentFinanceHandler {

    private static final String REVIEWED_BY_OFFICER = 'Reviewed by Financial Officer';
    private static final String REVIEWED_BY_MANAGER = 'Reviewed by Finance Manager';
    private static final String RE_EVALUATE = 'Re-Evaluate';

    private static final String NOTIFICATION_TYPE_OFFICER = 'Finance_Officer_Notification';
    private static final String NOTIFICATION_TYPE_MANAGER = 'Finance_Manager_Notification';
    // Apex allows a limited number of CustomNotification.send calls per transaction.
    private static final Integer MAX_NOTIFICATIONS = 10;
    private static Integer notificationsSent = 0;

    public static void onAfterUpdate(List<Yearly_Installments__c> newRecords, Map<Id, Yearly_Installments__c> oldMap) {
        if (newRecords == null || oldMap == null) {
            return;
        }
        List<Yearly_Installments__c> reviewedByOfficer = new List<Yearly_Installments__c>();
        List<Yearly_Installments__c> reviewedByManager = new List<Yearly_Installments__c>();
        List<Yearly_Installments__c> reEvaluate = new List<Yearly_Installments__c>();
        for (Yearly_Installments__c record : newRecords) {
            Yearly_Installments__c oldRecord = oldMap.get(record.Id);
            if (oldRecord == null || record.Status__c == oldRecord.Status__c) {
                continue;
            }
            if (record.Status__c == REVIEWED_BY_OFFICER) {
                reviewedByOfficer.add(record);
            } else if (record.Status__c == REVIEWED_BY_MANAGER) {
                reviewedByManager.add(record);
            } else if (record.Status__c == RE_EVALUATE) {
                reEvaluate.add(record);
            }
        }
        if (reviewedByOfficer.isEmpty() && reviewedByManager.isEmpty() && reEvaluate.isEmpty()) {
            return;
        }

        try {
            Map<Id, Proposal__c> proposals = proposalsOf(newRecords);

            if (!reviewedByOfficer.isEmpty()) {
                notify(FinanceTeamUsers.manager(), NOTIFICATION_TYPE_MANAGER, reviewedByOfficer, proposals,
                    'Yearly Installment ready for your review',
                    'The Financial Officer has reviewed {0} of proposal {1}. Please review it.');
                queueEmail('FINANCE_INSTALLMENT_REVIEWED', reviewedByOfficer);
            }
            if (!reviewedByManager.isEmpty()) {
                createTasks(FinanceTeamUsers.manager(), reviewedByManager, proposals,
                    'Yearly Installments approved - follow up on release',
                    'You marked the yearly installments of proposal {0} as Reviewed by Finance Manager. Follow up on their release:',
                    'Normal');
                // Finance Manager approved: tell the Finance Officer and the Applicant(s) of the proposal
                // ...and a bell notification for the Finance Officer (one per proposal, opening the Proposal)
                notifyPerProposal(FinanceTeamUsers.officer(), NOTIFICATION_TYPE_OFFICER, reviewedByManager, proposals,
                    'Yearly Installments approved by Finance Manager',
                    'The Finance Manager has approved the yearly installments of proposal {0}.');
                queueEmail('FINANCE_INSTALLMENT_APPROVED', reviewedByManager);
                queueEmail('APPLICANT_INSTALLMENT_APPROVED', reviewedByManager);
            }
            if (!reEvaluate.isEmpty()) {
                createTasks(FinanceTeamUsers.officer(), reEvaluate, proposals,
                    'Re-evaluate Yearly Installments',
                    'The Finance Manager sent yearly installments of proposal {0} back. Review the reasons, correct them and submit again:',
                    'High');
                notify(FinanceTeamUsers.officer(), NOTIFICATION_TYPE_OFFICER, reEvaluate, proposals,
                    'Yearly Installment sent back for Re-Evaluate',
                    '{0} of proposal {1} needs to be re-evaluated.');
                queueEmail('FINANCE_INSTALLMENT_REEVALUATE', reEvaluate);
            }
        } catch (Exception e) {
            System.debug('Finance installment automation failed: ' + e.getMessage());
        }
    }

    private static Map<Id, Proposal__c> proposalsOf(List<Yearly_Installments__c> records) {
        Set<Id> proposalIds = new Set<Id>();
        for (Yearly_Installments__c record : records) {
            if (record.Proposal__c != null) {
                proposalIds.add(record.Proposal__c);
            }
        }
        return new Map<Id, Proposal__c>([SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id IN :proposalIds]);
    }

    // "Year 2 (YI- 2026-2027)"
    private static String label(Yearly_Installments__c record) {
        String year = record.Year_Number__c == null ? record.Name : 'Year ' + String.valueOf(record.Year_Number__c.intValue());
        return String.isBlank(record.Name__c) ? year : year + ' (' + record.Name__c + ')';
    }

    private static String proposalNumber(Yearly_Installments__c record, Map<Id, Proposal__c> proposals) {
        Proposal__c proposal = proposals.get(record.Proposal__c);
        return proposal == null || String.isBlank(proposal.Proposal_Id__c) ? '' : proposal.Proposal_Id__c;
    }

    private static String fill(String pattern, Yearly_Installments__c record, Map<Id, Proposal__c> proposals) {
        return String.format(pattern, new List<String>{ label(record), proposalNumber(record, proposals) });
    }

    // ONE Task per proposal (not per installment): the description lists every installment that changed, with its link and,
    // for Re-Evaluate, the reason. FinanceTaskHelper skips it when the same open Task already exists.
    private static void createTasks(
        User owner, List<Yearly_Installments__c> records, Map<Id, Proposal__c> proposals,
        String subject, String introPattern, String priority
    ) {
        if (owner == null) {
            System.debug('No active user found for the finance Task: ' + subject);
            return;
        }
        Map<Id, List<Yearly_Installments__c>> recordsByProposal = new Map<Id, List<Yearly_Installments__c>>();
        for (Yearly_Installments__c record : records) {
            if (!recordsByProposal.containsKey(record.Proposal__c)) {
                recordsByProposal.put(record.Proposal__c, new List<Yearly_Installments__c>());
            }
            recordsByProposal.get(record.Proposal__c).add(record);
        }
        String baseUrl = URL.getOrgDomainUrl().toExternalForm();
        List<Task> tasks = new List<Task>();
        for (Id proposalId : recordsByProposal.keySet()) {
            List<Yearly_Installments__c> installments = recordsByProposal.get(proposalId);
            String description = String.format(introPattern, new List<String>{ proposalNumber(installments[0], proposals) });
            for (Yearly_Installments__c record : installments) {
                description += '\n- ' + label(record);
                if (record.Status__c == RE_EVALUATE && String.isNotBlank(record.Reason__c)) {
                    description += ' - Reason: ' + record.Reason__c;
                }
                description += ' (' + baseUrl + '/' + record.Id + ')';
            }
            tasks.add(new Task(
                OwnerId = owner.Id,
                WhatId = proposalId,
                Subject = subject,
                Description = description,
                ActivityDate = Date.today().addDays(FinanceTaskHelper.DUE_DAYS),
                Status = 'Not Started',
                Priority = priority
            ));
        }
        FinanceTaskHelper.insertIfNotOpen(tasks);
    }

    // One bell notification per record, opening the Yearly Installment.
    private static void notify(
        User recipient, String typeName, List<Yearly_Installments__c> records, Map<Id, Proposal__c> proposals,
        String title, String bodyPattern
    ) {
        if (recipient == null) {
            System.debug('No active user found for the finance notification: ' + title);
            return;
        }
        List<CustomNotificationType> types = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :typeName LIMIT 1];
        if (types.isEmpty()) {
            System.debug('Notification type not configured: ' + typeName);
            return;
        }
        for (Yearly_Installments__c record : records) {
            if (notificationsSent >= MAX_NOTIFICATIONS) {
                return;
            }
            Messaging.CustomNotification notification = new Messaging.CustomNotification();
            notification.setTitle(title);
            notification.setBody(fill(bodyPattern, record, proposals));
            notification.setNotificationTypeId(types[0].Id);
            notification.setTargetId(record.Id); // opens the Yearly Installment record page
            notification.send(new Set<String>{ recipient.Id });
            notificationsSent++;
        }
    }

    // One bell notification per PROPOSAL (not per installment), opening the Proposal. {0} in the body is the proposal number.
    private static void notifyPerProposal(
        User recipient, String typeName, List<Yearly_Installments__c> records, Map<Id, Proposal__c> proposals,
        String title, String bodyPattern
    ) {
        if (recipient == null) {
            System.debug('No active user found for the finance notification: ' + title);
            return;
        }
        List<CustomNotificationType> types = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = :typeName LIMIT 1];
        if (types.isEmpty()) {
            System.debug('Notification type not configured: ' + typeName);
            return;
        }
        Set<Id> notified = new Set<Id>();
        for (Yearly_Installments__c record : records) {
            if (notificationsSent >= MAX_NOTIFICATIONS) {
                return;
            }
            if (record.Proposal__c == null || !notified.add(record.Proposal__c)) {
                continue;
            }
            Messaging.CustomNotification notification = new Messaging.CustomNotification();
            notification.setTitle(title);
            notification.setBody(String.format(bodyPattern, new List<String>{ proposalNumber(record, proposals) }));
            notification.setNotificationTypeId(types[0].Id);
            notification.setTargetId(record.Proposal__c); // opens the Proposal record page
            notification.send(new Set<String>{ recipient.Id });
            notificationsSent++;
        }
    }

    private static void queueEmail(String jobType, List<Yearly_Installments__c> records) {
        List<Id> ids = new List<Id>();
        for (Yearly_Installments__c record : records) {
            ids.add(record.Id);
        }
        System.enqueueJob(new EmailNotificationQueueable(jobType, ids));
    }
}