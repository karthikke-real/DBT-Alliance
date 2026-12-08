public with sharing class MonthlySalaryStatementController {

    public class ExpenseWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String expenseName;
        @AuraEnabled public Date expenseDate;
        @AuraEnabled public String expenseMonth;
        @AuraEnabled public Integer monthNumber;
        @AuraEnabled public Integer expenseYear;

        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalName;

        @AuraEnabled public Decimal employerContribution;
        @AuraEnabled public Decimal leaveEncashment;
        @AuraEnabled public Decimal ltc;
        @AuraEnabled public Decimal otherBenefits;
        @AuraEnabled public Decimal totalDeduction;
    }

    @AuraEnabled(cacheable=true)
    public static List<ExpenseWrapper> getExpenses(
        Date createdFrom,
        Date createdTo
    ) {

        if (createdFrom != null &&
            createdTo != null &&
            createdFrom > createdTo) {

            throw new AuraHandledException(
                'Start Date cannot be greater than End Date.'
            );
        }

        Map<String, Object> bindValues =
            new Map<String, Object>();

        List<String> conditions = new List<String>();

        if (createdFrom != null) {

            DateTime fromDateTime = DateTime.newInstance(
                createdFrom,
                Time.newInstance(0, 0, 0, 0)
            );

            conditions.add('CreatedDate >= :fromDateTime');
            bindValues.put('fromDateTime', fromDateTime);
        }

        if (createdTo != null) {

            DateTime toDateTimeExclusive = DateTime.newInstance(
                createdTo.addDays(1),
                Time.newInstance(0, 0, 0, 0)
            );

            conditions.add(
                'CreatedDate < :toDateTimeExclusive'
            );

            bindValues.put(
                'toDateTimeExclusive',
                toDateTimeExclusive
            );
        }

        String query =
            'SELECT Id, Name, Expense_Date__c, ' +
            'Employer_Contribution_NPS_PF__c, ' +
            'Leave_Encashment__c, LTC__c, ' +
            'Other_Irregular_Benefits__c, Amount_INR__c, ' +
            'Proposal__c, Proposal__r.Name, CreatedDate ' +
            'FROM Expense__c ';

        if (!conditions.isEmpty()) {
            query += ' WHERE ' +
                String.join(conditions, ' AND ');
        }

        query +=
            ' ORDER BY Proposal__r.Name ASC NULLS LAST, ' +
            'Expense_Date__c ASC NULLS LAST, Name ASC ' +
            'LIMIT 50000';

        List<Expense__c> expenseRecords =
            Database.queryWithBinds(
                query,
                bindValues,
                AccessLevel.USER_MODE
            );

        List<ExpenseWrapper> results =
            new List<ExpenseWrapper>();

        for (Expense__c exp : expenseRecords) {

            ExpenseWrapper row = new ExpenseWrapper();

            row.recordId = exp.Id;
            row.expenseName = exp.Name;
            row.expenseDate = exp.Expense_Date__c;

            row.proposalId = exp.Proposal__c;

            row.proposalName = exp.Proposal__c != null
                ? exp.Proposal__r.Name
                : 'No Proposal';

            // CDF1 - Expense Month

            if (exp.Expense_Date__c != null) {

                row.monthNumber = exp.Expense_Date__c.month();
                row.expenseYear = exp.Expense_Date__c.year();

                row.expenseMonth = DateTime.newInstance(
                    exp.Expense_Date__c,
                    Time.newInstance(0, 0, 0, 0)
                ).format('MMMM');

            } else {

                row.monthNumber = 0;
                row.expenseYear = 0;
                row.expenseMonth = 'Unknown';
            }

            row.employerContribution =
                exp.Employer_Contribution_NPS_PF__c == null
                ? 0
                : exp.Employer_Contribution_NPS_PF__c;

            row.leaveEncashment =
                exp.Leave_Encashment__c == null
                ? 0
                : exp.Leave_Encashment__c;

            row.ltc =
                exp.LTC__c == null
                ? 0
                : exp.LTC__c;

            row.otherBenefits =
                exp.Other_Irregular_Benefits__c == null
                ? 0
                : exp.Other_Irregular_Benefits__c;

            // CDF2 - Same formula as Salesforce Report XML.
            // LTC is intentionally excluded.

            Decimal amountINR = exp.Amount_INR__c == null
                ? 0
                : exp.Amount_INR__c;

            row.totalDeduction =
                amountINR +
                row.leaveEncashment +
                row.employerContribution +
                row.otherBenefits;

            results.add(row);
        }

        return results;
    }
}