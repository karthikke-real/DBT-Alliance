@IsTest
private class ProposalBudgetRevisionControllerTest {

    private static ProposalBudgetRevisionController.BudgetRow row(Id expenseId, String head, Decimal req, Decimal appr, String reason) {
        ProposalBudgetRevisionController.BudgetRow r = new ProposalBudgetRevisionController.BudgetRow();
        r.expenseId = expenseId;
        r.budgetHead = head;
        r.requestedAmount = req;
        r.approvedAmount = appr;
        r.reason = reason;
        return r;
    }

    private static ProposalBudgetRevisionController.BudgetSection section(String type, List<ProposalBudgetRevisionController.BudgetRow> rows, Decimal requested, Decimal approved, String reason) {
        ProposalBudgetRevisionController.BudgetSection s = new ProposalBudgetRevisionController.BudgetSection();
        s.sectionType = type;
        s.rows = rows;
        s.totalRequested = requested;
        s.totalApproved = approved;
        s.totalReason = reason;
        return s;
    }

    private static String payload(Id transferableId, Decimal transferableApproved, Id ringFencedId) {
        return JSON.serialize(new List<ProposalBudgetRevisionController.BudgetSection>{
            section('Transferable',
                new List<ProposalBudgetRevisionController.BudgetRow>{ row(transferableId, 'Staff', 1800000, transferableApproved, 'Capped') },
                1800000, transferableApproved, 'Overall'),
            section('Ring Fenced',
                new List<ProposalBudgetRevisionController.BudgetRow>{ row(ringFencedId, 'WOHI Allowance', 500, 400, 'Trimmed') },
                500, 400, 'Ring reason')
        });
    }

    private static Map<String, Expense_Detail__c> savedByType(Id proposalId) {
        Map<String, Expense_Detail__c> byType = new Map<String, Expense_Detail__c>();
        for (Expense_Detail__c ed : [SELECT Id, Type__c, Approved_Amount__c FROM Expense_Detail__c WHERE Proposal__c = :proposalId]) {
            byType.put(ed.Type__c, ed);
        }
        return byType;
    }

    @IsTest
    static void saveBudget_storesBothTypesAndUpdatesWithoutDuplicates() {
        Proposal__c prop = new Proposal__c();
        insert prop;

        ProposalBudgetRevisionController.saveBudget(prop.Id, payload(null, 1500000, null));

        Map<String, Expense_Detail__c> byType = savedByType(prop.Id);
        System.assertEquals(2, byType.size());
        System.assertEquals(400, byType.get('Ring Fenced').Approved_Amount__c);
        System.assertEquals(1500000, byType.get('Transferable').Approved_Amount__c);

        Proposal__c reloaded = [SELECT Total_Transfer_Approved_Amount__c, Total_Ring_Fenced_Approved_Amount__c, Reason_for_Ring_Fenced_Approved_Amount__c FROM Proposal__c WHERE Id = :prop.Id];
        System.assertEquals(1500000, reloaded.Total_Transfer_Approved_Amount__c);
        System.assertEquals(400, reloaded.Total_Ring_Fenced_Approved_Amount__c);
        System.assertEquals(1500400, [SELECT Total_Approved_Amount__c FROM Proposal__c WHERE Id = :prop.Id].Total_Approved_Amount__c);
        System.assertEquals('Ring reason', reloaded.Reason_for_Ring_Fenced_Approved_Amount__c);

        ProposalBudgetRevisionController.saveBudget(prop.Id, payload(byType.get('Transferable').Id, 1400000, byType.get('Ring Fenced').Id));
        System.assertEquals(2, [SELECT COUNT() FROM Expense_Detail__c WHERE Proposal__c = :prop.Id]);
        System.assertEquals(1400000, savedByType(prop.Id).get('Transferable').Approved_Amount__c);
    }

    @IsTest
    static void saveBudget_approvedAboveRequested_throws() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        String json = JSON.serialize(new List<ProposalBudgetRevisionController.BudgetSection>{
            section('Ring Fenced', new List<ProposalBudgetRevisionController.BudgetRow>{ row(null, 'IA Salary', 100, 200, null) }, 100, 200, null)
        });
        try {
            ProposalBudgetRevisionController.saveBudget(prop.Id, json);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals(0, [SELECT COUNT() FROM Expense_Detail__c WHERE Proposal__c = :prop.Id]);
        }
    }

    @IsTest
    static void saveBudget_removesLegacyRowsWithoutType() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        Expense_Detail__c legacy = new Expense_Detail__c(Proposal__c = prop.Id, Budget_Head__c = 'WOHI Allowance', Requested_Amount__c = 5, Approved_Amount__c = 5);
        insert legacy;

        ProposalBudgetRevisionController.saveBudget(prop.Id, payload(null, 1500000, null));

        System.assertEquals(0, [SELECT COUNT() FROM Expense_Detail__c WHERE Id = :legacy.Id]);
    }

    @IsTest
    static void getBudgetData_withCoordinator_returnsBothSectionsAndSavedValues() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        insert new Applicant_Proposal_Association__c(Proposal__c = prop.Id, Is_Coordinator__c = true);

        ProposalBudgetRevisionController.BudgetData data = ProposalBudgetRevisionController.getBudgetData(prop.Id);
        System.assertEquals(true, data.hasCoordinator);
        System.assertEquals(2, data.sections.size());
        System.assertEquals('Transferable', data.sections[0].sectionType);
        System.assertEquals(11, data.sections[0].rows.size());
        System.assertEquals('Ring Fenced', data.sections[1].sectionType);
        System.assertEquals(4, data.sections[1].rows.size());

        ProposalBudgetRevisionController.saveBudget(prop.Id, payload(null, 500, null));

        data = ProposalBudgetRevisionController.getBudgetData(prop.Id);
        System.assertEquals(500, data.sections[0].rows[0].approvedAmount);
        System.assertEquals('Capped', data.sections[0].rows[0].reason);
        System.assertEquals(500, data.sections[0].totalApproved);
        System.assertEquals(400, data.sections[1].rows[0].approvedAmount);
        System.assertEquals('Ring reason', data.sections[1].totalReason);
    }

    @IsTest
    static void getBudgetData_withoutCoordinator_returnsEmpty() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        ProposalBudgetRevisionController.BudgetData data = ProposalBudgetRevisionController.getBudgetData(prop.Id);
        System.assertEquals(false, data.hasCoordinator);
        System.assert(data.sections.isEmpty());
    }
}