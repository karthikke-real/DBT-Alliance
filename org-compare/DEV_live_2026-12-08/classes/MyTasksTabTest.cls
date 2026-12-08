// Fellowship Applications > "My Tasks" tab (MyEligibilityChecksController.getMyTasks / completeMyTask)
@IsTest
private class MyTasksTabTest {

    @IsTest
    static void listsOnlyTheCurrentUsersTasksOpenFirst() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        User other = [SELECT Id FROM User WHERE IsActive = true AND Id != :UserInfo.getUserId() AND UserType = 'Standard' LIMIT 1];
        insert new List<Task>{
            new Task(OwnerId = UserInfo.getUserId(), Subject = 'Done', Status = 'Completed', WhatId = proposal.Id),
            new Task(OwnerId = UserInfo.getUserId(), Subject = 'Open one', Status = 'Not Started', ActivityDate = Date.today().addDays(2), WhatId = proposal.Id),
            new Task(OwnerId = other.Id, Subject = 'Someone else', Status = 'Not Started')
        };

        List<MyEligibilityChecksController.MyTaskWrapper> rows = MyEligibilityChecksController.getMyTasks();

        Assert.areEqual(2, rows.size());
        Assert.areEqual('Open one', rows[0].subject);
        Assert.isFalse(rows[0].isClosed);
        Assert.areEqual('Done', rows[1].subject);
        Assert.isTrue(rows[1].isClosed);
        Assert.areEqual(proposal.Id, rows[0].relatedId);
    }

    @IsTest
    static void completingATaskClosesIt() {
        Task task = new Task(OwnerId = UserInfo.getUserId(), Subject = 'Verify', Status = 'Not Started');
        insert task;

        MyEligibilityChecksController.completeMyTask(task.Id);

        Assert.isTrue([SELECT IsClosed FROM Task WHERE Id = :task.Id].IsClosed);
    }

    @IsTest
    static void aTaskOfAnotherUserCannotBeCompleted() {
        User other = [SELECT Id FROM User WHERE IsActive = true AND Id != :UserInfo.getUserId() AND UserType = 'Standard' LIMIT 1];
        Task task = new Task(OwnerId = other.Id, Subject = 'Not mine', Status = 'Not Started');
        insert task;
        try {
            MyEligibilityChecksController.completeMyTask(task.Id);
            Assert.fail('Expected an error');
        } catch (AuraHandledException e) {
            Assert.isNotNull(e);
        }
        Assert.isFalse([SELECT IsClosed FROM Task WHERE Id = :task.Id].IsClosed);
    }
}