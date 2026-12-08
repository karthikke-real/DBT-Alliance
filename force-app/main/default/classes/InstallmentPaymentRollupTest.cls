// ON HOLD: Installment__c and its roll-ups are gone; Quarter__c rolls up Payments__c now. To be rewritten.
// Original test class, kept below for reference.
@IsTest
private class InstallmentPaymentRollupTest {
}
//
// @IsTest
// private class InstallmentPaymentRollupTest {
//
//     // Installment__c is a child of Quarter__c: a Quarter spanning the given Yearly Installment's year.
//     private static Id quarterFor(Yearly_Installments__c year, String fyQuarter) {
//         Quarter__c quarter = new Quarter__c(
//             Yearly_Installment__c = year.Id, Proposal__c = year.Proposal__c, Quarter_Number__c = 1,
//             FY_Quarter__c = fyQuarter, Financial_Year__c = fyQuarter == null ? null : '2026-27',
//             Period_Start_Date__c = year.Yearly_Installment_Start_Date__c,
//             Period_End_Date__c = year.Yearly_Installment_Start_Date__c.addYears(1).addDays(-1)
//         );
//         insert quarter;
//         return quarter.Id;
//     }
//
//     // One installment of 10,000 due in the past (so "Overdue" can be tested) under a minimal proposal schedule.
//     private static Installment__c createInstallment(Date installmentDate) {
//         Proposal__c proposal = new Proposal__c();
//         insert proposal;
//         Yearly_Installments__c year = new Yearly_Installments__c(
//             Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 10000, Yearly_Installment_Start_Date__c = installmentDate
//         );
//         insert year;
//         Installment__c installment = new Installment__c(
//             Quarter__c = quarterFor(year, 'Q1'), Installment_Amount__c = 10000, Installment_Date__c = installmentDate
//         );
//         insert installment;
//         return installment;
//     }
//
//     private static Installment__c reload(Id installmentId) {
//         return [
//             SELECT Total_Paid_Amount__c, Payment_In_Process_Amount__c, Successful_Payments_Count__c, Failed_Payments_Count__c,
//                    Last_Payment_Date__c, Balance_Amount__c, Payment_Status__c
//             FROM Installment__c WHERE Id = :installmentId
//         ];
//     }
//
//     private static Payments__c payment(Id installmentId, Decimal amount, String status, Datetime paidOn) {
//         return new Payments__c(Installment__c = installmentId, Amount__c = amount, Status__c = status, Payment_Date__c = paidOn);
//     }
//
//     @IsTest
//     static void noPaymentsMeansNotPaidOrOverdue() {
//         Installment__c future = createInstallment(Date.today().addDays(30));
//         Installment__c past = createInstallment(Date.today().addDays(-30));
//
//         Installment__c futureRow = reload(future.Id);
//         Assert.areEqual('Not Paid', futureRow.Payment_Status__c);
//         Assert.areEqual(10000, futureRow.Balance_Amount__c);
//         Assert.areEqual(0, futureRow.Total_Paid_Amount__c);
//         Assert.areEqual('Overdue', reload(past.Id).Payment_Status__c, 'Due date passed and nothing paid or in process.');
//     }
//
//     @IsTest
//     static void onlySuccessfulPaymentsCountAsPaid() {
//         Installment__c installment = createInstallment(Date.today().addDays(-5));
//         Datetime older = Datetime.now().addDays(-3);
//         Datetime newer = Datetime.now().addDays(-1);
//         insert new List<Payments__c>{
//             payment(installment.Id, 4000, 'Success', older),
//             payment(installment.Id, 1000, 'Success', newer),
//             payment(installment.Id, 2500, 'Pending', newer),
//             payment(installment.Id, 500, 'In Progress', newer),
//             payment(installment.Id, 3000, 'Failed', newer)
//         };
//
//         Installment__c row = reload(installment.Id);
//         Assert.areEqual(5000, row.Total_Paid_Amount__c, 'Only Success counts as paid.');
//         Assert.areEqual(3000, row.Payment_In_Process_Amount__c, 'Pending + In Progress = in process.');
//         Assert.areEqual(2, row.Successful_Payments_Count__c);
//         Assert.areEqual(1, row.Failed_Payments_Count__c);
//         Assert.areEqual(newer, row.Last_Payment_Date__c, 'Latest successful payment date.');
//         Assert.areEqual(5000, row.Balance_Amount__c);
//         Assert.areEqual('Partially Paid', row.Payment_Status__c);
//     }
//
//     @IsTest
//     static void statusMovesFromInProgressToPaidAndBalanceReachesZero() {
//         Installment__c installment = createInstallment(Date.today().addDays(10));
//         Payments__c inFlight = payment(installment.Id, 10000, 'In Progress', Datetime.now());
//         insert inFlight;
//         Assert.areEqual('In Progress', reload(installment.Id).Payment_Status__c, 'Nothing paid yet, 10,000 in flight.');
//
//         update new Payments__c(Id = inFlight.Id, Status__c = 'Success');
//
//         Installment__c row = reload(installment.Id);
//         Assert.areEqual('Paid', row.Payment_Status__c);
//         Assert.areEqual(0, row.Balance_Amount__c);
//         Assert.areEqual(0, row.Payment_In_Process_Amount__c);
//     }
// }