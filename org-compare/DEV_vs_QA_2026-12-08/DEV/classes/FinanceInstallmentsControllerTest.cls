// ON HOLD: Installment__c is gone; the Finance tab now reads Quarter__c. To be rewritten.
// Original test class, kept below for reference.
@IsTest
private class FinanceInstallmentsControllerTest {
}
//
// @IsTest
// private class FinanceInstallmentsControllerTest {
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
//     // An Award proposal with one installment of the given amount and date; optionally a coordinator applicant.
//     private static Installment__c createAwardProposalWithInstallment(Decimal amount, Date installmentDate, String contactLastName) {
//         Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award', Total_Approved_Amount__c = amount);
//         insert proposal;
//         if (contactLastName != null) {
//             Contact applicant = new Contact(LastName = contactLastName, Email = contactLastName.toLowerCase() + '@example.com');
//             insert applicant;
//             insert new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = applicant.Id, Is_Coordinator__c = true);
//         }
//         Yearly_Installments__c year = new Yearly_Installments__c(
//             Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = amount, Yearly_Installment_Start_Date__c = installmentDate
//         );
//         insert year;
//         Installment__c installment = new Installment__c(
//             Quarter__c = quarterFor(year, 'Q1'), Installment_Amount__c = amount, Installment_Date__c = installmentDate
//         );
//         insert installment;
//         return installment;
//     }
//
//     private static FinanceInstallmentsController.ProposalRow rowFor(Id installmentId) {
//         Id proposalId = [SELECT Quarter__r.Proposal__c FROM Installment__c WHERE Id = :installmentId].Quarter__r.Proposal__c;
//         for (FinanceInstallmentsController.ProposalRow row : FinanceInstallmentsController.getAwardProposals()) {
//             if (row.proposalId == proposalId) {
//                 return row;
//             }
//         }
//         return null;
//     }
//
//     @IsTest
//     static void onlyAwardProposalsAreListedWithTheirApplicantAndTotals() {
//         Installment__c installment = createAwardProposalWithInstallment(10000, Date.today().addDays(20), 'Applicant');
//         Proposal__c notAwarded = new Proposal__c(Proposal_Status__c = 'Interview');
//         insert notAwarded;
//
//         List<FinanceInstallmentsController.ProposalRow> rows = FinanceInstallmentsController.getAwardProposals();
//         for (FinanceInstallmentsController.ProposalRow row : rows) {
//             Assert.areNotEqual(notAwarded.Id, row.proposalId, 'Only Award proposals belong in the list.');
//         }
//
//         FinanceInstallmentsController.ProposalRow row = rowFor(installment.Id);
//         Assert.isNotNull(row);
//         Assert.areEqual('Applicant', row.applicantName);
//         Assert.areEqual(10000, row.totalApprovedAmount);
//         Assert.isTrue(row.hasSchedule);
//         Assert.areEqual(1, row.installmentCount);
//         Assert.areEqual(10000, row.scheduledAmount);
//         Assert.areEqual(0, row.paidAmount);
//         Assert.areEqual(10000, row.balanceAmount);
//         Assert.areEqual(Date.today().addDays(20), row.nextDueDate);
//         Assert.areEqual('Not Paid', row.paymentStatus);
//     }
//
//     @IsTest
//     static void aProposalWithoutAScheduleSaysSo() {
//         Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award', Total_Approved_Amount__c = 5000);
//         insert proposal;
//
//         FinanceInstallmentsController.ProposalRow found;
//         for (FinanceInstallmentsController.ProposalRow row : FinanceInstallmentsController.getAwardProposals()) {
//             if (row.proposalId == proposal.Id) {
//                 found = row;
//             }
//         }
//         Assert.isNotNull(found);
//         Assert.isFalse(found.hasSchedule);
//         Assert.areEqual('No schedule yet', found.paymentStatus);
//         Assert.isNull(found.nextDueDate);
//     }
//
//     @IsTest
//     static void thePaymentStatusFollowsThePayments() {
//         Installment__c overdue = createAwardProposalWithInstallment(10000, Date.today().addDays(-10), 'Late');
//         Installment__c partial = createAwardProposalWithInstallment(10000, Date.today().addDays(10), 'Partial');
//         Installment__c inFlight = createAwardProposalWithInstallment(10000, Date.today().addDays(10), 'Flight');
//         Installment__c paid = createAwardProposalWithInstallment(10000, Date.today().addDays(10), 'Done');
//
//         insert new List<Payments__c>{
//             new Payments__c(Installment__c = partial.Id, Amount__c = 4000, Status__c = 'Success', Payment_Date__c = Datetime.now()),
//             new Payments__c(Installment__c = inFlight.Id, Amount__c = 10000, Status__c = 'In Progress', Payment_Date__c = Datetime.now()),
//             new Payments__c(Installment__c = paid.Id, Amount__c = 10000, Status__c = 'Success', Payment_Date__c = Datetime.now())
//         };
//
//         Assert.areEqual('Overdue', rowFor(overdue.Id).paymentStatus);
//         FinanceInstallmentsController.ProposalRow partialRow = rowFor(partial.Id);
//         Assert.areEqual('Partially Paid', partialRow.paymentStatus);
//         Assert.areEqual(4000, partialRow.paidAmount);
//         Assert.areEqual(6000, partialRow.balanceAmount);
//         Assert.areEqual('In Progress', rowFor(inFlight.Id).paymentStatus);
//         Assert.areEqual(10000, rowFor(inFlight.Id).inProcessAmount);
//         FinanceInstallmentsController.ProposalRow paidRow = rowFor(paid.Id);
//         Assert.areEqual('Paid', paidRow.paymentStatus);
//         Assert.isNull(paidRow.nextDueDate, 'Nothing left due.');
//     }
// }