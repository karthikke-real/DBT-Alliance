// A Yearly Installment moved to another Proposal takes its spent totals with it - see ProposalHostSpentRollup.
trigger YearlyInstallmentHostSpentTrigger on Yearly_Installments__c (after update) {
    ProposalHostSpentRollup.onYearlyInstallmentsChange(Trigger.new, Trigger.oldMap);
}