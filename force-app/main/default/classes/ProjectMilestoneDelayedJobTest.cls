@IsTest
private class ProjectMilestoneDelayedJobTest {

    private static Project_Milestone__c milestone(Integer endInDays, String activeStatus, String status, Boolean delayed) {
        return new Project_Milestone__c(
            Milestone__c = 'Delay test',
            Start_Date__c = Date.today().addDays(endInDays - 30), End_Date__c = Date.today().addDays(endInDays),
            Project_Milestone_Status__c = activeStatus, Status__c = status, Milestone_Delayed__c = delayed
        );
    }

    private static void runJob() {
        Test.startTest();
        Database.executeBatch(new ProjectMilestoneDelayedJob());
        Test.stopTest();
    }

    private static Boolean isDelayed(Id milestoneId) {
        return [SELECT Milestone_Delayed__c FROM Project_Milestone__c WHERE Id = :milestoneId].Milestone_Delayed__c;
    }

    @IsTest static void overdueActiveMilestonesThatAreNotCompletedAreMarked() {
        List<Project_Milestone__c> overdue = new List<Project_Milestone__c>{
            milestone(-1, 'Active', 'Pending', false),
            milestone(-10, 'Active', 'In Progress', false),
            milestone(-3, 'Active', null, false)
        };
        insert overdue;
        runJob();
        for (Project_Milestone__c record : overdue) {
            System.assertEquals(true, isDelayed(record.Id), 'End date passed, active and not completed.');
        }
    }

    @IsTest static void otherMilestonesAreNotMarked() {
        List<Project_Milestone__c> others = new List<Project_Milestone__c>{
            milestone(0, 'Active', 'Pending', false),      // ends today: not greater than the end date yet
            milestone(5, 'Active', 'Pending', false),      // ends later
            milestone(-5, 'Active', 'Completed', false),   // completed
            milestone(-5, 'In-Active', 'Pending', false),  // in-active
            milestone(-5, null, 'Pending', false)          // no project milestone status
        };
        insert others;
        runJob();
        for (Project_Milestone__c record : others) {
            System.assertEquals(false, isDelayed(record.Id));
        }
    }

    @IsTest static void anAlreadyDelayedMilestoneIsNotUpdatedAgain() {
        Project_Milestone__c record = milestone(-5, 'Active', 'Pending', true);
        insert record;
        Datetime before = [SELECT SystemModstamp FROM Project_Milestone__c WHERE Id = :record.Id].SystemModstamp;
        // The job selects nothing for this record, so it is left exactly as it was.
        System.assertEquals(0, [
            SELECT count() FROM Project_Milestone__c
            WHERE End_Date__c < TODAY AND Project_Milestone_Status__c = 'Active' AND Status__c != 'Completed' AND Milestone_Delayed__c = false
        ]);
        runJob();
        System.assertEquals(true, isDelayed(record.Id));
        System.assertEquals(before, [SELECT SystemModstamp FROM Project_Milestone__c WHERE Id = :record.Id].SystemModstamp);
    }

    @IsTest static void scheduleDailyCreatesTheJobOnlyOnce() {
        Id first = ProjectMilestoneDelayedJob.scheduleDaily();
        System.assertEquals(first, ProjectMilestoneDelayedJob.scheduleDaily());
        System.assertEquals(ProjectMilestoneDelayedJob.DEFAULT_CRON, [SELECT CronExpression FROM CronTrigger WHERE Id = :first].CronExpression);
    }
}