public without sharing class ProposalBudgetRevisionController {

    public static final String TYPE_TRANSFERABLE = 'Transferable';
    public static final String TYPE_RING_FENCED = 'Ring Fenced';

    // {Expense_Detail__c.Type__c, Budget Head label, Total formula field, Year1..Year5 fields}
    // - all on Applicant_Proposal_Association__c - in display order. The Year1-5 fields back
    // Expense_Detail__c.Requested_Year1_Amount__c..Requested_Year5_Amount__c (see saveBudget).
    private static final List<List<String>> BUDGET_HEADS = new List<List<String>>{
        new List<String>{TYPE_TRANSFERABLE, 'Staff', 'Staff_Total__c',
            'Staff_Year1__c', 'Staff_Year2__c', 'Staff_Year3__c', 'Staff_Year4__c', 'Staff_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Materials and Consumables', 'Materials_and_Consumables_Total__c',
            'Materials_and_Consumables_Year1__c', 'Materials_and_Consumables_Year2__c', 'Materials_and_Consumables_Year3__c',
            'Materials_and_Consumables_Year4__c', 'Materials_and_Consumables_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Equipment', 'Equipment_Total__c',
            'Equipment_Year1__c', 'Equipment_Year2__c', 'Equipment_Year3__c', 'Equipment_Year4__c', 'Equipment_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Access Charges', 'Access_Charges_Total__c',
            'Access_Charges_Year1__c', 'Access_Charges_Year2__c', 'Access_Charges_Year3__c', 'Access_Charges_Year4__c', 'Access_Charges_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Purchase Cost', 'Purchase_Cost_Total__c',
            'Purchase_cost_Year1__c', 'Purchase_cost_Year2__c', 'Purchase_cost_Year3__c', 'Purchase_cost_Year4__c', 'Purchase_cost_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Experimental Procedure Cost', 'Exp_Procedure_Cost_Total__c',
            'Exp_Procedure_cost_Year1__c', 'Exp_Procedure_cost_Year2__c', 'Exp_Procedure_cost_Year3__c',
            'Exp_Procedure_cost_Year4__c', 'Exp_Procedure_cost_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Maintenance Cost', 'Maintenance_Cost_Total__c',
            'Maintenance_cost_Year1__c', 'Maintenance_cost_Year2__c', 'Maintenance_cost_Year3__c',
            'Maintenance_cost_Year4__c', 'Maintenance_cost_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Associated Cost', 'Animal_Associated_Cost_Total__c',
            'Animal_Associated_cost_Year1__c', 'Animal_Associated_cost_Year2__c', 'Animal_Associated_cost_Year3__c',
            'Animal_Associated_cost_Year4__c', 'Animal_Associated_cost_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Travel to Meeting', 'Travel_to_Meeting_Cost_Total__c',
            'Travel_to_Meeting_Cost_Year1__c', 'Travel_to_Meeting_Cost_Year2__c', 'Travel_to_Meeting_Cost_Year3__c',
            'Travel_to_Meeting_Cost_Year4__c', 'Travel_to_Meeting_Cost_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Miscellaneous', 'Miscellaneous_Total__c',
            'Miscellaneous_Year1__c', 'Miscellaneous_Year2__c', 'Miscellaneous_Year3__c', 'Miscellaneous_Year4__c', 'Miscellaneous_Year5__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Flexible Funding', 'Total_FA_cost__c',
            'FA_for_Year1__c', 'FA_for_Year2__c', 'FA_for_Year3__c', 'FA_for_Year4__c', 'FA_for_Year5__c'},
        new List<String>{TYPE_RING_FENCED, 'WOHI Allowance', 'WOHI_Allowance_Total__c',
            'WOHI_Allowance_Year1__c', 'WOHI_Allowance_Year2__c', 'WOHI_Allowance_Year3__c', 'WOHI_Allowance_Year4__c', 'WOHI_Allowance_Year5__c'},
        new List<String>{TYPE_RING_FENCED, 'Host Institution Salary', 'Total_Host_Salary__c',
            'Host_Salary_Year1__c', 'Host_Salary_Year2__c', 'Host_Salary_Year3__c', 'Host_Salary_Year4__c', 'Host_Salary_Year5__c'},
        new List<String>{TYPE_RING_FENCED, 'IA Salary', 'Total_IA_Salary__c',
            'IA_Salary_Year1__c', 'IA_Salary_Year2__c', 'IA_Salary_Year3__c', 'IA_Salary_Year4__c', 'IA_Salary_Year5__c'},
        new List<String>{TYPE_RING_FENCED, 'WOHI Period Salary', 'Total_Personal_Salary__c',
            'Personal_Salary_Year1__c', 'Personal_Salary_Year2__c', 'Personal_Salary_Year3__c', 'Personal_Salary_Year4__c', 'Personal_Salary_Year5__c'}
    };

    // Expense_Detail__c field (in year order) that each BUDGET_HEADS row's Year1-5 APA field feeds.
    private static final List<String> YEAR_AMOUNT_FIELDS = new List<String>{
        'Requested_Year1_Amount__c', 'Requested_Year2_Amount__c', 'Requested_Year3_Amount__c',
        'Requested_Year4_Amount__c', 'Requested_Year5_Amount__c'
    };

    // Expense_Detail__c field (in year order) the Approved Amount's per-year split is written to -
    // see distributeApprovedAmount.
    private static final List<String> APPROVED_YEAR_AMOUNT_FIELDS = new List<String>{
        'Approved_Year1_Amount__c', 'Approved_Year2_Amount__c', 'Approved_Year3_Amount__c',
        'Approved_Year4_Amount__c', 'Approved_Year5_Amount__c'
    };

    // Section type -> APA formula field holding that section's requested total
    private static final Map<String, String> TOTAL_FIELD_BY_TYPE = new Map<String, String>{
        TYPE_TRANSFERABLE => 'Total_Transfer_Amount__c',
        TYPE_RING_FENCED => 'Total_Ring_Fenced_Amount__c'
    };

    public class BudgetRow {
        @AuraEnabled public Id expenseId;
        @AuraEnabled public String budgetHead;
        @AuraEnabled public Decimal requestedAmount;
        @AuraEnabled public Decimal approvedAmount;
        @AuraEnabled public String reason;
        // Read-only Year 1-5 breakdown: requested comes live from the APA, approved from the
        // proportional split saved on Expense_Detail__c (see distributeApprovedAmount).
        @AuraEnabled public List<Decimal> yearRequested = new List<Decimal>();
        @AuraEnabled public List<Decimal> yearApproved = new List<Decimal>();
    }

    public class BudgetSection {
        @AuraEnabled public String sectionType;
        @AuraEnabled public List<BudgetRow> rows = new List<BudgetRow>();
        @AuraEnabled public Decimal totalRequested;
        @AuraEnabled public Decimal totalApproved;
        @AuraEnabled public String totalReason;
    }

    public class BudgetData {
        @AuraEnabled public List<BudgetSection> sections = new List<BudgetSection>();
        @AuraEnabled public Boolean hasCoordinator = false;
        @AuraEnabled public Decimal grandTotalCost;
        @AuraEnabled public Decimal totalApprovedAmount;
        @AuraEnabled public String budgetRevisionStatus;
    }

    // Requested amounts always come live from the coordinator's APA; approved amount / reason
    // are pre-filled from any previously saved Expense_Detail__c rows.
    @AuraEnabled
    public static BudgetData getBudgetData(Id proposalId){
        System.debug('getBudgetData proposalId: ' + proposalId);
        BudgetData data = new BudgetData();

        Set<String> fields = new Set<String>(TOTAL_FIELD_BY_TYPE.values());
        for(List<String> head : BUDGET_HEADS){
            fields.add(head[2]);
            for(Integer i = 3; i < head.size(); i++){
                fields.add(head[i]);
            }
        }
        List<SObject> apas = Database.query(
            'SELECT ' + String.join(new List<String>(fields), ',')
            + ' FROM Applicant_Proposal_Association__c'
            + ' WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true'
            + ' ORDER BY CreatedDate ASC LIMIT 1'
        );
        if(apas.isEmpty()){
            return data;
        }
        data.hasCoordinator = true;
        SObject apa = apas[0];

        // Rows saved before Type__c existed have a blank type and were all "Transferable".
        Map<String, Expense_Detail__c> existing = new Map<String, Expense_Detail__c>();
        for(Expense_Detail__c ed : [
            SELECT Id, Type__c, Budget_Head__c, Approved_Amount__c, Reason__c,
                   Approved_Year1_Amount__c, Approved_Year2_Amount__c, Approved_Year3_Amount__c,
                   Approved_Year4_Amount__c, Approved_Year5_Amount__c
            FROM Expense_Detail__c
            WHERE Proposal__c = :proposalId
        ]){
            existing.put(rowKey(ed.Type__c, ed.Budget_Head__c), ed);
        }

        Proposal__c prop = [
            SELECT Total_Transfer_Approved_Amount__c, Reason_for_Approved_Amount__c,
                   Total_Ring_Fenced_Approved_Amount__c, Reason_for_Ring_Fenced_Approved_Amount__c,
                   Grand_Total_Cost__c, Total_Approved_Amount__c, Budget_Revision_Status__c
            FROM Proposal__c WHERE Id = :proposalId LIMIT 1
        ];
        data.grandTotalCost = prop.Grand_Total_Cost__c;
        data.totalApprovedAmount = prop.Total_Approved_Amount__c;
        data.budgetRevisionStatus = prop.Budget_Revision_Status__c;

        BudgetSection transferable = newSection(TYPE_TRANSFERABLE, apa);
        transferable.totalApproved = prop.Total_Transfer_Approved_Amount__c;
        transferable.totalReason = prop.Reason_for_Approved_Amount__c;
        BudgetSection ringFenced = newSection(TYPE_RING_FENCED, apa);
        ringFenced.totalApproved = prop.Total_Ring_Fenced_Approved_Amount__c;
        ringFenced.totalReason = prop.Reason_for_Ring_Fenced_Approved_Amount__c;

        for(List<String> head : BUDGET_HEADS){
            BudgetRow row = new BudgetRow();
            row.budgetHead = head[1];
            row.requestedAmount = toDecimal(apa.get(head[2]));
            for(Integer i = 3; i < head.size(); i++){
                row.yearRequested.add(toDecimal(apa.get(head[i])));
            }
            Expense_Detail__c ed = existing.get(rowKey(head[0], head[1]));
            if(ed == null && head[1] == 'Flexible Funding'){
                ed = existing.get(rowKey(head[0], 'Total FA Cost')); // head's former name; saving renames the same record
            }
            if(ed != null){
                row.expenseId = ed.Id;
                row.approvedAmount = ed.Approved_Amount__c;
                row.reason = ed.Reason__c;
                row.yearApproved.add(ed.Approved_Year1_Amount__c);
                row.yearApproved.add(ed.Approved_Year2_Amount__c);
                row.yearApproved.add(ed.Approved_Year3_Amount__c);
                row.yearApproved.add(ed.Approved_Year4_Amount__c);
                row.yearApproved.add(ed.Approved_Year5_Amount__c);
            }
            BudgetSection target = head[0] == TYPE_RING_FENCED ? ringFenced : transferable;
            target.rows.add(row);
        }

        data.sections.add(transferable);
        data.sections.add(ringFenced);
        System.debug('getBudgetData transferable: ' + transferable.rows.size() + ' ringFenced: ' + ringFenced.rows.size());
        return data;
    }

    @AuraEnabled
    public static void saveBudget(Id proposalId, String sectionsJson){
        System.debug('saveBudget proposalId: ' + proposalId + ' sectionsJson: ' + sectionsJson);
        try {
            // Sections arrive as a JSON string: Aura does not reliably bind List<InnerClass> params from LWC.
            List<BudgetSection> sections = (List<BudgetSection>) JSON.deserialize(sectionsJson, List<BudgetSection>.class);
            Map<String, List<Decimal>> yearValuesByHead = getYearValuesByHead(proposalId);

            List<Expense_Detail__c> toUpsert = new List<Expense_Detail__c>();
            Proposal__c prop = new Proposal__c(Id = proposalId);
            Decimal grandApproved = 0;
            for(BudgetSection section : sections){
                grandApproved += section.totalApproved == null ? 0 : section.totalApproved;
                for(BudgetRow r : section.rows){
                    if(r.approvedAmount != null && r.approvedAmount > (r.requestedAmount == null ? 0 : r.requestedAmount)){
                        throw new AuraHandledException('Approved Amount for "' + r.budgetHead + '" cannot be greater than the Amount Requested.');
                    }
                    Expense_Detail__c ed = new Expense_Detail__c(
                        Id = r.expenseId,
                        Type__c = section.sectionType,
                        Budget_Head__c = r.budgetHead,
                        Requested_Amount__c = r.requestedAmount,
                        Approved_Amount__c = r.approvedAmount,
                        Reduction_Percentage__c = reductionPercentage(r.requestedAmount, r.approvedAmount),
                        Reason__c = r.reason
                    );
                    List<Decimal> yearValues = yearValuesByHead.get(r.budgetHead);
                    if(yearValues != null){
                        for(Integer i = 0; i < YEAR_AMOUNT_FIELDS.size(); i++){
                            ed.put(YEAR_AMOUNT_FIELDS[i], yearValues[i]);
                        }
                        List<Decimal> approvedYearValues = distributeApprovedAmount(r.approvedAmount, yearValues);
                        for(Integer i = 0; i < APPROVED_YEAR_AMOUNT_FIELDS.size(); i++){
                            ed.put(APPROVED_YEAR_AMOUNT_FIELDS[i], approvedYearValues[i]);
                        }
                    }
                    if(r.expenseId == null){
                        ed.Proposal__c = proposalId; // master-detail: settable on insert only
                    }
                    toUpsert.add(ed);
                }
                if(section.sectionType == TYPE_RING_FENCED){
                    prop.Total_Ring_Fenced_Requested_Amount__c = section.totalRequested;
                    prop.Total_Ring_Fenced_Approved_Amount__c = section.totalApproved;
                    prop.Reason_for_Ring_Fenced_Approved_Amount__c = section.totalReason;
                } else {
                    prop.Total_Transfer_Request_Amount__c = section.totalRequested;
                    prop.Total_Transfer_Approved_Amount__c = section.totalApproved;
                    prop.Reason_for_Approved_Amount__c = section.totalReason;
                }
            }
            prop.Total_Approved_Amount__c = grandApproved; // Transferable + Ring Fenced approved
            prop.Budget_Revision_Status__c = 'Submitted';
            prop.Pre_Award_Budget_Revision_Date__c = Date.today();
            upsert toUpsert;

            // Drop rows saved before Type__c existed that no longer map to a head (e.g. WOHI Allowance moved to Ring Fenced).
            Set<Id> keptIds = new Map<Id, Expense_Detail__c>(toUpsert).keySet();
            delete [
                SELECT Id FROM Expense_Detail__c
                WHERE Proposal__c = :proposalId AND Type__c = null AND Id NOT IN :keptIds
            ];

            update prop;
        } catch(AuraHandledException e){
            throw e; // keep the validation message intact
        } catch(Exception e){
            System.debug('saveBudget error: ' + e.getMessage());
            throw new AuraHandledException(e.getMessage());
        }
    }

    // Budget Head label -> its 5 Year1-5 requested amounts, read fresh from the coordinator APA
    // (not trusted from the client JSON) - feeds Expense_Detail__c.Requested_Year1_Amount__c..Year5.
    private static Map<String, List<Decimal>> getYearValuesByHead(Id proposalId){
        Map<String, List<Decimal>> result = new Map<String, List<Decimal>>();

        Set<String> fields = new Set<String>();
        for(List<String> head : BUDGET_HEADS){
            for(Integer i = 3; i < head.size(); i++){
                fields.add(head[i]);
            }
        }
        List<SObject> apas = Database.query(
            'SELECT ' + String.join(new List<String>(fields), ',')
            + ' FROM Applicant_Proposal_Association__c'
            + ' WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true'
            + ' ORDER BY CreatedDate ASC LIMIT 1'
        );
        if(apas.isEmpty()){
            return result;
        }
        SObject apa = apas[0];

        for(List<String> head : BUDGET_HEADS){
            List<Decimal> yearValues = new List<Decimal>();
            for(Integer i = 3; i < head.size(); i++){
                yearValues.add(toDecimal(apa.get(head[i])));
            }
            result.put(head[1], yearValues);
        }
        return result;
    }

    // How much the Grant Team reduced the Approved Amount below the Requested Amount, as a percent
    // (e.g. Requested 50k, Approved 40k -> 20.00). Null/0 Requested or null Approved -> 0; a
    // negative result (Approved > Requested) can't happen, that's rejected above.
    private static Decimal reductionPercentage(Decimal requestedAmount, Decimal approvedAmount){
        if(requestedAmount == null || requestedAmount == 0 || approvedAmount == null){
            return 0;
        }
        return (1 - (approvedAmount / requestedAmount)) * 100;
    }

    // Splits one Approved Amount across the years the applicant actually requested money in, in
    // proportion to each year's share of the Requested Amount (e.g. Approved 10k of a 20k request
    // split 10k/10k across Year1/Year2 -> 5k/5k). A year never requested stays 0 even if the Grant
    // Team approved something (can't happen: Approved can't exceed Requested, enforced above).
    // Rounding remainder is absorbed by the last year with a non-zero request, so the 5 values
    // always sum to exactly the Approved Amount.
    private static List<Decimal> distributeApprovedAmount(Decimal approvedAmount, List<Decimal> requestedYearValues){
        List<Decimal> result = new List<Decimal>{0, 0, 0, 0, 0};
        if(approvedAmount == null || approvedAmount == 0){
            return result;
        }

        Decimal requestedTotal = 0;
        Integer lastNonZeroIndex = -1;
        for(Integer i = 0; i < requestedYearValues.size(); i++){
            Decimal requestedYear = requestedYearValues[i] == null ? 0 : requestedYearValues[i];
            requestedTotal += requestedYear;
            if(requestedYear != 0){
                lastNonZeroIndex = i;
            }
        }
        if(requestedTotal == 0 || lastNonZeroIndex == -1){
            return result;
        }

        Decimal ratio = approvedAmount / requestedTotal;
        Decimal runningSum = 0;
        for(Integer i = 0; i < requestedYearValues.size(); i++){
            if(i == lastNonZeroIndex){
                result[i] = (approvedAmount - runningSum).setScale(2);
            } else {
                Decimal requestedYear = requestedYearValues[i] == null ? 0 : requestedYearValues[i];
                Decimal part = (requestedYear * ratio).setScale(2);
                result[i] = part;
                runningSum += part;
            }
        }
        return result;
    }

    private static BudgetSection newSection(String sectionType, SObject apa){
        BudgetSection section = new BudgetSection();
        section.sectionType = sectionType;
        section.totalRequested = toDecimal(apa.get(TOTAL_FIELD_BY_TYPE.get(sectionType)));
        return section;
    }

    private static String rowKey(String type, String budgetHead){
        return (String.isBlank(type) ? TYPE_TRANSFERABLE : type) + '|' + budgetHead;
    }

    private static Decimal toDecimal(Object value){
        return value == null ? 0 : (Decimal) value;
    }
}