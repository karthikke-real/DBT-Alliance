// Collaborative Budget Revision: year-wise amounts and the number of year columns.
@IsTest
private class CollabBudgetYearTest {

    // A proposal of a scheme lasting the given number of years, with a Team Lead PI and one Team PI.
    private static Proposal__c createProposal(Integer duration, Decimal leadYear5) {
        Scheme__c scheme = new Scheme__c();
        insert scheme;
        Scheme_Items__c item = new Scheme_Items__c(Scheme__c = scheme.Id, Duration__c = duration);
        insert item;
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture', Scheme_Items__c = item.Id);
        insert year;
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId(),
            Yearly_Scheme__c = year.Id, Project_Title__c = 'Budget year test');
        insert proposal;
        Contact lead = new Contact(FirstName = 'Lead', LastName = 'BudgetYear');
        Contact member = new Contact(FirstName = 'Member', LastName = 'BudgetYear');
        insert new List<Contact>{ lead, member };
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false,
                Internship_Training_Cost_Year_1__c = 100, Internship_Training_Cost_Year_2__c = 300,
                Faculty_Training_Cost_Year_5__c = leadYear5),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = member.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team PI', Notify_through_Email__c = false, Internship_Training_Cost_Year_1__c = 5000)
        };
        return proposal;
    }

    private static CollabBudgetRevisionCtrl.BudgetRow row(CollabBudgetRevisionCtrl.BudgetData data, String head) {
        for (CollabBudgetRevisionCtrl.BudgetSection section : data.sections) {
            for (CollabBudgetRevisionCtrl.BudgetRow item : section.rows) {
                if (item.budgetHead == head) {
                    return item;
                }
            }
        }
        return null;
    }

    private static void assertAmounts(List<Decimal> expected, List<Decimal> actual) {
        System.assertEquals(expected.size(), actual.size());
        for (Integer i = 0; i < expected.size(); i++) {
            System.assertEquals(expected[i], actual[i], 'Year ' + (i + 1));
        }
    }

    @IsTest static void theYearColumnsFollowTheSchemeDuration() {
        System.assertEquals(3, CollabBudgetRevisionCtrl.getBudgetData(createProposal(3, null).Id).yearCount);
    }

    @IsTest static void aFiveYearSchemeShowsFiveYears() {
        System.assertEquals(5, CollabBudgetRevisionCtrl.getBudgetData(createProposal(5, null).Id).yearCount);
    }

    @IsTest static void anAmountBeyondTheDurationStaysVisible() {
        System.assertEquals(5, CollabBudgetRevisionCtrl.getBudgetData(createProposal(3, 50).Id).yearCount);
    }

    @IsTest static void theYearsComeFromTheTeamLeadPiOnly() {
        CollabBudgetRevisionCtrl.BudgetData data = CollabBudgetRevisionCtrl.getBudgetData(createProposal(5, null).Id);
        CollabBudgetRevisionCtrl.BudgetRow internship = row(data, 'Internship Training');
        assertAmounts(new List<Decimal>{ 100, 300, 0, 0, 0 }, internship.yearRequested);
        System.assertEquals(400, internship.requestedAmount);
        System.assert(internship.yearApproved.isEmpty(), 'Nothing saved yet.');
        System.assertEquals(14, data.sections[0].rows.size() + data.sections[1].rows.size());
        for (CollabBudgetRevisionCtrl.BudgetSection section : data.sections) {
            for (CollabBudgetRevisionCtrl.BudgetRow item : section.rows) {
                System.assertEquals(5, item.yearRequested.size(), item.budgetHead);
            }
        }
    }

    @IsTest static void theApprovedAmountIsSplitInProportionAndSaved() {
        Proposal__c proposal = createProposal(5, null);
        CollabBudgetRevisionCtrl.BudgetData data = CollabBudgetRevisionCtrl.getBudgetData(proposal.Id);
        for (CollabBudgetRevisionCtrl.BudgetSection section : data.sections) {
            for (CollabBudgetRevisionCtrl.BudgetRow item : section.rows) {
                item.approvedAmount = item.budgetHead == 'Internship Training' ? 200 : 0;
            }
            section.totalApproved = section.sectionType == CollabBudgetRevisionCtrl.TYPE_TRANSFERABLE ? 200 : 0;
        }
        Test.startTest();
        CollabBudgetRevisionCtrl.saveBudget(proposal.Id, JSON.serialize(data.sections));
        Test.stopTest();

        Expense_Detail__c saved = [
            SELECT Requested_Year1_Amount__c, Requested_Year2_Amount__c, Approved_Year1_Amount__c, Approved_Year2_Amount__c,
                   Approved_Year3_Amount__c, Reduction_Percentage__c
            FROM Expense_Detail__c WHERE Proposal__c = :proposal.Id AND Budget_Head__c = 'Internship Training'];
        System.assertEquals(100, saved.Requested_Year1_Amount__c);
        System.assertEquals(300, saved.Requested_Year2_Amount__c);
        System.assertEquals(50, saved.Approved_Year1_Amount__c);
        System.assertEquals(150, saved.Approved_Year2_Amount__c);
        System.assertEquals(0, saved.Approved_Year3_Amount__c);
        System.assertEquals(50, saved.Reduction_Percentage__c);

        CollabBudgetRevisionCtrl.BudgetRow reloaded = row(CollabBudgetRevisionCtrl.getBudgetData(proposal.Id), 'Internship Training');
        assertAmounts(new List<Decimal>{ 50, 150, 0, 0, 0 }, reloaded.yearApproved);
    }
}