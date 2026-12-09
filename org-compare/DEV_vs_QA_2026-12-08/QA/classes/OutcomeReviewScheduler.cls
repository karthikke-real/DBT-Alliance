/*
 * Daily job for the Outcome Review.
 *
 *   Schedule once (runs every day at 06:00):
 *   System.schedule('Outcome Review Daily', '0 0 6 * * ?', new OutcomeReviewScheduler());
 *
 * Only awarded proposals (Proposal_Status__c = 'Award') are considered.
 * A blank status counts as Pending: the picklist default only applies in the UI, not to records created
 * from Apex / the portal API.
 *
 * 1. Applicant notice: proposals still Pending whose Outcome_Notification_Review_Date__c (review date
 *    minus 6 months) has been reached and whose review date is still in the future get the applicant
 *    email + notification, then Outcome_Applicant_Notified_Date__c is stamped so it is sent only once.
 * 2. Initiate: proposals still Pending whose Outcome_Review_Date__c has been reached are set to
 *    'Initiate'. OutcomeReviewHandler (Proposal trigger) then flips the Approved Reviewer Mappings.
 *
 * Both use <= TODAY so a missed run is caught up the next day.
 */
public without sharing class OutcomeReviewScheduler implements Schedulable {

    public void execute(SchedulableContext sc) {
        run();
    }

    public static void run() {
        sendApplicantNotices();
        initiateReviews();
    }

    private static void sendApplicantNotices() {
        List<Proposal__c> due = [
            SELECT Id, Proposal_Id__c
            FROM Proposal__c
            WHERE Proposal_Status__c = 'Award'
            AND (Outcome_Review_Status__c = 'Pending' OR Outcome_Review_Status__c = null)
            AND Outcome_Applicant_Notified_Date__c = null
            AND Outcome_Notification_Review_Date__c != null
            AND Outcome_Notification_Review_Date__c <= TODAY
            AND Outcome_Review_Date__c > TODAY
        ];
        if (due.isEmpty()) {
            return;
        }

        Map<Id, Proposal__c> dueById = new Map<Id, Proposal__c>(due);
        Set<Id> notifiedProposals = new Set<Id>();
        List<Notification__c> notifications = new List<Notification__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :dueById.keySet()
            AND Contact__c != null
            ORDER BY CreatedDate ASC
        ]) {
            // First association per proposal only, matching OutcomeReviewEmailQueueable.
            if (!notifiedProposals.add(apa.Proposal__c)) {
                continue;
            }
            Proposal__c proposal = dueById.get(apa.Proposal__c);
            notifications.add(new Notification__c(
                Contact__c = apa.Contact__c,
                Title__c = 'Upcoming Outcome Review',
                Description__c = 'The outcome review for proposal ' + (proposal.Proposal_Id__c == null ? '' : proposal.Proposal_Id__c)
                    + ' is due in 6 months. Please keep your outcomes up to date.',
                Expiry_Date__c = Date.today().addDays(50)
            ));
        }
        if (!notifications.isEmpty()) {
            insert notifications;
        }

        List<Proposal__c> toStamp = new List<Proposal__c>();
        for (Proposal__c proposal : due) {
            toStamp.add(new Proposal__c(Id = proposal.Id, Outcome_Applicant_Notified_Date__c = Date.today()));
        }
        update toStamp;

        System.enqueueJob(new OutcomeReviewEmailQueueable(
            OutcomeReviewEmailQueueable.JOB_APPLICANT, new List<Id>(dueById.keySet())
        ));
    }

    private static void initiateReviews() {
        List<Proposal__c> toInitiate = new List<Proposal__c>();
        for (Proposal__c proposal : [
            SELECT Id
            FROM Proposal__c
            WHERE Proposal_Status__c = 'Award'
            AND (Outcome_Review_Status__c = 'Pending' OR Outcome_Review_Status__c = null)
            AND Outcome_Review_Date__c != null
            AND Outcome_Review_Date__c <= TODAY
        ]) {
            toInitiate.add(new Proposal__c(Id = proposal.Id, Outcome_Review_Status__c = OutcomeReviewHandler.STATUS_INITIATE));
        }
        if (!toInitiate.isEmpty()) {
            update toInitiate;
        }
    }
}