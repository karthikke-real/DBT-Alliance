@IsTest
private class DynamicReviewerReminderSchedulerTest {

    @IsTest static void scheduleDailyCreatesTheJobOnlyOnce() {
        Id first = DynamicReviewerReminderScheduler.scheduleDaily();
        Id second = DynamicReviewerReminderScheduler.scheduleDaily();
        System.assertNotEquals(null, first);
        System.assertEquals(first, second, 'A second call must reuse the existing job.');

        List<CronTrigger> jobs = [
            SELECT CronExpression, State FROM CronTrigger
            WHERE CronJobDetail.Name = :DynamicReviewerReminderScheduler.JOB_NAME
        ];
        System.assertEquals(1, jobs.size());
        System.assertEquals(DynamicReviewerReminderScheduler.DEFAULT_CRON, jobs[0].CronExpression);
    }

    @IsTest static void scheduleDailyAcceptsACustomTime() {
        Id jobId = DynamicReviewerReminderScheduler.scheduleDaily('0 30 8 * * ?');
        System.assertEquals('0 30 8 * * ?', [SELECT CronExpression FROM CronTrigger WHERE Id = :jobId].CronExpression);
    }

    @IsTest static void aBlankCronFallsBackToTheDefault() {
        Id jobId = DynamicReviewerReminderScheduler.scheduleDaily(null);
        System.assertEquals(DynamicReviewerReminderScheduler.DEFAULT_CRON, [SELECT CronExpression FROM CronTrigger WHERE Id = :jobId].CronExpression);
    }

    @IsTest static void theScheduledRunStartsTheReminderBatch() {
        Test.startTest();
        new DynamicReviewerReminderScheduler().execute(null);
        Test.stopTest();
        System.assert([SELECT count() FROM AsyncApexJob WHERE ApexClass.Name = 'DynamicReviewerReminderBatch'] >= 1);
    }
}