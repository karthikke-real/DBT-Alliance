global class TentativeReviewerReminderScheduler implements Schedulable {
    global void execute(SchedulableContext sc) {
        Database.executeBatch(new TentativeReviewerReminderBatch(),100);
    }
}