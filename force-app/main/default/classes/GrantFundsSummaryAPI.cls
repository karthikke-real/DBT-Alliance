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

    // Expense_Detail__c.Budget_Head__c -> Proposal__c Overall Spent field
    private static final Map<String, String> SPENT_FIELD_BY_HEAD = new Map<String, String>{
        'Staff' => 'Overall_Spent_Staff__c',
        'Equipment' => 'Overall_Spent_Equipment__c',
        'Access Charges' => 'Overall_Spent_Access_Charges__c',
        'Animal - Purchase Cost' => 'Overall_Spent_Animal_Purchase_Cost__c',
        'Animal - Experimental Procedure Cost' => 'Overall_Spent_Animal_Experimental_Cost__c',
        'Animal - Maintenance Cost' => 'Overall_Spent_Animal_Maintenance_Cost__c',
        'Animal - Associated Cost' => 'Overall_Spent_Animal_Associated_Cost__c',
        'Travel to Meeting' => 'Overall_Spent_Travel_to_Meeting__c',
        'Miscellaneous' => 'Overall_Spent_Miscellaneous__c',
        'Flexible Funding' => 'Overall_Spent_Flexible_Funding__c',
        'WOHI Allowance' => 'Overall_Spent_WOHI_Allowance__c',
        'Host Institution Salary' => 'Overall_Spent_Host_Institution_Salary__c',
        'IA Salary' => 'Overall_Spent_IA_Salary__c',
        'WOHI Period Salary' => 'Overall_Spent_WOHI_Period_Salary__c',
        'Training' => 'Overall_Spent_Training__c',
        'Materials and Consumables' => 'Overall_Spent_Materials_and_Consumables__c'
    };

    private static Decimal spentFor(Proposal__c proposal, String budgetHead) {
        String fieldName = SPENT_FIELD_BY_HEAD.get(budgetHead);
        return fieldName == null ? null : (Decimal) proposal.get(fieldName);
    }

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
                SELECT Id, Total_Transfer_Approved_Amount__c, Total_Ring_Fenced_Approved_Amount__c,
                    Overall_Spent_Staff__c, Overall_Spent_Equipment__c, Overall_Spent_Access_Charges__c, Overall_Spent_Animal_Purchase_Cost__c, Overall_Spent_Animal_Experimental_Cost__c, Overall_Spent_Animal_Maintenance_Cost__c, Overall_Spent_Animal_Associated_Cost__c, Overall_Spent_Travel_to_Meeting__c, Overall_Spent_Miscellaneous__c, Overall_Spent_Flexible_Funding__c, Overall_Spent_WOHI_Allowance__c, Overall_Spent_Host_Institution_Salary__c, Overall_Spent_IA_Salary__c, Overall_Spent_WOHI_Period_Salary__c, Overall_Spent_Training__c, Overall_Spent_Materials_and_Consumables__c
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
                row.spentAmount = spentFor(proposal, expense.Budget_Head__c);
                Decimal approved = row.approvedAmount == null ? 0 : row.approvedAmount;
                Decimal spent = row.spentAmount == null ? 0 : row.spentAmount;
                row.balanceAmount = approved - spent;
                row.utilizationPercent = approved == 0 ? 0 : (spent * 100 / approved).setScale(2);

                if (expense.Type__c == TYPE_RING_FENCED) {
                    ringFenced.rows.add(row);
                } else {
                    transferable.rows.add(row);
                }
            }

            HeadwiseOverallSpentWrapper headwiseOverallSpent = new HeadwiseOverallSpentWrapper();
            headwiseOverallSpent.Staff = proposal.Overall_Spent_Staff__c;
            headwiseOverallSpent.Equipment = proposal.Overall_Spent_Equipment__c;
            headwiseOverallSpent.AccessCharges = proposal.Overall_Spent_Access_Charges__c;
            headwiseOverallSpent.AnimalPurchaseCost = proposal.Overall_Spent_Animal_Purchase_Cost__c;
            headwiseOverallSpent.AnimalExperimentalCost = proposal.Overall_Spent_Animal_Experimental_Cost__c;
            headwiseOverallSpent.AnimalMaintenanceCost = proposal.Overall_Spent_Animal_Maintenance_Cost__c;
            headwiseOverallSpent.AnimalAssociatedCost = proposal.Overall_Spent_Animal_Associated_Cost__c;
            headwiseOverallSpent.TravelToMeeting = proposal.Overall_Spent_Travel_to_Meeting__c;
            headwiseOverallSpent.Miscellaneous = proposal.Overall_Spent_Miscellaneous__c;
            headwiseOverallSpent.FlexibleFunding = proposal.Overall_Spent_Flexible_Funding__c;
            headwiseOverallSpent.WOHIAllowance = proposal.Overall_Spent_WOHI_Allowance__c;
            headwiseOverallSpent.HostInstitutionSalary = proposal.Overall_Spent_Host_Institution_Salary__c;
            headwiseOverallSpent.IASalary = proposal.Overall_Spent_IA_Salary__c;
            headwiseOverallSpent.WOHIPeriodSalary = proposal.Overall_Spent_WOHI_Period_Salary__c;
            headwiseOverallSpent.Training = proposal.Overall_Spent_Training__c;
            headwiseOverallSpent.MaterialsAndConsumables = proposal.Overall_Spent_Materials_and_Consumables__c;

            response.proposalId = proposal.Id;
            response.headwiseOverallSpent = headwiseOverallSpent;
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
        global HeadwiseOverallSpentWrapper headwiseOverallSpent;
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
        global Decimal spentAmount;            // Proposal__c Overall_Spent_<head>__c, mapped from Budget_Head__c (null if the head has no field)
        global Decimal balanceAmount;          // approvedAmount - spentAmount (blank treated as 0)
        global Decimal utilizationPercent;     // spentAmount / approvedAmount * 100, 2 decimals (0 when approvedAmount is 0)
    }

    // Spent Report: head wise overall spent, straight from the Proposal__c Overall_Spent_* fields
    global class HeadwiseOverallSpentWrapper {
        global Decimal Staff;   // Proposal__c.Overall_Spent_Staff__c
        global Decimal Equipment;   // Proposal__c.Overall_Spent_Equipment__c
        global Decimal AccessCharges;   // Proposal__c.Overall_Spent_Access_Charges__c
        global Decimal AnimalPurchaseCost;   // Proposal__c.Overall_Spent_Animal_Purchase_Cost__c
        global Decimal AnimalExperimentalCost;   // Proposal__c.Overall_Spent_Animal_Experimental_Cost__c
        global Decimal AnimalMaintenanceCost;   // Proposal__c.Overall_Spent_Animal_Maintenance_Cost__c
        global Decimal AnimalAssociatedCost;   // Proposal__c.Overall_Spent_Animal_Associated_Cost__c
        global Decimal TravelToMeeting;   // Proposal__c.Overall_Spent_Travel_to_Meeting__c
        global Decimal Miscellaneous;   // Proposal__c.Overall_Spent_Miscellaneous__c
        global Decimal FlexibleFunding;   // Proposal__c.Overall_Spent_Flexible_Funding__c
        global Decimal WOHIAllowance;   // Proposal__c.Overall_Spent_WOHI_Allowance__c
        global Decimal HostInstitutionSalary;   // Proposal__c.Overall_Spent_Host_Institution_Salary__c
        global Decimal IASalary;   // Proposal__c.Overall_Spent_IA_Salary__c
        global Decimal WOHIPeriodSalary;   // Proposal__c.Overall_Spent_WOHI_Period_Salary__c
        global Decimal Training;   // Proposal__c.Overall_Spent_Training__c
        global Decimal MaterialsAndConsumables;   // Proposal__c.Overall_Spent_Materials_and_Consumables__c
    }
}