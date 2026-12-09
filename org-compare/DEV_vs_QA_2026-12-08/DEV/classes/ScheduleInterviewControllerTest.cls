@IsTest
private class ScheduleInterviewControllerTest {

    private static Proposal__c createProposal() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;

        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = scheme.Id);
        insert proposal;
        return proposal;
    }

    private static void addCommitteeMembers(Id proposalId, String type, Integer count) {
        List<Proposal_Committee__c> members = new List<Proposal_Committee__c>();
        for (Integer i = 0; i < count; i++) {
            members.add(new Proposal_Committee__c(Proposal__c = proposalId, Type__c = type));
        }
        insert members;
    }

    @IsTest
    static void createsInterviewAndEvaluationPerCommitteeMember() {
        Proposal__c proposal = createProposal();
        addCommitteeMembers(proposal.Id, 'DCM', 3);
        addCommitteeMembers(proposal.Id, 'Chair', 2); // every committee member gets an evaluation, whatever the type

        Test.startTest();
        ScheduleInterviewController.Result result = ScheduleInterviewController.scheduleInterview(
            proposal.Id,
            Datetime.now(),
            Datetime.now().addHours(1),
            'Scheduled',
            true,
            '221B Baker Street',
            'Bengaluru',
            'Karnataka',
            '560001',
            'India'
        );
        Test.stopTest();

        Assert.areEqual(5, result.evaluationCount, 'One evaluation per committee member expected.');

        List<Interview__c> interviews = [
            SELECT Id, Status__c, Proposal__c, Online__c, Venue__c,
                Street__c, City__c, State__c, Postal_Code__c, Country__c
            FROM Interview__c WHERE Proposal__c = :proposal.Id
        ];
        Assert.areEqual(1, interviews.size(), 'Exactly one Interview should be created.');
        Assert.areEqual('Scheduled', interviews[0].Status__c, 'Status should default to Scheduled.');
        Assert.isTrue(interviews[0].Online__c, 'Online flag should be saved.');
        Assert.areEqual('221B Baker Street', interviews[0].Street__c, 'Street should be saved.');
        Assert.areEqual('Bengaluru', interviews[0].City__c, 'City should be saved.');
        Assert.areEqual('Karnataka', interviews[0].State__c, 'State should be saved.');
        Assert.areEqual('560001', interviews[0].Postal_Code__c, 'Postal code should be saved.');
        Assert.areEqual('India', interviews[0].Country__c, 'Country should be saved.');
        Assert.areEqual('221B Baker Street, Bengaluru, Karnataka, 560001, India', interviews[0].Venue__c,
            'Venue should be a flattened copy of the address, kept for the email/history displays.');
        Assert.areEqual('Interview Scheduled',
            [SELECT Interview_Stage__c FROM Proposal__c WHERE Id = :proposal.Id].Interview_Stage__c,
            'Scheduling should move the Proposal to Interview Scheduled.');

        List<Proposal_Committee_Interview_Evaluation__c> evals = [
            SELECT Id FROM Proposal_Committee_Interview_Evaluation__c WHERE Interview__c = :result.interviewId
        ];
        Assert.areEqual(5, evals.size(), 'Evaluation rows should be linked to the new Interview.');
    }

    @IsTest
    static void allowsMultipleInterviewsForSameProposal() {
        Proposal__c proposal = createProposal();
        addCommitteeMembers(proposal.Id, 'DCM', 2);

        Test.startTest();
        ScheduleInterviewController.scheduleInterview(proposal.Id, Datetime.now(), null, null, false, null, null, null, null, null);
        ScheduleInterviewController.scheduleInterview(
            proposal.Id, Datetime.now().addDays(1), null, 'Upcoming', false, null, null, null, null, null
        );
        Test.stopTest();

        Assert.areEqual(2, [SELECT COUNT() FROM Interview__c WHERE Proposal__c = :proposal.Id],
            'Each run should create a new Interview.');
        Assert.areEqual(4, [SELECT COUNT() FROM Proposal_Committee_Interview_Evaluation__c],
            'Both interviews get their own evaluation rows.');
    }

    @IsTest
    static void abortsWhenNoCommitteeMembers() {
        Proposal__c proposal = createProposal();

        Boolean thrown = false;
        try {
            ScheduleInterviewController.scheduleInterview(proposal.Id, Datetime.now(), null, null, false, null, null, null, null, null);
        } catch (AuraHandledException ex) {
            thrown = true;
        }

        Assert.isTrue(thrown, 'Expected an AuraHandledException when no committee members exist.');
        Assert.areEqual(0, [SELECT COUNT() FROM Interview__c], 'No Interview should be created on abort.');
    }

    @IsTest
    static void validatesRequiredInputs() {
        Proposal__c proposal = createProposal();

        Integer failures = 0;

        try {
            ScheduleInterviewController.scheduleInterview(null, Datetime.now(), null, null, false, null, null, null, null, null);
        } catch (AuraHandledException ex) {
            failures++;
        }

        try {
            ScheduleInterviewController.scheduleInterview(proposal.Id, null, null, null, false, null, null, null, null, null);
        } catch (AuraHandledException ex) {
            failures++;
        }

        try {
            ScheduleInterviewController.scheduleInterview(
                proposal.Id, Datetime.now(), Datetime.now().addHours(-2), null, false, null, null, null, null, null
            );
        } catch (AuraHandledException ex) {
            failures++;
        }

        Assert.areEqual(3, failures, 'All three invalid input combinations should be rejected.');
    }

    @IsTest
    static void rejectsStartOrEndDateBeforeToday() {
        Proposal__c proposal = new Proposal__c();
        insert proposal;

        Integer failures = 0;
        try {
            ScheduleInterviewController.scheduleInterview(
                proposal.Id, Datetime.now().addDays(-2), null, null, false, null, null, null, null, null
            );
        } catch (AuraHandledException ex) {
            failures++;
        }
        try {
            ScheduleInterviewController.scheduleInterview(
                proposal.Id, Datetime.now().addDays(1), Datetime.now().addDays(-2), null, false, null, null, null, null, null
            );
        } catch (AuraHandledException ex) {
            failures++;
        }

        Assert.areEqual(2, failures, 'A start or end date before today should be rejected.');
    }

    private static Interview__c scheduled(Proposal__c proposal, Datetime start) {
        Interview__c interview = new Interview__c(
            Proposal__c = proposal.Id, Status__c = 'Scheduled', Start_Date_Time__c = start, End_Date_Time__c = start.addHours(1));
        insert interview;
        return interview;
    }

    @IsTest
    static void rescheduleUpdatesTheSameInterview() {
        Proposal__c proposal = createProposal();
        Interview__c interview = scheduled(proposal, Datetime.now().addDays(1));
        Datetime newStart = Datetime.newInstance(Date.today().addDays(5), Time.newInstance(11, 0, 0, 0));

        Assert.areEqual(proposal.Id, ScheduleInterviewController.getInterviewDetails(interview.Id).proposalId);
        ScheduleInterviewController.updateInterview(interview.Id, newStart, true, 'New Street', 'Pune', null, null, 'India');

        List<Interview__c> saved = [
            SELECT Id, Status__c, Start_Date_Time__c, End_Date_Time__c, Online__c, Venue__c, City__c
            FROM Interview__c WHERE Proposal__c = :proposal.Id
        ];
        Assert.areEqual(1, saved.size(), 'No second record.');
        Assert.areEqual(newStart, saved[0].Start_Date_Time__c);
        Assert.areEqual(newStart.addHours(1), saved[0].End_Date_Time__c, 'Duration is kept.');
        Assert.areEqual('Scheduled', saved[0].Status__c);
        Assert.isTrue(saved[0].Online__c);
        Assert.areEqual('Pune', saved[0].City__c);
        Assert.areEqual('New Street, Pune, India', saved[0].Venue__c);
    }

    @IsTest
    static void cancelledInterviewCannotBeChangedAgain() {
        Proposal__c proposal = createProposal();
        Interview__c interview = scheduled(proposal, Datetime.now().addDays(1));

        ScheduleInterviewController.cancelInterview(interview.Id);
        Assert.areEqual('Cancelled', [SELECT Status__c FROM Interview__c WHERE Id = :interview.Id].Status__c);

        Integer failures = 0;
        try {
            ScheduleInterviewController.cancelInterview(interview.Id);
        } catch (AuraHandledException ex) {
            failures++;
        }
        try {
            ScheduleInterviewController.updateInterview(interview.Id, Datetime.now().addDays(2), false, null, null, null, null, null);
        } catch (AuraHandledException ex) {
            failures++;
        }
        Assert.areEqual(2, failures);
    }

    @IsTest
    static void rescheduleToAPastDateIsRejected() {
        Interview__c interview = scheduled(createProposal(), Datetime.now().addDays(1));
        Boolean thrown = false;
        try {
            ScheduleInterviewController.updateInterview(interview.Id, Datetime.now().addDays(-3), false, null, null, null, null, null);
        } catch (AuraHandledException ex) {
            thrown = true;
        }
        Assert.isTrue(thrown);
    }
}