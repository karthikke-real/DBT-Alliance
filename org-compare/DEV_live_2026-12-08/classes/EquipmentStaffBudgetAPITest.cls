@IsTest
private class EquipmentStaffBudgetAPITest {

    private static Applicant_Proposal_Association__c createApa() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Equipment and staff API');
        insert proposal;
        Contact applicant = new Contact(LastName = 'Budget Applicant', Email = 'budget.applicant@example.invalid');
        insert applicant;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = applicant.Id, Type__c = 'Applicant', Notify_through_Email__c = false);
        insert apa;
        return apa;
    }

    private static EquipmentStaffBudgetAPI.ResponseWrapper callApi(String apaId) {
        RestRequest request = new RestRequest();
        request.httpMethod = 'GET';
        if (apaId != null) {
            request.params.put('apaId', apaId);
        }
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return EquipmentStaffBudgetAPI.getEquipmentStaffBudget();
    }

    private static Id staffBudgetRecordType(String developerName) {
        return Staff_Budget__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(developerName).getRecordTypeId();
    }

    @IsTest static void returnsEquipmentAndStaffSeparately() {
        Applicant_Proposal_Association__c apa = createApa();
        insert new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'Microscope',
            Cost_per_Item__c = 1000, Quantity__c = 2);
        insert new List<Staff_Budget__c>{
            new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, RecordTypeId = staffBudgetRecordType('Staff'),
                Year_1__c = 500, Start_Date__c = Date.today(), End_Date__c = Date.today().addDays(30)),
            // another record type: must not be returned
            new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id,
                RecordTypeId = staffBudgetRecordType('Access_Charges'), Year_1__c = 99)
        };
        insert new List<Expense_Detail__c>{
            new Expense_Detail__c(Proposal__c = apa.Proposal__c, Budget_Head__c = 'Equipment', Approved_Amount__c = 2000),
            new Expense_Detail__c(Proposal__c = apa.Proposal__c, Budget_Head__c = 'Staff', Approved_Amount__c = 500),
            // another head: must not be returned
            new Expense_Detail__c(Proposal__c = apa.Proposal__c, Budget_Head__c = 'IA Salary', Approved_Amount__c = 1)
        };

        EquipmentStaffBudgetAPI.ResponseWrapper result = callApi(apa.Id);

        System.assertEquals(true, result.success, result.message);
        System.assertEquals(apa.Proposal__c, result.proposalId);
        // calculated fields of the Proposal, so compared with what the Proposal holds
        Proposal__c savedProposal = [SELECT Overall_Spent_Equipment__c, Overall_Spent_Staff__c FROM Proposal__c WHERE Id = :apa.Proposal__c];
        System.assertEquals(savedProposal.Overall_Spent_Equipment__c, result.equipment.overallSpent);
        System.assertEquals(savedProposal.Overall_Spent_Staff__c, result.staffBudget.overallSpent);
        System.assertEquals(1, result.equipment.records.size());
        System.assertEquals('Microscope', result.equipment.records[0].equipmentName);
        System.assertEquals(1000, result.equipment.records[0].costPerItem);
        System.assertEquals(1, result.equipment.expenseDetails.size());
        System.assertEquals('Equipment', result.equipment.expenseDetails[0].budgetHead);
        System.assertEquals(1, result.staffBudget.records.size());
        System.assertEquals(500, result.staffBudget.records[0].year1);
        System.assertEquals(Date.today(), result.staffBudget.records[0].startDate);
        System.assertEquals(1, result.staffBudget.expenseDetails.size());
        System.assertEquals('Staff', result.staffBudget.expenseDetails[0].budgetHead);
    }

    @IsTest static void returnsEmptyListsWhenThereIsNoData() {
        EquipmentStaffBudgetAPI.ResponseWrapper result = callApi(createApa().Id);

        System.assertEquals(true, result.success, result.message);
        System.assertEquals(0, result.equipment.records.size());
        System.assertEquals(0, result.equipment.expenseDetails.size());
        System.assertEquals(0, result.staffBudget.records.size());
        System.assertEquals(0, result.staffBudget.expenseDetails.size());
    }

    @IsTest static void failsWithoutAValidApa() {
        System.assertEquals(false, callApi(null).success);
        System.assertEquals(false, callApi('not-an-id').success);
        Applicant_Proposal_Association__c apa = createApa();
        Id apaId = apa.Id;
        delete apa;
        System.assertEquals(false, callApi(apaId).success);
    }
}