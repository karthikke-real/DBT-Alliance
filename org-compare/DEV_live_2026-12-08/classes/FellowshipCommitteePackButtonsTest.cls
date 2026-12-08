// Fellowship Applications > Interview > Committee Pack: Move to Interview Decision and Email to Committee Member
// (MyEligibilityChecksController.moveToInterviewDecision / emailCommitteeMembers)
@IsTest
private class FellowshipCommitteePackButtonsTest {

    private class SesMock implements HttpCalloutMock {
        Integer status;
        SesMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            HttpResponse response = new HttpResponse();
            response.setStatusCode(status);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplate() {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = 'Committee_Interview_Meeting_Invite'] == 0) {
            insert new EmailTemplate(
                Name = 'Committee invite test fixture', DeveloperName = 'Committee_Interview_Meeting_Invite',
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true,
                Subject = 'Interview Schedule {{Interview_Date}}',
                HtmlValue = '<p>{{Panel_Member_Name}} {{Interview_Date}} {{Interview_Venue}}</p>', Body = 'Test');
        }
    }

    private static Interview__c setup(String dcmStatus, String recordTypeName) {
        ensureTemplate();
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = year.Id,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordTypeName).getRecordTypeId(),
            Project_Title__c = 'Fellowship committee pack test');
        insert proposal;
        update new Proposal__c(Id = proposal.Id, Proposal_Status__c = 'Interview', Interview_Stage__c = 'Pre-Interview',
            Pre_Interview_Documentation_Verified__c = 'Verified', DCM_Assignment_Status__c = dcmStatus);
        Committee_Master__c master = new Committee_Master__c(Title__c = 'Dr.', First_Name__c = 'Asha', Last_Name__c = 'Chair', Email__c = 'chair.fellow@example.invalid');
        insert master;
        Committee_Member__c member = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = year.Id, Type__c = 'Member');
        insert member;
        insert new Proposal_Committee__c(Proposal__c = proposal.Id, Committee_Member__c = member.Id, Status__c = 'Assigned');
        Interview__c interview = new Interview__c(Proposal__c = proposal.Id, Status__c = 'Upcoming', Online__c = false,
            Start_Date_Time__c = Datetime.now().addDays(3), Venue__c = 'Test Venue');
        insert interview;
        return interview;
    }

    private static Boolean moved(Id proposalId) {
        return [SELECT Moved_To_Interview_Decision__c FROM Proposal__c WHERE Id = :proposalId].Moved_To_Interview_Decision__c;
    }

    @IsTest static void onlyAssignedFellowshipProposalsAreMoved() {
        Interview__c assigned = setup('Assigned', 'Early_Career_Fellowship_Basic_ECF');
        Interview__c pending = setup('Pending', 'Early_Career_Fellowship_Basic_ECF');
        Integer count = MyEligibilityChecksController.moveToInterviewDecision(new List<Id>{ assigned.Proposal__c, pending.Proposal__c });
        System.assertEquals(1, count);
        System.assertEquals(true, moved(assigned.Proposal__c));
        System.assertEquals(false, moved(pending.Proposal__c));
    }

    @IsTest static void nothingEligibleIsRejected() {
        Interview__c collaborative = setup('Assigned', 'Multi_institutional_Collaborative_Grants_MCG');
        for (List<Id> ids : new List<List<Id>>{ new List<Id>(), new List<Id>{ collaborative.Proposal__c } }) {
            try {
                MyEligibilityChecksController.moveToInterviewDecision(ids);
                System.assert(false, 'Expected an error');
            } catch (AuraHandledException e) {
                System.assertNotEquals(null, e);
            }
        }
    }

    @IsTest static void emailRecordsTheOutcomeInCommitteeInviteSentAt() {
        Interview__c interview = setup('Pending', 'Early_Career_Fellowship_Basic_ECF');
        Test.setMock(HttpCalloutMock.class, new SesMock(200));
        Test.startTest();
        MyEligibilityChecksController.emailCommitteeMembers(new List<Id>{ interview.Proposal__c });
        Test.stopTest();
        Interview__c saved = [SELECT Last_Email_Status__c, Committee_Invite_Sent_At__c, Show_to_Committee_Member__c FROM Interview__c WHERE Id = :interview.Id];
        System.assertEquals('Success', saved.Last_Email_Status__c);
        System.assertNotEquals(null, saved.Committee_Invite_Sent_At__c);
        System.assertEquals(true, saved.Show_to_Committee_Member__c);
    }

    @IsTest static void aFailedSendIsRecordedAsFailed() {
        Interview__c interview = setup('Pending', 'Early_Career_Fellowship_Basic_ECF');
        Test.setMock(HttpCalloutMock.class, new SesMock(500));
        Test.startTest();
        MyEligibilityChecksController.emailCommitteeMembers(new List<Id>{ interview.Proposal__c });
        Test.stopTest();
        Interview__c saved = [SELECT Last_Email_Status__c, Committee_Invite_Sent_At__c FROM Interview__c WHERE Id = :interview.Id];
        System.assertEquals('Failed', saved.Last_Email_Status__c);
        System.assertNotEquals(null, saved.Committee_Invite_Sent_At__c);
    }
}