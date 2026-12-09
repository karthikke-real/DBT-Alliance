@IsTest
private class TrainingBudgetRollupHandlerTest {

    private static Applicant_Proposal_Association__c createApa(String lastName) {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c = year.Id);
        insert proposal;
        Contact contact = new Contact(LastName = lastName);
        insert contact;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = contact.Id, Type__c = 'Applicant'
        );
        insert apa;
        return apa;
    }

    private static Training_Budget__c row(Id apaId, String type, String year, Decimal cost) {
        return new Training_Budget__c(
            Applicant_Proposal_Association__c = apaId, Training_Type__c = type, Year_of_Grant__c = year, Total_Cost__c = cost
        );
    }

    private static Applicant_Proposal_Association__c reload(Id apaId) {
        return [
            SELECT Internship_Training_Cost_Year_1__c, Internship_Training_Cost_Year_2__c, Internship_Training_Cost_Year_3__c,
                   Internship_Training_Cost_Year_4__c, Internship_Training_Cost_Year_5__c,
                   Faculty_Training_Cost_Year_1__c, Faculty_Training_Cost_Year_2__c, Faculty_Training_Cost_Year_3__c,
                   Faculty_Training_Cost_Year_4__c, Faculty_Training_Cost_Year_5__c
            FROM Applicant_Proposal_Association__c WHERE Id = :apaId
        ];
    }

    @IsTest static void rollsUpByTrainingTypeAndYear() {
        Applicant_Proposal_Association__c apa = createApa('RollupA');
        Applicant_Proposal_Association__c other = createApa('RollupB');

        Test.startTest();
        insert new List<Training_Budget__c>{
            row(apa.Id, 'Internship', '1', 1000),
            row(apa.Id, 'Internship', '1', 250),         // same bucket - summed
            row(apa.Id, 'Internship', '2', 500),
            row(apa.Id, 'Faculty Training', '1', 70),
            row(apa.Id, 'Faculty Training', '5', 900),
            row(other.Id, 'Internship', '1', 123)        // a different parent is not mixed in
        };
        Test.stopTest();

        Applicant_Proposal_Association__c result = reload(apa.Id);
        System.assertEquals(1250, result.Internship_Training_Cost_Year_1__c);
        System.assertEquals(500, result.Internship_Training_Cost_Year_2__c);
        System.assertEquals(0, result.Internship_Training_Cost_Year_3__c);
        System.assertEquals(0, result.Internship_Training_Cost_Year_5__c);
        System.assertEquals(70, result.Faculty_Training_Cost_Year_1__c);
        System.assertEquals(0, result.Faculty_Training_Cost_Year_2__c);
        System.assertEquals(900, result.Faculty_Training_Cost_Year_5__c);
        System.assertEquals(123, reload(other.Id).Internship_Training_Cost_Year_1__c);
        System.assertEquals(0, reload(other.Id).Faculty_Training_Cost_Year_1__c);
    }

    @IsTest static void followsUpdatesDeletesAndUndeletes() {
        Applicant_Proposal_Association__c apa = createApa('RollupC');
        Training_Budget__c first = row(apa.Id, 'Internship', '3', 400);
        Training_Budget__c second = row(apa.Id, 'Internship', '3', 100);
        insert new List<Training_Budget__c>{ first, second };
        System.assertEquals(500, reload(apa.Id).Internship_Training_Cost_Year_3__c);

        // cost changed
        update new Training_Budget__c(Id = first.Id, Total_Cost__c = 450);
        System.assertEquals(550, reload(apa.Id).Internship_Training_Cost_Year_3__c);

        // moved to another type / year bucket
        update new Training_Budget__c(Id = second.Id, Training_Type__c = 'Faculty Training', Year_of_Grant__c = '4');
        System.assertEquals(450, reload(apa.Id).Internship_Training_Cost_Year_3__c);
        System.assertEquals(100, reload(apa.Id).Faculty_Training_Cost_Year_4__c);

        // deleted, then restored
        delete first;
        System.assertEquals(0, reload(apa.Id).Internship_Training_Cost_Year_3__c);
        undelete first;
        System.assertEquals(450, reload(apa.Id).Internship_Training_Cost_Year_3__c);
    }

    @IsTest static void ignoresRowsWithoutAParentOrCostAndHandlesEmptyInput() {
        TrainingBudgetRollupHandler.recalculate(null);
        TrainingBudgetRollupHandler.recalculate(new Set<Id>());
        TrainingBudgetRollupHandler.recalculateFor(null, null);

        Applicant_Proposal_Association__c apa = createApa('RollupD');
        insert row(apa.Id, 'Internship', '1', null);   // no cost - contributes nothing
        System.assertEquals(0, reload(apa.Id).Internship_Training_Cost_Year_1__c);
    }
}