@IsTest
private class CollabBudgetRevisionCtrlTest {

    private static CollabBudgetRevisionCtrl.BudgetRow row(Id expenseId, String head, Decimal req, Decimal appr, String reason) {
        CollabBudgetRevisionCtrl.BudgetRow r = new CollabBudgetRevisionCtrl.BudgetRow();
        r.expenseId = expenseId;
        r.budgetHead = head;
        r.requestedAmount = req;
        r.approvedAmount = appr;
        r.reason = reason;
        return r;
    }

    private static CollabBudgetRevisionCtrl.BudgetSection section(String type, List<CollabBudgetRevisionCtrl.BudgetRow> rows, Decimal requested, Decimal approved, String reason) {
        CollabBudgetRevisionCtrl.BudgetSection s = new CollabBudgetRevisionCtrl.BudgetSection();
        s.sectionType = type;
        s.rows = rows;
        s.totalRequested = requested;
        s.totalApproved = approved;
        s.totalReason = reason;
        return s;
    }

    @IsTest
    static void getBudgetData_hostSalaryIsSummedOverAllApas_andTrainingHeadsComeFromCoordinator() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = prop.Id, PI_Role__c = 'Team Lead PI', IA_Salary_Year1__c = 100, Personal_Salary_Year2__c = 50,
                Internship_Training_Cost_Year_1__c = 10, Faculty_Training_Cost_Year_2__c = 20),
            new Applicant_Proposal_Association__c(Proposal__c = prop.Id, IA_Salary_Year3__c = 25)
        };

        CollabBudgetRevisionCtrl.BudgetData data = CollabBudgetRevisionCtrl.getBudgetData(prop.Id);
        System.assertEquals(true, data.hasCoordinator);
        System.assertEquals(2, data.sections.size());

        CollabBudgetRevisionCtrl.BudgetSection transferable = data.sections[0];
        System.assertEquals('Transferable', transferable.sectionType);
        System.assertEquals(13, transferable.rows.size());
        System.assertEquals('Internship Training', transferable.rows[11].budgetHead);
        System.assertEquals(10, transferable.rows[11].requestedAmount);
        System.assertEquals('Faculty Training', transferable.rows[12].budgetHead);
        System.assertEquals(20, transferable.rows[12].requestedAmount);
        System.assertEquals(30, transferable.totalRequested);

        CollabBudgetRevisionCtrl.BudgetSection ringFenced = data.sections[1];
        System.assertEquals('Ring Fenced', ringFenced.sectionType);
        System.assertEquals(1, ringFenced.rows.size());
        System.assertEquals('Host Institution Salary', ringFenced.rows[0].budgetHead);
        System.assertEquals(175, ringFenced.rows[0].requestedAmount);
        System.assertEquals(175, ringFenced.totalRequested);
    }

    @IsTest
    static void saveBudget_storesInTheSamePlacesAndUpdatesWithoutDuplicates() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        insert new Applicant_Proposal_Association__c(Proposal__c = prop.Id, PI_Role__c = 'Team Lead PI');

        String payload = JSON.serialize(new List<CollabBudgetRevisionCtrl.BudgetSection>{
            section('Transferable', new List<CollabBudgetRevisionCtrl.BudgetRow>{ row(null, 'Internship Training', 500, 400, 'Trimmed') }, 500, 400, 'Overall'),
            section('Ring Fenced', new List<CollabBudgetRevisionCtrl.BudgetRow>{ row(null, 'Host Institution Salary', 900, 800, 'Ring') }, 900, 800, 'Ring reason')
        });
        CollabBudgetRevisionCtrl.saveBudget(prop.Id, payload);

        System.assertEquals(2, [SELECT COUNT() FROM Expense_Detail__c WHERE Proposal__c = :prop.Id]);
        Proposal__c reloaded = [SELECT Total_Transfer_Approved_Amount__c, Total_Ring_Fenced_Approved_Amount__c, Total_Ring_Fenced_Requested_Amount__c,
            Total_Approved_Amount__c, Reason_for_Ring_Fenced_Approved_Amount__c FROM Proposal__c WHERE Id = :prop.Id];
        System.assertEquals(400, reloaded.Total_Transfer_Approved_Amount__c);
        System.assertEquals(800, reloaded.Total_Ring_Fenced_Approved_Amount__c);
        System.assertEquals(900, reloaded.Total_Ring_Fenced_Requested_Amount__c);
        System.assertEquals(1200, reloaded.Total_Approved_Amount__c);
        System.assertEquals('Ring reason', reloaded.Reason_for_Ring_Fenced_Approved_Amount__c);

        // Saved values come back, and a second save updates the same rows.
        CollabBudgetRevisionCtrl.BudgetData data = CollabBudgetRevisionCtrl.getBudgetData(prop.Id);
        System.assertEquals(400, data.sections[0].rows[11].approvedAmount);
        System.assertEquals('Trimmed', data.sections[0].rows[11].reason);
        System.assertEquals('Ring', data.sections[1].rows[0].reason);
        String second = JSON.serialize(new List<CollabBudgetRevisionCtrl.BudgetSection>{
            section('Transferable', new List<CollabBudgetRevisionCtrl.BudgetRow>{ row(data.sections[0].rows[11].expenseId, 'Internship Training', 500, 300, 'Again') }, 500, 300, 'Overall'),
            section('Ring Fenced', new List<CollabBudgetRevisionCtrl.BudgetRow>{ row(data.sections[1].rows[0].expenseId, 'Host Institution Salary', 900, 700, 'Ring') }, 900, 700, 'Ring reason')
        });
        CollabBudgetRevisionCtrl.saveBudget(prop.Id, second);
        System.assertEquals(2, [SELECT COUNT() FROM Expense_Detail__c WHERE Proposal__c = :prop.Id]);
        System.assertEquals(300, [SELECT Approved_Amount__c FROM Expense_Detail__c WHERE Proposal__c = :prop.Id AND Type__c = 'Transferable'].Approved_Amount__c);
    }

    @IsTest
    static void saveBudget_approvedAboveRequested_throws() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        String payload = JSON.serialize(new List<CollabBudgetRevisionCtrl.BudgetSection>{
            section('Ring Fenced', new List<CollabBudgetRevisionCtrl.BudgetRow>{ row(null, 'Host Institution Salary', 100, 200, null) }, 100, 200, null)
        });
        try {
            CollabBudgetRevisionCtrl.saveBudget(prop.Id, payload);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals(0, [SELECT COUNT() FROM Expense_Detail__c WHERE Proposal__c = :prop.Id]);
        }
    }

    @IsTest
    static void getBudgetData_withoutCoordinator_returnsEmpty() {
        Proposal__c prop = new Proposal__c();
        insert prop;
        CollabBudgetRevisionCtrl.BudgetData data = CollabBudgetRevisionCtrl.getBudgetData(prop.Id);
        System.assertEquals(false, data.hasCoordinator);
        System.assert(data.sections.isEmpty());
    }
}