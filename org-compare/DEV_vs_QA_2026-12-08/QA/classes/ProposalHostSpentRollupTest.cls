@IsTest
private class ProposalHostSpentRollupTest {

    private static Quarter__c quarter;
    private static Proposal__c proposal;

    private static void setup() {
        proposal = new Proposal__c();
        insert proposal;
        Yearly_Installments__c year = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 10000,
            Yearly_Installment_Start_Date__c = Date.today().addMonths(-1)
        );
        insert year;
        quarter = new Quarter__c(
            Yearly_Installment__c = year.Id, Proposal__c = proposal.Id, Quarter_Number__c = 1, Status__c = 'Active',
            Period_Start_Date__c = Date.today().addMonths(-1), Period_End_Date__c = Date.today().addMonths(2)
        );
        insert quarter;
    }

    private static Proposal__c reload() {
        return [
            SELECT Overall_Spent_Access_Charges_Host__c, Overall_Spent_Staff_Host__c, Overall_Spent_Equipment_Host__c
            FROM Proposal__c WHERE Id = :proposal.Id
        ];
    }

    @IsTest
    static void hostExpensesAreSummedByBudgetHead() {
        setup();
        insert new List<Expense__c>{
            new Expense__c(Proposal__c = proposal.Id, Quarter__c = quarter.Id, Amount_INR__c = 100, Budget_Head__c = 'Access Charges', Type__c = 'Host'),
            new Expense__c(Proposal__c = proposal.Id, Quarter__c = quarter.Id, Amount_INR__c = 50, Budget_Head__c = 'Access Charges', Type__c = 'Host'),
            new Expense__c(Proposal__c = proposal.Id, Quarter__c = quarter.Id, Amount_INR__c = 999, Budget_Head__c = 'Access Charges', Type__c = 'Applicant'),
            new Expense__c(Proposal__c = proposal.Id, Quarter__c = quarter.Id, Amount_INR__c = 7, Budget_Head__c = 'Equipment', Type__c = 'Host')
        };
        Proposal__c row = reload();
        System.assertEquals(150, row.Overall_Spent_Access_Charges_Host__c, 'Applicant expenses must not count.');
        System.assertEquals(7, row.Overall_Spent_Equipment_Host__c);
    }

    @IsTest
    static void updateAndDeleteRecalculate() {
        setup();
        Expense__c exp = new Expense__c(
            Proposal__c = proposal.Id, Quarter__c = quarter.Id, Amount_INR__c = 100, Budget_Head__c = 'Equipment', Type__c = 'Host'
        );
        insert exp;
        System.assertEquals(100, reload().Overall_Spent_Equipment_Host__c);
        update new Expense__c(Id = exp.Id, Amount_INR__c = 40);
        System.assertEquals(40, reload().Overall_Spent_Equipment_Host__c);
        delete exp;
        System.assertEquals(0, reload().Overall_Spent_Equipment_Host__c == null ? 0 : reload().Overall_Spent_Equipment_Host__c);
    }

    @IsTest
    static void backfillFillsExistingProposals() {
        setup();
        insert new Expense__c(
            Proposal__c = proposal.Id, Quarter__c = quarter.Id, Amount_INR__c = 25, Budget_Head__c = 'Equipment', Type__c = 'Host'
        );
        Test.startTest();
        Database.executeBatch(new ProposalHostSpentBackfillBatch(), 50);
        Test.stopTest();
        System.assertEquals(25, reload().Overall_Spent_Equipment_Host__c);
    }
}