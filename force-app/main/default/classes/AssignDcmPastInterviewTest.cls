// Committee Pack > Assign DCM: a DCM cannot be assigned once the proposal's interview date has passed.
@IsTest
private class AssignDcmPastInterviewTest {

    private static Proposal__c proposal;
    private static Proposal_Committee__c committee;

    private static void setup(Datetime interviewStart) {
        Scheme__c scheme = new Scheme__c();
        insert scheme;
        Scheme_Items__c schemeItem = new Scheme_Items__c(Scheme__c = scheme.Id);
        insert schemeItem;
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(Scheme_Items__c = schemeItem.Id, Is_Active__c = true);
        insert yearlyScheme;
        Committee_Master__c master = new Committee_Master__c(First_Name__c = 'Amit', Last_Name__c = 'Sharma',
            Email__c = 'amit.sharma@test.com', Organisation_Name__c = 'IIT Delhi');
        insert master;
        Committee_Member__c member = new Committee_Member__c(Committee_Master__c = master.Id, Yearly_Schemes__c = yearlyScheme.Id);
        insert member;
        proposal = new Proposal__c(Yearly_Scheme__c = yearlyScheme.Id, Project_Title__c = 'Past interview', Proposal_Status__c = 'Draft',
            Application_Stages__c = 'Prelims');
        insert proposal;
        committee = new Proposal_Committee__c(Proposal__c = proposal.Id, Committee_Member__c = member.Id, Status__c = 'Assigned',
            Application_Stages__c = 'Prelims', Reviewer_Response__c = 'Accepted', Conflict_Status__c = 'No Conflict', I_DCM__c = false);
        insert committee;
        if (interviewStart != null) {
            insert new Interview__c(Proposal__c = proposal.Id, Start_Date_Time__c = interviewStart, End_Date_Time__c = interviewStart.addHours(1));
        }
    }

    private static String assignJson() {
        return JSON.serialize(new List<Map<String, Object>>{ new Map<String, Object>{ 'id' => committee.Id, 'iDcm' => true } });
    }

    @IsTest static void anInterviewInThePastBlocksTheAssignment() {
        setup(Datetime.now().addDays(-2));
        Boolean blocked = false;
        try {
            InterviewCommitteeListController.updateDcmRows(proposal.Id, assignJson());
        } catch (AuraHandledException e) {
            blocked = true;
        }
        System.assert(blocked, 'Expected the assignment to be blocked.');
        System.assertEquals(false, [SELECT I_DCM__c FROM Proposal_Committee__c WHERE Id = :committee.Id].I_DCM__c);
    }

    @IsTest static void anInterviewInTheFutureOrWithNoDateStillAllowsIt() {
        setup(Datetime.now().addDays(3));
        InterviewCommitteeListController.updateDcmRows(proposal.Id, assignJson());
        System.assertEquals(true, [SELECT I_DCM__c FROM Proposal_Committee__c WHERE Id = :committee.Id].I_DCM__c);
        System.assertEquals('Assigned', [SELECT DCM_Assignment_Status__c FROM Proposal__c WHERE Id = :proposal.Id].DCM_Assignment_Status__c);
    }

    @IsTest static void noInterviewDateAllowsTheAssignment() {
        setup(null);
        InterviewCommitteeListController.updateDcmRows(proposal.Id, assignJson());
        System.assertEquals(true, [SELECT I_DCM__c FROM Proposal_Committee__c WHERE Id = :committee.Id].I_DCM__c);
    }

    @IsTest static void clearingADcmIsNotBlockedForAPastInterview() {
        setup(Datetime.now().addDays(-2));
        InterviewCommitteeListController.updateDcmRows(proposal.Id,
            JSON.serialize(new List<Map<String, Object>>{ new Map<String, Object>{ 'id' => committee.Id, 'iDcm' => false } }));
        System.assertEquals(false, [SELECT I_DCM__c FROM Proposal_Committee__c WHERE Id = :committee.Id].I_DCM__c);
    }
}