/**
 * Portal endpoint for the "Ring Fenced Funds" / "Transferable Funds" tables of a grant:
 * one row per Expense_Detail__c budget head, split by Type__c, with each section's
 * total taken from the Proposal's approved totals.
 *
 * GET /services/apexrest/GrantFundsSummary/get
 *   ?proposalId=<Id>
 */
@RestResource(urlMapping='/GrantFundsSummary/get/*')
global without sharing class GrantFundsSummaryAPI {

    private static final String TYPE_RING_FENCED = 'Ring Fenced';
    private static final String TYPE_TRANSFERABLE = 'Transferable';

    @HttpGet
    global static ResponseWrapper getGrantFundsSummary() {
        ResponseWrapper response = new ResponseWrapper();

        try {
            String proposalId = RestContext.request.params.get('proposalId');

            if (String.isBlank(proposalId)) {
                response.success = false;
                response.message = 'proposalId is required.';
                return response;
            }

            List<Proposal__c> proposalList = [
                SELECT Id, Total_Transfer_Approved_Amount__c, Total_Ring_Fenced_Approved_Amount__c
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];

            if (proposalList.isEmpty()) {
                response.success = false;
                response.message = 'No Proposal found for the given proposalId.';
                return response;
            }

            Proposal__c proposal = proposalList[0];

            FundsWrapper ringFenced = new FundsWrapper();
            ringFenced.category = TYPE_RING_FENCED;
            ringFenced.totalApprovedAmount = proposal.Total_Ring_Fenced_Approved_Amount__c;
            ringFenced.rows = new List<FundRowWrapper>();

            FundsWrapper transferable = new FundsWrapper();
            transferable.category = TYPE_TRANSFERABLE;
            transferable.totalApprovedAmount = proposal.Total_Transfer_Approved_Amount__c;
            transferable.rows = new List<FundRowWrapper>();

            for (Expense_Detail__c expense : [
                SELECT Id, Budget_Head__c, Type__c, Approved_Amount__c
                FROM Expense_Detail__c
                WHERE Proposal__c = :proposal.Id
                AND Type__c IN (:TYPE_RING_FENCED, :TYPE_TRANSFERABLE)
                ORDER BY Name ASC
            ]) {
                FundRowWrapper row = new FundRowWrapper();
                row.id = expense.Id;
                row.budgetHead = expense.Budget_Head__c;
                row.category = expense.Type__c;
                row.approvedAmount = expense.Approved_Amount__c;

                if (expense.Type__c == TYPE_RING_FENCED) {
                    ringFenced.rows.add(row);
                } else {
                    transferable.rows.add(row);
                }
            }

            response.proposalId = proposal.Id;
            response.ringFencedFunds = ringFenced;
            response.transferableFunds = transferable;
            response.success = true;
            response.message = 'Grant funds summary retrieved successfully.';

        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving grant funds summary: ' + ex.getMessage();
        }

        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global String proposalId;
        global FundsWrapper ringFencedFunds;
        global FundsWrapper transferableFunds;
    }

    global class FundsWrapper {
        global String category;                // Expense_Detail__c.Type__c
        global Decimal totalApprovedAmount;    // Proposal__c Total_Ring_Fenced_Approved_Amount__c / Total_Transfer_Approved_Amount__c
        global List<FundRowWrapper> rows;
    }

    global class FundRowWrapper {
        global Id id;
        global String budgetHead;              // Expense_Detail__c.Budget_Head__c
        global String category;                // Expense_Detail__c.Type__c
        global Decimal approvedAmount;         // Expense_Detail__c.Approved_Amount__c
        // Spent Amount, Balance and % Utilization will be added later
    }
}