/**
 * Portal endpoint for the grant statement of a Proposal: grant header, every Yearly Installment, and the
 * "Ring Fenced Funds" / "Transferable Funds" tables with head wise spent (same logic as GrantFundsSummaryAPI,
 * which is left unchanged). Blank amounts count as 0 in every sum.
 *
 * Year wise: every Yearly Installment also carries its own "transferableFunds" / "ringFencedFunds" tables, one row per
 * budget head, with
 *   expenditure      = that Yearly Installment's Spent_<head>__c
 *   remainingBalance = Expense_Detail__c.Approved_Amount__c - expenditure of this year - expenditure of all earlier years
 *
 * helpText: for the keys of the response, where the value comes from and how it is calculated, for the frontend to show.
 * It uses the same key names (helpText.yearlyInstallments.openingBalance explains yearlyInstallments[].openingBalance);
 * helpText.fundRows explains the rows of both funds tables, and each row also carries spentAmountHelpText for its head.
 *
 * Scheme rule (Collaborative = record types CDG, CCG, MCG):
 *   - "Internship Training" and "Faculty Training" are returned only for Collaborative schemes
 *   - "WOHI Allowance", "IA Salary" and "WOHI Period Salary" are returned only for non-Collaborative schemes
 *
 * GET /services/apexrest/GrantStatement/get
 *   ?proposalId=<Id>
 */
