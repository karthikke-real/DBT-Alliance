// Collaborative Applications > Committee Pack > Email to Committee Member (CollaborativeApplicationsController.emailCommitteeMembers)
@IsTest
private class CollaborativeEmailCommitteeTest {

    private class SesMock implements HttpCalloutMock {
        Integer status;
        Integer calls = 0;
        SesMock(Integer status) { this.status = status; }
        public HttpResponse respond(HttpRequest request) {
            calls++;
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

    private static Interview__c setup(Boolean withMember) {
        ensureTemplate();
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = year.Id,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId(),
            Project_Title__c = 'Email committee test');
        insert proposal;
        update new Proposal__c(Id = proposal.Id, Proposal_Status__c = 'Interview', Interview_Stage__c = 'Pre-Interview');
        if (withMember) {
            Committee_Master__c master = new Committee_Master__c(Title__c = 'Dr.', First_Name__c = 'Asha', Last_Name__c = 'Chair', Email__c = 'chair.manual@example.invalid');
            insert master;
            Committee_Member__c member = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = year.Id, Type__c = 'Member');
            insert member;
            insert new Proposal_Committee__c(Proposal__c = proposal.Id, Committee_Member__c = member.Id, Status__c = 'Assigned');
        }
        Interview__c interview = new Interview__c(Proposal__c = proposal.Id, Status__c = 'Upcoming', Online__c = false,
            Start_Date_Time__c = Datetime.now().addDays(3), Venue__c = 'Test Venue');
        insert interview;
        return interview;
    }

    private static Interview__c reload(Id id) {
        return [SELECT Last_Email_Status__c, Committee_Invite_Sent_At__c, Show_to_Committee_Member__c FROM Interview__c WHERE Id = :id];
    }

    @IsTest static void successIsRecordedOnTheInterview() {
        Interview__c interview = setup(true);
        SesMock mock = new SesMock(200);
        Test.setMock(HttpCalloutMock.class, mock);
        Test.startTest();
        CollaborativeApplicationsController.emailCommitteeMembers(new List<Id>{ interview.Proposal__c });
        Test.stopTest();
        Interview__c saved = reload(interview.Id);
        System.assertEquals('Success', saved.Last_Email_Status__c);
        System.assertNotEquals(null, saved.Committee_Invite_Sent_At__c);
        System.assertEquals(true, saved.Show_to_Committee_Member__c);
        System.assertEquals(1, mock.calls);
    }

    @IsTest static void aScheduledInterviewIsEmailedToo() {
        Interview__c interview = setup(true);
        update new Interview__c(Id = interview.Id, Status__c = 'Scheduled');
        Test.setMock(HttpCalloutMock.class, new SesMock(200));
        Test.startTest();
        CollaborativeApplicationsController.emailCommitteeMembers(new List<Id>{ interview.Proposal__c });
        Test.stopTest();
        System.assertEquals('Success', reload(interview.Id).Last_Email_Status__c);
    }

    @IsTest static void aFailedSendIsRecordedAsFailed() {
        Interview__c interview = setup(true);
        Test.setMock(HttpCalloutMock.class, new SesMock(500));
        Test.startTest();
        CollaborativeApplicationsController.emailCommitteeMembers(new List<Id>{ interview.Proposal__c });
        Test.stopTest();
        Interview__c saved = reload(interview.Id);
        System.assertEquals('Failed', saved.Last_Email_Status__c);
        System.assertNotEquals(null, saved.Committee_Invite_Sent_At__c);
        System.assertEquals(true, saved.Show_to_Committee_Member__c);
    }

    @IsTest static void noUpcomingInterviewOrNothingSelectedIsRejected() {
        Interview__c interview = setup(true);
        update new Interview__c(Id = interview.Id, Status__c = 'Submitted');
        for (List<Id> ids : new List<List<Id>>{ new List<Id>(), new List<Id>{ interview.Proposal__c } }) {
            try {
                CollaborativeApplicationsController.emailCommitteeMembers(ids);
                System.assert(false, 'Expected an error');
            } catch (AuraHandledException e) {
                System.assertNotEquals(null, e);
            }
        }
    }
}