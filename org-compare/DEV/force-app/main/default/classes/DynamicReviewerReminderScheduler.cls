global class DynamicReviewerReminderScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        System.debug( 'DynamicReviewerReminderScheduler started at: '+System.now());
        Id jobId = Database.executeBatch(new DynamicReviewerReminderBatch(),1);
        System.debug('DynamicReviewerReminderBatch Job Id: ' + jobId);
    }
}