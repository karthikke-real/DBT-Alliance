/*
 * Tells the Grants Team that a Peer reviewer has to be replaced, with a Salesforce (bell) notification
 * that opens the Proposal. No email is sent. The team members told are the ones assigned to the
 * proposal (the users behind the proposal's Grants_Team_Response__c records).
 *
 * Triggered from two places:
 *   REASON_DECLINED     - the reviewer set Status__c to 'Rejected'        (ReviewerMappingTriggerHandler)
 *   REASON_NO_RESPONSE  - the last reminder has just gone out to the reviewer and the reviewer is still
 *                         'Assigned' or 'Tentative'                       (DynamicReviewerReminderBatch)
 *
 * A mapping is alerted only when ALL of these hold:
 *   - Grant_Member_Status__c = 'Approved' and the reviewer is a Peer reviewer
 *   - the Proposal is in 'Peer Review'
 *   - the situation still applies (Rejected; or still Assigned / Tentative)
 *   - the Proposal does not already have enough Submitted Peer reviews
 *     (Yearly Scheme Full_Reviewers_Required__c, 3 when blank - the same default the rest of the
 *     reviewer flow uses). When enough reviews are in, no notification is sent.
 *   - it was not already alerted for the same reason (each reason is alerted once per mapping)
 */
public without sharing class ReviewerReassignmentAlertJob implements Queueable {

    public static final String REASON_DECLINED = 'Declined';
    public static final String REASON_NO_RESPONSE = 'NoResponse';

    @TestVisible private static final String NOTIFICATION_TYPE = 'Reviewer_Reassignment_Required';
    @TestVisible private static final String REQUIRED_PROPOSAL_STATUS = 'Peer Review';
    @TestVisible private static final Integer DEFAULT_REQUIRED_REVIEWS = 3;
    // Messaging.CustomNotification.send is limited per transaction.
    private static final Integer MAX_NOTIFICATIONS_PER_TRANSACTION = 10;

    private Set<Id> mappingIds;
    private String reason;

    public ReviewerReassignmentAlertJob(Set<Id> mappingIds, String reason) {
        this.mappingIds = mappingIds == null ? new Set<Id>() : mappingIds;
        this.reason = reason;
    }

    public static void enqueue(Set<Id> mappingIds, String reason) {
        if (mappingIds != null && !mappingIds.isEmpty()) {
            System.enqueueJob(new ReviewerReassignmentAlertJob(mappingIds, reason));
        }
    }

    // Which kind of alert a stored Reassignment_Alert_Reason__c text belongs to.
    @TestVisible
    private static String reasonOf(String storedReason) {
        if (String.isBlank(storedReason)) {
            return null;
        }
        if (storedReason.startsWith('Declined')) {
            return REASON_DECLINED;
        }
        return storedReason.startsWith('No response') ? REASON_NO_RESPONSE : storedReason;
    }

    @TestVisible
    private static Boolean isEligible(Reviewer_Mapping__c mapping, String reason) {
        if (mapping == null) {
            return false;
        }
        // Each kind of alert is sent once per mapping. Having been alerted for one thing (say a no
        // response) does not hide a different one later (the reviewer then declines). An alert recorded
        // without a reason is treated as covering any reason.
        if (mapping.Reassignment_Alert_Sent_At__c != null
            && (String.isBlank(mapping.Reassignment_Alert_Reason__c) || reasonOf(mapping.Reassignment_Alert_Reason__c) == reason)) {
            return false;
        }
        if (mapping.Grant_Member_Status__c != 'Approved' || mapping.Reviewer_Type__c != 'Peer') {
            return false;
        }
        if (mapping.Proposal__r == null || mapping.Proposal__r.Proposal_Status__c != REQUIRED_PROPOSAL_STATUS) {
            return false;
        }
        if (reason == REASON_DECLINED) {
            return mapping.Status__c == 'Rejected';
        }
        if (reason == REASON_NO_RESPONSE) {
            return mapping.Status__c == 'Assigned' || mapping.Status__c == 'Tentative';
        }
        return false;
    }

    @TestVisible
    private static Integer requiredReviews(Reviewer_Mapping__c mapping) {
        Decimal configured = (mapping.Proposal__r == null || mapping.Proposal__r.Yearly_Scheme__r == null)
            ? null : mapping.Proposal__r.Yearly_Scheme__r.Full_Reviewers_Required__c;
        return configured == null ? DEFAULT_REQUIRED_REVIEWS : Integer.valueOf(configured);
    }

    @TestVisible
    private static String situation(Reviewer_Mapping__c mapping, String reason) {
        if (reason == REASON_DECLINED) {
            return 'has declined the review invitation';
        }
        return mapping.Status__c == 'Tentative'
            ? 'is still Tentative and has not given a final response after all reminders'
            : 'has not responded to the review invitation after all reminders';
    }

    private static String reviewerName(Reviewer_Mapping__c mapping) {
        if (mapping.Reviewer__r == null) {
            return 'A reviewer';
        }
        List<String> parts = new List<String>();
        for (String part : new List<String>{mapping.Reviewer__r.Title__c, mapping.Reviewer__r.First_Name__c, mapping.Reviewer__r.Last_Name__c}) {
            if (String.isNotBlank(part)) {
                parts.add(part);
            }
        }
        return parts.isEmpty() ? 'A reviewer' : String.join(parts, ' ');
    }

    public void execute(QueueableContext context) {
        // Local copy: binding the instance field straight into the SOQL loop fails at runtime
        // ("Variable does not exist: tmpVar1").
        Set<Id> requestedIds = new Set<Id>(mappingIds);
        List<Reviewer_Mapping__c> candidates = new List<Reviewer_Mapping__c>();
        for (Reviewer_Mapping__c mapping : [
            SELECT Id, Status__c, Grant_Member_Status__c, Reviewer_Type__c, Reassignment_Alert_Sent_At__c,
                   Reassignment_Alert_Reason__c, Proposal__c, Proposal__r.Proposal_Id__c, Proposal__r.Proposal_Status__c,
                   Proposal__r.Yearly_Scheme__r.Full_Reviewers_Required__c,
                   Reviewer__r.Title__c, Reviewer__r.First_Name__c, Reviewer__r.Last_Name__c
            FROM Reviewer_Mapping__c
            WHERE Id IN :requestedIds
        ]) {
            if (isEligible(mapping, reason)) {
                candidates.add(mapping);
            }
        }
        if (candidates.isEmpty()) {
            return;
        }

        Set<Id> proposalIds = new Set<Id>();
        for (Reviewer_Mapping__c mapping : candidates) {
            proposalIds.add(mapping.Proposal__c);
        }

        // Peer reviews already submitted per proposal. Once enough are in, the Grants Team is not alerted.
        Map<Id, Integer> submittedByProposal = new Map<Id, Integer>();
        for (AggregateResult row : [
            SELECT Proposal__c proposalId, COUNT(Id) total
            FROM Reviewer_Mapping__c
            WHERE Proposal__c IN :proposalIds AND Reviewer_Type__c = 'Peer' AND Status__c = 'Submitted'
            GROUP BY Proposal__c
        ]) {
            submittedByProposal.put((Id) row.get('proposalId'), Integer.valueOf(row.get('total')));
        }

        // Grants Team members (active users) assigned to each proposal.
        Map<Id, Set<String>> teamByProposal = new Map<Id, Set<String>>();
        for (Grants_Team_Response__c response : [
            SELECT Proposal__c, Grants_Team_Members__r.User__c, Grants_Team_Members__r.User__r.IsActive
            FROM Grants_Team_Response__c
            WHERE Proposal__c IN :proposalIds AND Grants_Team_Members__r.User__c != null
        ]) {
            if (response.Grants_Team_Members__r.User__r == null || response.Grants_Team_Members__r.User__r.IsActive != true) {
                continue;
            }
            if (!teamByProposal.containsKey(response.Proposal__c)) {
                teamByProposal.put(response.Proposal__c, new Set<String>());
            }
            teamByProposal.get(response.Proposal__c).add(String.valueOf(response.Grants_Team_Members__r.User__c));
        }

        List<CustomNotificationType> notificationTypes = [
            SELECT Id FROM CustomNotificationType WHERE DeveloperName = :NOTIFICATION_TYPE LIMIT 1
        ];
        if (notificationTypes.isEmpty()) {
            System.debug('Reassignment alert not sent: notification type ' + NOTIFICATION_TYPE + ' is not configured.');
            return;
        }

        List<Reviewer_Mapping__c> alerted = new List<Reviewer_Mapping__c>();
        Integer notificationsSent = 0;

        for (Reviewer_Mapping__c mapping : candidates) {
            Integer submitted = submittedByProposal.containsKey(mapping.Proposal__c) ? submittedByProposal.get(mapping.Proposal__c) : 0;
            Integer required = requiredReviews(mapping);
            if (submitted >= required) {
                System.debug('Reassignment alert skipped for ' + mapping.Id + ': ' + submitted + ' Peer reviews already submitted.');
                continue;
            }
            Set<String> teamUserIds = teamByProposal.get(mapping.Proposal__c);
            if (teamUserIds == null || teamUserIds.isEmpty()) {
                System.debug('Reassignment alert skipped for ' + mapping.Id + ': no Grants Team member on the proposal.');
                continue;
            }
            if (notificationsSent >= MAX_NOTIFICATIONS_PER_TRANSACTION) {
                System.debug('Reassignment alert limit reached; skipped mapping ' + mapping.Id);
                continue;
            }

            String proposalIdText = mapping.Proposal__r.Proposal_Id__c == null ? '' : mapping.Proposal__r.Proposal_Id__c;
            try {
                Messaging.CustomNotification notification = new Messaging.CustomNotification();
                notification.setNotificationTypeId(notificationTypes[0].Id);
                notification.setTitle('Reviewer needs reassignment - ' + proposalIdText);
                notification.setBody(reviewerName(mapping) + ' ' + situation(mapping, reason) + '. ' + submitted + ' of ' + required
                    + ' Peer reviews submitted. Please assign another reviewer.');
                notification.setTargetId(mapping.Proposal__c); // opens the Proposal record page
                notification.send(teamUserIds);
                notificationsSent++;
                alerted.add(new Reviewer_Mapping__c(
                    Id = mapping.Id,
                    Reassignment_Alert_Sent_At__c = System.now(),
                    Reassignment_Alert_Reason__c = reason == REASON_DECLINED
                        ? 'Declined' : 'No response (' + mapping.Status__c + ') after all reminders'
                ));
            } catch (Exception ex) {
                System.debug('Reassignment alert notification failed for ' + mapping.Id + ': ' + ex.getMessage());
            }
        }

        if (!alerted.isEmpty()) {
            update alerted;
        }
    }
}