@RestResource(urlMapping='/GrantStatement/get/*')
global without sharing class GrantStatementAPI {

    private static final String TYPE_RING_FENCED = 'Ring Fenced';
    private static final String TYPE_TRANSFERABLE = 'Transferable';
    private static final String ROLE_TEAM_LEAD = 'Team Lead PI';

    private static final String HEAD_INTERNSHIP = 'Internship Training';
    private static final String HEAD_FACULTY = 'Faculty Training';

    private static final Set<String> COLLABORATIVE_ONLY_HEADS = new Set<String>{ HEAD_INTERNSHIP, HEAD_FACULTY };
    private static final Set<String> NON_COLLABORATIVE_ONLY_HEADS = new Set<String>{
        'WOHI Allowance', 'IA Salary', 'WOHI Period Salary'
    };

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

    // Expense_Detail__c.Budget_Head__c -> Yearly_Installments__c field holding that year's expenditure
    private static final Map<String, String> YEAR_SPENT_FIELD_BY_HEAD = new Map<String, String>{
        'Staff' => 'Spent_Staff__c',
        'Equipment' => 'Spent_Equipment__c',
        'Access Charges' => 'Spent_Access_Charges__c',
        'Animal - Purchase Cost' => 'Spent_Animal_Purchase_Cost__c',
        'Animal - Experimental Procedure Cost' => 'Spent_Animal_Experimental_Cost__c',
        'Animal - Maintenance Cost' => 'Spent_Animal_Maintenance_Cost__c',
        'Animal - Associated Cost' => 'Spent_Animal_Associated_Cost__c',
        'Travel to Meeting' => 'Spent_Travel_to_Meeting__c',
        'Miscellaneous' => 'Spent_Miscellaneous__c',
        'Flexible Funding' => 'Spent_Flexible_Funding__c',
        'WOHI Allowance' => 'Spent_WOHI_Allowance__c',
        'Host Institution Salary' => 'Spent_Host_Institution_Salary__c',
        'IA Salary' => 'Spent_IA_Salary__c',
        'WOHI Period Salary' => 'Spent_WOHI_Period_Salary__c',
        'Training' => 'Spent_Training__c',
        'Materials and Consumables' => 'Spent_Materials_and_Consumables__c',
        HEAD_INTERNSHIP => 'Spent_Internship__c',
        HEAD_FACULTY => 'Spent_Faculty_Training__c'
    };

    @HttpGet
    global static ResponseWrapper getGrantStatement() {
        ResponseWrapper response = new ResponseWrapper();

        try {
            String proposalId = RestContext.request.params.get('proposalId');

            if (String.isBlank(proposalId)) {
                response.success = false;
                response.message = 'proposalId is required.';
                return response;
            }

            List<Proposal__c> proposalList = [
                SELECT Id, Proposal_Id__c, RecordType.DeveloperName, Total_Approved_Amount__c,
                    Total_Transfer_Approved_Amount__c, Total_Ring_Fenced_Approved_Amount__c,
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
            Set<String> collaborativeTypes = CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES;
            Boolean isCollaborative = collaborativeTypes.contains(proposal.RecordType?.DeveloperName);

            response.proposalId = proposal.Id;
            response.isCollaborative = isCollaborative;
            // Proposal__c.Proposal_Id__c
            response.grantTypeAndReferenceNo = proposal.Proposal_Id__c;
            // Proposal__c.Total_Approved_Amount__c
            response.totalApprovedAmount = proposal.Total_Approved_Amount__c;
            fillApplicant(response, proposal.Id, isCollaborative);

            // Budget heads of the proposal that this scheme shows: used by the year wise tables and the overall tables
            List<Expense_Detail__c> budgetHeads = new List<Expense_Detail__c>();
            for (Expense_Detail__c expense : [
                SELECT Id, Budget_Head__c, Type__c, Approved_Amount__c
                FROM Expense_Detail__c
                WHERE Proposal__c = :proposal.Id
                AND Type__c IN (:TYPE_RING_FENCED, :TYPE_TRANSFERABLE)
                ORDER BY Name ASC
            ]) {
                if (isVisible(expense.Budget_Head__c, isCollaborative)) {
                    budgetHeads.add(expense);
                }
            }
            // Budget head -> expenditure of the years already processed (the installments are read oldest first)
            Map<String, Decimal> spentInEarlierYears = new Map<String, Decimal>();

            // Internship / Faculty spent have no Proposal__c field: they are summed from the Yearly Installments
            Decimal spentInternship = 0;
            Decimal spentFaculty = 0;
            // Sum of Yearly_Installments__c.Revised_Amount__c over every installment of the proposal
            response.totalGrantReceived = 0;
            // Sum of Yearly_Installments__c.Interest_Amount__c over every installment of the proposal
            response.bankSavingsInterest = 0;
            // Sum of Yearly_Installments__c.Spent_Amount__c over every installment of the proposal
            response.totalExpenditure = 0;
            response.yearlyInstallments = new List<YearlyInstallmentWrapper>();
            for (Yearly_Installments__c installment : [
                SELECT Id, Name, Year_Number__c, Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c,
                    Revised_Amount__c, Carried_Forward_Amount__c, Previous_Year_s_Interest_Amount__c,
                    Amount_Released__c, Interest_Amount__c, Spent_Amount__c,
                    Spent_Internship__c, Spent_Faculty_Training__c,
                    Spent_Staff__c, Spent_Equipment__c, Spent_Access_Charges__c, Spent_Animal_Purchase_Cost__c, Spent_Animal_Experimental_Cost__c, Spent_Animal_Maintenance_Cost__c, Spent_Animal_Associated_Cost__c, Spent_Travel_to_Meeting__c, Spent_Miscellaneous__c, Spent_Flexible_Funding__c, Spent_WOHI_Allowance__c, Spent_Host_Institution_Salary__c, Spent_IA_Salary__c, Spent_WOHI_Period_Salary__c, Spent_Training__c, Spent_Materials_and_Consumables__c
                FROM Yearly_Installments__c
                WHERE Proposal__c = :proposal.Id
                ORDER BY Year_Number__c ASC NULLS LAST, Yearly_Installment_Start_Date__c ASC NULLS LAST, Name ASC
            ]) {
                YearlyInstallmentWrapper year = toYear(installment);
                addYearFunds(year, installment, budgetHeads, spentInEarlierYears);
                response.yearlyInstallments.add(year);
                response.totalGrantReceived += zero(installment.Revised_Amount__c);
                response.bankSavingsInterest += zero(installment.Interest_Amount__c);
                response.totalExpenditure += zero(installment.Spent_Amount__c);
                spentInternship += zero(installment.Spent_Internship__c);
                spentFaculty += zero(installment.Spent_Faculty_Training__c);
            }

            FundsWrapper ringFenced = new FundsWrapper();
            ringFenced.category = TYPE_RING_FENCED;
            ringFenced.totalApprovedAmount = proposal.Total_Ring_Fenced_Approved_Amount__c;
            ringFenced.rows = new List<FundRowWrapper>();

            FundsWrapper transferable = new FundsWrapper();
            transferable.category = TYPE_TRANSFERABLE;
            transferable.totalApprovedAmount = proposal.Total_Transfer_Approved_Amount__c;
            transferable.rows = new List<FundRowWrapper>();

            for (Expense_Detail__c expense : budgetHeads) {
                FundRowWrapper row = new FundRowWrapper();
                row.id = expense.Id;
                row.budgetHead = expense.Budget_Head__c;
                row.category = expense.Type__c;
                row.approvedAmount = expense.Approved_Amount__c;
                if (expense.Budget_Head__c == HEAD_INTERNSHIP) {
                    row.spentAmount = spentInternship;
                } else if (expense.Budget_Head__c == HEAD_FACULTY) {
                    row.spentAmount = spentFaculty;
                } else {
                    row.spentAmount = spentFor(proposal, expense.Budget_Head__c);
                }
                Decimal approved = zero(row.approvedAmount);
                Decimal spent = zero(row.spentAmount);
                row.spentAmountHelpText = spentHelp(expense.Budget_Head__c);
                row.balanceAmount = approved - spent;
                row.utilizationPercent = approved == 0 ? 0 : (spent * 100 / approved).setScale(2);

                if (expense.Type__c == TYPE_RING_FENCED) {
                    ringFenced.rows.add(row);
                } else {
                    transferable.rows.add(row);
                }
            }

            response.helpText = helpText(isCollaborative);
            response.headwiseOverallSpent = headwiseSpent(proposal, isCollaborative, spentInternship, spentFaculty);
            for (String head : response.headwiseOverallSpent.keySet()) {
                response.helpText.headwiseOverallSpent.put(head, headwiseHelp(head));
            }
            response.ringFencedFunds = ringFenced;
            response.transferableFunds = transferable;
            response.success = true;
            response.message = 'Grant statement retrieved successfully.';

        } catch (Exception ex) {
            response = new ResponseWrapper();
            response.success = false;
            response.message = 'Error retrieving grant statement: ' + ex.getMessage();
        }

        return response;
    }

    // Applicant = the association with Is_Coordinator__c = true or PI_Role__c = 'Team Lead PI'. When the two are different
    // people, a Collaborative scheme shows the Team Lead PI and any other scheme shows the coordinator.
    private static void fillApplicant(ResponseWrapper response, Id proposalId, Boolean isCollaborative) {
        Applicant_Proposal_Association__c chosen;
        for (Applicant_Proposal_Association__c apa : [
            SELECT Is_Coordinator__c, PI_Role__c, Contact__r.Name, Contact__r.Account.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Contact__c != null
            AND (Is_Coordinator__c = true OR PI_Role__c = :ROLE_TEAM_LEAD)
            ORDER BY CreatedDate ASC, Name ASC
        ]) {
            Boolean preferred = isCollaborative ? apa.PI_Role__c == ROLE_TEAM_LEAD : apa.Is_Coordinator__c;
            if (chosen == null || preferred) {
                chosen = apa;
            }
            if (preferred) {
                break;
            }
        }
        if (chosen != null) {
            // Applicant_Proposal_Association__c.Contact__r.Name
            response.fellowName = chosen.Contact__r.Name;
            // Applicant_Proposal_Association__c.Contact__r.Account.Name
            response.instituteName = chosen.Contact__r.Account?.Name;
        }
    }

    private static YearlyInstallmentWrapper toYear(Yearly_Installments__c installment) {
        YearlyInstallmentWrapper year = new YearlyInstallmentWrapper();
        // Yearly_Installments__c.Id
        year.id = installment.Id;
        // Yearly_Installments__c.Name
        year.name = installment.Name;
        // Yearly_Installments__c.Year_Number__c
        year.yearNumber = (Integer) installment.Year_Number__c;
        // Yearly_Installments__c.Yearly_Installment_Start_Date__c
        year.startDate = installment.Yearly_Installment_Start_Date__c;
        // Yearly_Installments__c.Yearly_Installment_End_Date__c
        year.endDate = installment.Yearly_Installment_End_Date__c;
        // Yearly_Installment_Start_Date__c + ' - ' + Yearly_Installment_End_Date__c, as dd MMM yyyy
        year.period = formatDate(year.startDate) + ' - ' + formatDate(year.endDate);
        // Yearly_Installments__c.Revised_Amount__c
        year.totalGrantReceived = zero(installment.Revised_Amount__c);
        // Yearly_Installments__c.Interest_Amount__c
        year.bankSavingsInterest = zero(installment.Interest_Amount__c);
        // Yearly_Installments__c.Spent_Amount__c
        year.totalExpenditure = zero(installment.Spent_Amount__c);
        // Revised_Amount__c + Carried_Forward_Amount__c + Previous_Year_s_Interest_Amount__c
        year.openingBalance = zero(installment.Revised_Amount__c) + zero(installment.Carried_Forward_Amount__c)
            + zero(installment.Previous_Year_s_Interest_Amount__c);
        // Yearly_Installments__c.Amount_Released__c
        year.fundsReceivedFromIA = zero(installment.Amount_Released__c);
        // Yearly_Installments__c.Interest_Amount__c
        year.interestEarned = zero(installment.Interest_Amount__c);
        // Amount_Released__c + Carried_Forward_Amount__c
        year.totalReceipts = zero(installment.Amount_Released__c) + zero(installment.Carried_Forward_Amount__c);
        // Yearly_Installments__c.Spent_Amount__c
        year.totalSpend = zero(installment.Spent_Amount__c);
        // Total Receipts - Total Spend = (Amount_Released__c + Carried_Forward_Amount__c) - Spent_Amount__c
        year.balance = year.totalReceipts - year.totalSpend;
        return year;
    }

    // One row per budget head for this year. Remaining Balance = approved - this year's spend - all earlier years' spend.
    private static void addYearFunds(YearlyInstallmentWrapper year, Yearly_Installments__c installment,
            List<Expense_Detail__c> budgetHeads, Map<String, Decimal> spentInEarlierYears) {
        year.transferableFunds = new List<YearFundRowWrapper>();
        year.ringFencedFunds = new List<YearFundRowWrapper>();
        // head -> this year's expenditure, added to the earlier years only after every row of the year is built
        Map<String, Decimal> spentThisYear = new Map<String, Decimal>();
        for (Expense_Detail__c expense : budgetHeads) {
            String fieldName = YEAR_SPENT_FIELD_BY_HEAD.get(expense.Budget_Head__c);
            YearFundRowWrapper row = new YearFundRowWrapper();
            // Expense_Detail__c.Id
            row.id = expense.Id;
            // Expense_Detail__c.Budget_Head__c
            row.budgetHead = expense.Budget_Head__c;
            // Expense_Detail__c.Type__c
            row.category = expense.Type__c;
            // Expense_Detail__c.Approved_Amount__c
            row.approvedAmount = zero(expense.Approved_Amount__c);
            // Yearly_Installments__c.Spent_<head>__c of this year
            row.expenditure = fieldName == null ? 0 : zero((Decimal) installment.get(fieldName));
            // Sum of Spent_<head>__c of all earlier years
            row.previousYearsExpenditure = zero(spentInEarlierYears.get(expense.Budget_Head__c));
            // approvedAmount - expenditure - previousYearsExpenditure
            row.remainingBalance = row.approvedAmount - row.expenditure - row.previousYearsExpenditure;
            row.expenditureHelpText = fieldName == null ? null
                : 'Yearly Installment: Spent for ' + expense.Budget_Head__c + ' (' + fieldName + ') of this year';
            spentThisYear.put(expense.Budget_Head__c, row.expenditure);
            if (expense.Type__c == TYPE_RING_FENCED) {
                year.ringFencedFunds.add(row);
            } else {
                year.transferableFunds.add(row);
            }
        }
        for (String head : spentThisYear.keySet()) {
            spentInEarlierYears.put(head, zero(spentInEarlierYears.get(head)) + spentThisYear.get(head));
        }
    }

    private static Map<String, Decimal> headwiseSpent(Proposal__c proposal, Boolean isCollaborative,
            Decimal spentInternship, Decimal spentFaculty) {
        Map<String, Decimal> spent = new Map<String, Decimal>();
        // Proposal__c.Overall_Spent_Staff__c
        spent.put('Staff', proposal.Overall_Spent_Staff__c);
        // Proposal__c.Overall_Spent_Equipment__c
        spent.put('Equipment', proposal.Overall_Spent_Equipment__c);
        // Proposal__c.Overall_Spent_Access_Charges__c
        spent.put('AccessCharges', proposal.Overall_Spent_Access_Charges__c);
        // Proposal__c.Overall_Spent_Animal_Purchase_Cost__c
        spent.put('AnimalPurchaseCost', proposal.Overall_Spent_Animal_Purchase_Cost__c);
        // Proposal__c.Overall_Spent_Animal_Experimental_Cost__c
        spent.put('AnimalExperimentalCost', proposal.Overall_Spent_Animal_Experimental_Cost__c);
        // Proposal__c.Overall_Spent_Animal_Maintenance_Cost__c
        spent.put('AnimalMaintenanceCost', proposal.Overall_Spent_Animal_Maintenance_Cost__c);
        // Proposal__c.Overall_Spent_Animal_Associated_Cost__c
        spent.put('AnimalAssociatedCost', proposal.Overall_Spent_Animal_Associated_Cost__c);
        // Proposal__c.Overall_Spent_Travel_to_Meeting__c
        spent.put('TravelToMeeting', proposal.Overall_Spent_Travel_to_Meeting__c);
        // Proposal__c.Overall_Spent_Miscellaneous__c
        spent.put('Miscellaneous', proposal.Overall_Spent_Miscellaneous__c);
        // Proposal__c.Overall_Spent_Flexible_Funding__c
        spent.put('FlexibleFunding', proposal.Overall_Spent_Flexible_Funding__c);
        // Proposal__c.Overall_Spent_Host_Institution_Salary__c
        spent.put('HostInstitutionSalary', proposal.Overall_Spent_Host_Institution_Salary__c);
        // Proposal__c.Overall_Spent_Training__c
        spent.put('Training', proposal.Overall_Spent_Training__c);
        // Proposal__c.Overall_Spent_Materials_and_Consumables__c
        spent.put('MaterialsAndConsumables', proposal.Overall_Spent_Materials_and_Consumables__c);
        if (isCollaborative) {
            // Sum of Yearly_Installments__c.Spent_Internship__c over every installment of the proposal
            spent.put('InternshipTraining', spentInternship);
            // Sum of Yearly_Installments__c.Spent_Faculty_Training__c over every installment of the proposal
            spent.put('FacultyTraining', spentFaculty);
        } else {
            // Proposal__c.Overall_Spent_WOHI_Allowance__c
            spent.put('WOHIAllowance', proposal.Overall_Spent_WOHI_Allowance__c);
            // Proposal__c.Overall_Spent_IA_Salary__c
            spent.put('IASalary', proposal.Overall_Spent_IA_Salary__c);
            // Proposal__c.Overall_Spent_WOHI_Period_Salary__c
            spent.put('WOHIPeriodSalary', proposal.Overall_Spent_WOHI_Period_Salary__c);
        }
        return spent;
    }

    // Text the frontend shows to explain each value. Keep it in step with the calculations above.
    private static HelpTextWrapper helpText(Boolean isCollaborative) {
        HelpTextWrapper help = new HelpTextWrapper();
        String applicant = isCollaborative
            ? 'the Team Lead PI of the proposal (the coordinator if there is no Team Lead PI)'
            : 'the coordinator of the proposal (the Team Lead PI if there is no coordinator)';
        help.proposalId = 'Proposal record Id (Proposal__c.Id)';
        help.isCollaborative = 'Yes when the proposal is a CDG, CCG or MCG Collaborative Grant (Proposal record type)';
        help.grantTypeAndReferenceNo = 'Proposal: Proposal Id (Proposal_Id__c)';
        help.fellowName = 'Contact name of ' + applicant + ' (Applicant Proposal Association > Contact > Name)';
        help.instituteName = 'Account name of ' + applicant + ' (Applicant Proposal Association > Contact > Account > Name)';
        help.totalApprovedAmount = 'Proposal: Total Approved Amount (Total_Approved_Amount__c)';
        help.totalGrantReceived = 'Sum of Revised Amount (Revised_Amount__c) of all Yearly Installments';
        help.bankSavingsInterest = 'Sum of Interest Amount (Interest_Amount__c) of all Yearly Installments';
        help.totalExpenditure = 'Sum of Spent Amount (Spent_Amount__c) of all Yearly Installments';
        help.yearlyInstallments = new Map<String, String>{
            'id' => 'Yearly Installment record Id (Yearly_Installments__c.Id)',
            'name' => 'Yearly Installment: Name',
            'yearNumber' => 'Yearly Installment: Year Number (Year_Number__c)',
            'startDate' => 'Yearly Installment: Start Date (Yearly_Installment_Start_Date__c)',
            'endDate' => 'Yearly Installment: End Date (Yearly_Installment_End_Date__c)',
            'period' => 'Start Date - End Date (Yearly_Installment_Start_Date__c - Yearly_Installment_End_Date__c)',
            'totalGrantReceived' => 'Revised Amount (Revised_Amount__c)',
            'bankSavingsInterest' => 'Interest Amount (Interest_Amount__c)',
            'totalExpenditure' => 'Spent Amount (Spent_Amount__c)',
            'openingBalance' => 'Revised Amount + Carried Forward From Previous Year + Previous Year\'s Interest Amount '
                + '(Revised_Amount__c + Carried_Forward_Amount__c + Previous_Year_s_Interest_Amount__c)',
            'fundsReceivedFromIA' => 'Amount Released (Amount_Released__c)',
            'interestEarned' => 'Interest Amount (Interest_Amount__c)',
            'totalReceipts' => 'Amount Released + Carried Forward From Previous Year (Amount_Released__c + Carried_Forward_Amount__c)',
            'totalSpend' => 'Spent Amount (Spent_Amount__c)',
            'balance' => 'Total Receipts - Total Spend ((Amount_Released__c + Carried_Forward_Amount__c) - Spent_Amount__c)',
            'transferableFunds' => 'Transferable budget heads of this year, see helpText.yearlyFundRows',
            'ringFencedFunds' => 'Ring Fenced budget heads of this year, see helpText.yearlyFundRows'
        };
        help.yearlyFundRows = new Map<String, String>{
            'id' => 'Expense Detail record Id (Expense_Detail__c.Id)',
            'budgetHead' => 'Expense Detail: Budget Head (Budget_Head__c)',
            'category' => 'Expense Detail: Type (Type__c)',
            'approvedAmount' => 'Expense Detail: total Approved Amount of the budget head (Approved_Amount__c)',
            'expenditure' => 'Spent on this budget head in this year, see expenditureHelpText of the row',
            'previousYearsExpenditure' => 'Total spent on this budget head in all earlier years',
            'remainingBalance' => 'Approved Amount - this year\'s Expenditure - earlier years\' Expenditure '
                + '(approvedAmount - expenditure - previousYearsExpenditure)'
        };
        help.ringFencedFunds = new Map<String, String>{
            'category' => 'Budget type of the table (Expense_Detail__c.Type__c = Ring Fenced)',
            'totalApprovedAmount' => 'Proposal: Total Ring Fenced Approved Amount (Total_Ring_Fenced_Approved_Amount__c)'
        };
        help.transferableFunds = new Map<String, String>{
            'category' => 'Budget type of the table (Expense_Detail__c.Type__c = Transferable)',
            'totalApprovedAmount' => 'Proposal: Total Transfer Approved Amount (Total_Transfer_Approved_Amount__c)'
        };
        help.fundRows = new Map<String, String>{
            'id' => 'Expense Detail record Id (Expense_Detail__c.Id)',
            'budgetHead' => 'Expense Detail: Budget Head (Budget_Head__c)',
            'category' => 'Expense Detail: Type (Type__c)',
            'approvedAmount' => 'Expense Detail: Approved Amount (Approved_Amount__c)',
            'spentAmount' => 'Total spent on this budget head, see spentAmountHelpText of the row',
            'balanceAmount' => 'Approved Amount - Spent Amount (approvedAmount - spentAmount)',
            'utilizationPercent' => 'Spent Amount / Approved Amount x 100 (spentAmount / approvedAmount * 100)'
        };
        help.headwiseOverallSpent = new Map<String, String>();
        return help;
    }

    // Where a budget head's spent amount comes from (null when the head has no source field).
    private static String spentHelp(String budgetHead) {
        if (budgetHead == HEAD_INTERNSHIP) {
            return 'Sum of Spent - Internship (Spent_Internship__c) of all Yearly Installments';
        }
        if (budgetHead == HEAD_FACULTY) {
            return 'Sum of Spent - Faculty Training (Spent_Faculty_Training__c) of all Yearly Installments';
        }
        String fieldName = SPENT_FIELD_BY_HEAD.get(budgetHead);
        return fieldName == null ? null : 'Proposal: Overall Spent for ' + budgetHead + ' (' + fieldName + ')';
    }

    // headwiseOverallSpent keys have no spaces or dashes: map each one back to its budget head.
    private static String headwiseHelp(String key) {
        Map<String, String> headByKey = new Map<String, String>{
            'Staff' => 'Staff', 'Equipment' => 'Equipment', 'AccessCharges' => 'Access Charges',
            'AnimalPurchaseCost' => 'Animal - Purchase Cost', 'AnimalExperimentalCost' => 'Animal - Experimental Procedure Cost',
            'AnimalMaintenanceCost' => 'Animal - Maintenance Cost', 'AnimalAssociatedCost' => 'Animal - Associated Cost',
            'TravelToMeeting' => 'Travel to Meeting', 'Miscellaneous' => 'Miscellaneous', 'FlexibleFunding' => 'Flexible Funding',
            'HostInstitutionSalary' => 'Host Institution Salary', 'Training' => 'Training',
            'MaterialsAndConsumables' => 'Materials and Consumables', 'InternshipTraining' => HEAD_INTERNSHIP,
            'FacultyTraining' => HEAD_FACULTY, 'WOHIAllowance' => 'WOHI Allowance', 'IASalary' => 'IA Salary',
            'WOHIPeriodSalary' => 'WOHI Period Salary'
        };
        return spentHelp(headByKey.get(key));
    }

    private static Boolean isVisible(String budgetHead, Boolean isCollaborative) {
        return isCollaborative
            ? !NON_COLLABORATIVE_ONLY_HEADS.contains(budgetHead)
            : !COLLABORATIVE_ONLY_HEADS.contains(budgetHead);
    }

    private static Decimal spentFor(Proposal__c proposal, String budgetHead) {
        String fieldName = SPENT_FIELD_BY_HEAD.get(budgetHead);
        return fieldName == null ? null : (Decimal) proposal.get(fieldName);
    }

    private static Decimal zero(Decimal value) {
        return value == null ? 0 : value;
    }

    private static String formatDate(Date value) {
        return value == null ? '' : Datetime.newInstance(value, Time.newInstance(12, 0, 0, 0)).format('dd MMM yyyy');
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global String proposalId;                  // Proposal__c.Id
        global Boolean isCollaborative;            // true when Proposal__c.RecordType is CDG, CCG or MCG
        global String grantTypeAndReferenceNo;     // Proposal__c.Proposal_Id__c
        global String fellowName;                  // Applicant_Proposal_Association__c.Contact__r.Name (coordinator / Team Lead PI)
        global String instituteName;               // Applicant_Proposal_Association__c.Contact__r.Account.Name (same applicant)
        global Decimal totalApprovedAmount;        // Proposal__c.Total_Approved_Amount__c
        global Decimal totalGrantReceived;         // SUM of Yearly_Installments__c.Revised_Amount__c
        global Decimal bankSavingsInterest;        // SUM of Yearly_Installments__c.Interest_Amount__c
        global Decimal totalExpenditure;           // SUM of Yearly_Installments__c.Spent_Amount__c
        global List<YearlyInstallmentWrapper> yearlyInstallments;   // Yearly_Installments__c of the proposal, by year
        global FundsWrapper ringFencedFunds;       // Expense_Detail__c rows with Type__c = 'Ring Fenced'
        global FundsWrapper transferableFunds;     // Expense_Detail__c rows with Type__c = 'Transferable'
        global Map<String, Decimal> headwiseOverallSpent;   // head -> spent, see headwiseSpent() for each key's field
        global HelpTextWrapper helpText;           // source and calculation of each value, to show as help text
    }

    // Same key names as the response; every value is the text to show for that key.
    global class HelpTextWrapper {
        global String proposalId;
        global String isCollaborative;
        global String grantTypeAndReferenceNo;
        global String fellowName;
        global String instituteName;
        global String totalApprovedAmount;
        global String totalGrantReceived;
        global String bankSavingsInterest;
        global String totalExpenditure;
        global Map<String, String> yearlyInstallments;     // for each key of yearlyInstallments[]
        global Map<String, String> yearlyFundRows;         // for each key of yearlyInstallments[].transferableFunds[] / ringFencedFunds[]
        global Map<String, String> ringFencedFunds;        // category, totalApprovedAmount
        global Map<String, String> transferableFunds;      // category, totalApprovedAmount
        global Map<String, String> fundRows;               // for each key of ringFencedFunds.rows[] / transferableFunds.rows[]
        global Map<String, String> headwiseOverallSpent;   // for each key of headwiseOverallSpent
    }

    global class YearlyInstallmentWrapper {
        global Id id;                              // Yearly_Installments__c.Id
        global String name;                        // Yearly_Installments__c.Name
        global Integer yearNumber;                 // Yearly_Installments__c.Year_Number__c
        global Date startDate;                     // Yearly_Installments__c.Yearly_Installment_Start_Date__c
        global Date endDate;                       // Yearly_Installments__c.Yearly_Installment_End_Date__c
        global String period;                      // Yearly_Installment_Start_Date__c - Yearly_Installment_End_Date__c
        global Decimal totalGrantReceived;         // Revised_Amount__c
        global Decimal bankSavingsInterest;        // Interest_Amount__c
        global Decimal totalExpenditure;           // Spent_Amount__c
        global Decimal openingBalance;             // Revised_Amount__c + Carried_Forward_Amount__c + Previous_Year_s_Interest_Amount__c
        global Decimal fundsReceivedFromIA;        // Amount_Released__c
        global Decimal interestEarned;             // Interest_Amount__c
        global Decimal totalReceipts;              // Amount_Released__c + Carried_Forward_Amount__c
        global Decimal totalSpend;                 // Spent_Amount__c
        global Decimal balance;                    // totalReceipts - totalSpend
        global List<YearFundRowWrapper> transferableFunds;   // this year's rows for Expense_Detail__c Type__c = 'Transferable'
        global List<YearFundRowWrapper> ringFencedFunds;     // this year's rows for Expense_Detail__c Type__c = 'Ring Fenced'
    }

    global class YearFundRowWrapper {
        global Id id;                              // Expense_Detail__c.Id
        global String budgetHead;                  // Expense_Detail__c.Budget_Head__c ("Category")
        global String category;                    // Expense_Detail__c.Type__c
        global Decimal approvedAmount;             // Expense_Detail__c.Approved_Amount__c
        global Decimal expenditure;                // Yearly_Installments__c.Spent_<head>__c of this year
        global String expenditureHelpText;         // the Yearly_Installments__c field used for this head
        global Decimal previousYearsExpenditure;   // sum of Spent_<head>__c of all earlier years
        global Decimal remainingBalance;           // approvedAmount - expenditure - previousYearsExpenditure
    }

    global class FundsWrapper {
        global String category;                    // Expense_Detail__c.Type__c
        global Decimal totalApprovedAmount;        // Proposal__c.Total_Ring_Fenced_Approved_Amount__c / Total_Transfer_Approved_Amount__c
        global List<FundRowWrapper> rows;
    }

    global class FundRowWrapper {
        global Id id;                              // Expense_Detail__c.Id
        global String budgetHead;                  // Expense_Detail__c.Budget_Head__c
        global String category;                    // Expense_Detail__c.Type__c
        global Decimal approvedAmount;             // Expense_Detail__c.Approved_Amount__c
        // Proposal__c.Overall_Spent_<head>__c; Internship Training: SUM of Yearly_Installments__c.Spent_Internship__c;
        // Faculty Training: SUM of Yearly_Installments__c.Spent_Faculty_Training__c (null if the head has no field)
        global Decimal spentAmount;
        global String spentAmountHelpText;         // where this head's spentAmount comes from
        global Decimal balanceAmount;              // approvedAmount - spentAmount (blank treated as 0)
        global Decimal utilizationPercent;         // spentAmount / approvedAmount * 100, 2 decimals (0 when approvedAmount is 0)
    }
}