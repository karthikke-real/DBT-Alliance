// Budget Revision "Save" (Fellowship and Collaborative) stamps Pre_Award_Budget_Revision_Date__c with today.
@IsTest
private class BudgetRevisionDateTest {

    private static Id createProposal(String recordType) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Project_Title__c = 'Budget revision date test');
        insert proposal;
        return proposal.Id;
    }

    private static Proposal__c reload(Id proposalId) {
        return [SELECT Pre_Award_Budget_Revision_Date__c, Budget_Revision_Status__c FROM Proposal__c WHERE Id = :proposalId];
    }

    @IsTest static void fellowshipSaveStoresToday() {
        Id proposalId = createProposal('Early_Career_Fellowship_Basic_ECF');
        System.assertEquals(null, reload(proposalId).Pre_Award_Budget_Revision_Date__c);
        ProposalBudgetRevisionController.saveBudget(proposalId, '[]');
        System.assertEquals(Date.today(), reload(proposalId).Pre_Award_Budget_Revision_Date__c);
        System.assertEquals('Submitted', reload(proposalId).Budget_Revision_Status__c);
    }

    @IsTest static void collaborativeSaveStoresToday() {
        Id proposalId = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        CollabBudgetRevisionCtrl.saveBudget(proposalId, '[]');
        System.assertEquals(Date.today(), reload(proposalId).Pre_Award_Budget_Revision_Date__c);
        System.assertEquals('Submitted', reload(proposalId).Budget_Revision_Status__c);
    }

    @IsTest static void aLaterSaveReplacesAnOlderDate() {
        Id proposalId = createProposal('Early_Career_Fellowship_Basic_ECF');
        update new Proposal__c(Id = proposalId, Pre_Award_Budget_Revision_Date__c = Date.today().addDays(-30));
        ProposalBudgetRevisionController.saveBudget(proposalId, '[]');
        System.assertEquals(Date.today(), reload(proposalId).Pre_Award_Budget_Revision_Date__c);
    }
}