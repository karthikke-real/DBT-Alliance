// Budget Revision for the Collaborative Applications > Award tab (clone of ProposalBudgetRevisionController, which stays
// untouched for the other schemes). Differences from the original:
//  - Ring Fenced has only "Host Institution Salary"; its requested amount is the sum, over ALL the proposal's
//    Applicant_Proposal_Association__c records, of Personal_Support_Tab_Cost_Year1..5__c.
//  - Transferable also has "Internship Training" and "Faculty Training" (Total_Internship_Training_Cost__c /
//    Total_Faculty_Training_Cost__c of the main APA).
//  - The main APA is the Team Lead PI one (PI_Role__c = 'Team Lead PI'), not Is_Coordinator__c.
// Everything else (where the data is read from and where the approved amounts / reasons are stored) is the same,
// including the read-only year-wise Requested / Approved breakdown. The screen shows as many years as the scheme
// lasts (Scheme_Items__c.Duration__c). The approved amount is entered once per head and split across the years in
// proportion to the requested amounts.
public without sharing class CollabBudgetRevisionCtrl {

    public static final String TYPE_TRANSFERABLE = 'Transferable';
    public static final String TYPE_RING_FENCED = 'Ring Fenced';
    public static final String HOST_SALARY_HEAD = 'Host Institution Salary';

    // {Budget Head label, formula field on the main (Team Lead PI) Applicant_Proposal_Association__c} in display order.
    // The Ring Fenced head is not here: it is summed over all APAs (see hostSalaryTotal).
    private static final List<List<String>> TRANSFERABLE_HEADS = new List<List<String>>{
        new List<String>{'Staff', 'Staff_Total__c'},
        new List<String>{'Materials and Consumables', 'Materials_and_Consumables_Total__c'},
        new List<String>{'Equipment', 'Equipment_Total__c'},
        new List<String>{'Access Charges', 'Access_Charges_Total__c'},
        new List<String>{'Animal - Purchase Cost', 'Purchase_Cost_Total__c'},
        new List<String>{'Animal - Experimental Procedure Cost', 'Exp_Procedure_Cost_Total__c'},
        new List<String>{'Animal - Maintenance Cost', 'Maintenance_Cost_Total__c'},
        new List<String>{'Animal - Associated Cost', 'Animal_Associated_Cost_Total__c'},
        new List<String>{'Travel to Meeting', 'Travel_to_Meeting_Cost_Total__c'},
        new List<String>{'Miscellaneous', 'Miscellaneous_Total__c'},
        new List<String>{'Flexible Funding', 'Total_FA_cost__c'},
        new List<String>{'Internship Training', 'Total_Internship_Training_Cost__c'},
        new List<String>{'Faculty Training', 'Total_Faculty_Training_Cost__c'}
    };

    private static final String TRANSFER_TOTAL_FIELD = 'Total_Transfer_Amount__c';
    private static final Integer MAX_YEARS = 5;

    // Budget Head -> its Year 1-5 fields on the Team Lead PI's Applicant_Proposal_Association__c.
    private static final Map<String, List<String>> YEAR_FIELDS = new Map<String, List<String>>{
        'Staff' => years('Staff_Year{0}__c'),
        'Materials and Consumables' => years('Materials_and_Consumables_Year{0}__c'),
        'Equipment' => years('Equipment_Year{0}__c'),
        'Access Charges' => years('Access_Charges_Year{0}__c'),
        'Animal - Purchase Cost' => years('Purchase_cost_Year{0}__c'),
        'Animal - Experimental Procedure Cost' => years('Exp_Procedure_cost_Year{0}__c'),
        'Animal - Maintenance Cost' => years('Maintenance_cost_Year{0}__c'),
        'Animal - Associated Cost' => years('Animal_Associated_cost_Year{0}__c'),
        'Travel to Meeting' => years('Travel_to_Meeting_Cost_Year{0}__c'),
        'Miscellaneous' => years('Miscellaneous_Year{0}__c'),
        'Flexible Funding' => years('FA_for_Year{0}__c'),
        'Internship Training' => years('Internship_Training_Cost_Year_{0}__c'),
        'Faculty Training' => years('Faculty_Training_Cost_Year_{0}__c')
    };

    private static final List<String> REQUESTED_YEAR_AMOUNT_FIELDS = years('Requested_Year{0}_Amount__c');
    private static final List<String> APPROVED_YEAR_AMOUNT_FIELDS = years('Approved_Year{0}_Amount__c');

    private static List<String> years(String pattern){
        List<String> names = new List<String>();
        for(Integer year = 1; year <= 5; year++){
            names.add(pattern.replace('{0}', String.valueOf(year)));
        }
        return names;
    }

    public class BudgetRow {
        @AuraEnabled public Id expenseId;
        @AuraEnabled public String budgetHead;
        @AuraEnabled public Decimal requestedAmount;
        @AuraEnabled public Decimal approvedAmount;
        @AuraEnabled public String reason;
        // Read-only Year 1-5 breakdown: requested comes live from the APA records, approved from the split saved on
        // Expense_Detail__c (left empty until saved; the screen then previews the same split).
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
        @AuraEnabled public Integer yearCount;
    }

    // Requested amounts always come live from the Applicant_Proposal_Association__c records; approved amount / reason
    // are pre-filled from any previously saved Expense_Detail__c rows.
    @AuraEnabled
    public static BudgetData getBudgetData(Id proposalId){
        BudgetData data = new BudgetData();

        Set<String> fields = new Set<String>{TRANSFER_TOTAL_FIELD};
        for(List<String> head : TRANSFERABLE_HEADS){
            fields.add(head[1]);
            fields.addAll(YEAR_FIELDS.get(head[0]));
        }
        List<SObject> apas = Database.query(
            'SELECT ' + String.join(new List<String>(fields), ',')
            + ' FROM Applicant_Proposal_Association__c'
            + ' WHERE Proposal__c = :proposalId AND PI_Role__c = \'Team Lead PI\''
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
                   Grand_Total_Cost__c, Total_Approved_Amount__c
            FROM Proposal__c WHERE Id = :proposalId LIMIT 1
        ];
        data.grandTotalCost = prop.Grand_Total_Cost__c;
        data.totalApprovedAmount = prop.Total_Approved_Amount__c;

        BudgetSection transferable = new BudgetSection();
        transferable.sectionType = TYPE_TRANSFERABLE;
        transferable.totalApproved = prop.Total_Transfer_Approved_Amount__c;
        transferable.totalReason = prop.Reason_for_Approved_Amount__c;
        Decimal transferableTotal = toDecimal(apa.get(TRANSFER_TOTAL_FIELD));

        for(List<String> head : TRANSFERABLE_HEADS){
            BudgetRow row = new BudgetRow();
            row.budgetHead = head[0];
            row.requestedAmount = toDecimal(apa.get(head[1]));
            row.yearRequested = yearValues(apa, head[0]);
            Expense_Detail__c ed = existing.get(rowKey(TYPE_TRANSFERABLE, head[0]));
            if(ed == null && head[0] == 'Flexible Funding'){
                ed = existing.get(rowKey(TYPE_TRANSFERABLE, 'Total FA Cost')); // head's former name; saving renames the same record
            }
            applySaved(row, ed);
            transferable.rows.add(row);
            if(head[0] == 'Internship Training' || head[0] == 'Faculty Training'){
                transferableTotal += row.requestedAmount; // not part of the APA's Total_Transfer_Amount__c formula
            }
        }
        transferable.totalRequested = transferableTotal;

        BudgetSection ringFenced = new BudgetSection();
        ringFenced.sectionType = TYPE_RING_FENCED;
        ringFenced.totalApproved = prop.Total_Ring_Fenced_Approved_Amount__c;
        ringFenced.totalReason = prop.Reason_for_Ring_Fenced_Approved_Amount__c;
        BudgetRow hostSalary = new BudgetRow();
        hostSalary.budgetHead = HOST_SALARY_HEAD;
        hostSalary.yearRequested = hostSalaryByYear(proposalId);
        hostSalary.requestedAmount = sum(hostSalary.yearRequested);
        applySaved(hostSalary, existing.get(rowKey(TYPE_RING_FENCED, HOST_SALARY_HEAD)));
        ringFenced.rows.add(hostSalary);
        ringFenced.totalRequested = hostSalary.requestedAmount;

        data.sections.add(transferable);
        data.sections.add(ringFenced);
        data.yearCount = yearCount(proposalId, data.sections);
        return data;
    }

    @AuraEnabled
    public static void saveBudget(Id proposalId, String sectionsJson){
        try {
            // Sections arrive as a JSON string: Aura does not reliably bind List<InnerClass> params from LWC.
            List<BudgetSection> sections = (List<BudgetSection>) JSON.deserialize(sectionsJson, List<BudgetSection>.class);

            Map<String, List<Decimal>> requestedByHead = requestedYearsByHead(proposalId);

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
                    // Year-wise amounts are worked out here from the records, not taken from the screen.
                    List<Decimal> requestedYears = requestedByHead.get(r.budgetHead);
                    if(requestedYears != null){
                        List<Decimal> approvedYears = distributeApprovedAmount(r.approvedAmount, requestedYears);
                        for(Integer i = 0; i < MAX_YEARS; i++){
                            ed.put(REQUESTED_YEAR_AMOUNT_FIELDS[i], requestedYears[i]);
                            ed.put(APPROVED_YEAR_AMOUNT_FIELDS[i], approvedYears[i]);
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
            prop.Budget_Revision_Status__c = 'Submitted'; // the Pre-Award tab's Send Email needs this
            prop.Pre_Award_Budget_Revision_Date__c = Date.today();
            upsert toUpsert;

            // Drop rows saved before Type__c existed that no longer map to a head.
            Set<Id> keptIds = new Map<Id, Expense_Detail__c>(toUpsert).keySet();
            delete [
                SELECT Id FROM Expense_Detail__c
                WHERE Proposal__c = :proposalId AND Type__c = null AND Id NOT IN :keptIds
            ];

            update prop;
        } catch(AuraHandledException e){
            throw e; // keep the validation message intact
        } catch(Exception e){
            throw new AuraHandledException(e.getMessage());
        }
    }

    // Host Institution Salary per year: Personal_Support_Tab_Cost_Year1..5__c added up over every
    // Applicant_Proposal_Association__c of the proposal.
    private static List<Decimal> hostSalaryByYear(Id proposalId){
        List<Decimal> totals = new List<Decimal>{0, 0, 0, 0, 0};
        for(Applicant_Proposal_Association__c apa : [
            SELECT Personal_Support_Tab_Cost_Year1__c, Personal_Support_Tab_Cost_Year2__c, Personal_Support_Tab_Cost_Year3__c,
                   Personal_Support_Tab_Cost_Year4__c, Personal_Support_Tab_Cost_Year5__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
        ]){
            for(Integer i = 0; i < MAX_YEARS; i++){
                totals[i] += toDecimal(apa.get('Personal_Support_Tab_Cost_Year' + (i + 1) + '__c'));
            }
        }
        return totals;
    }

    private static List<Decimal> yearValues(SObject apa, String budgetHead){
        List<Decimal> values = new List<Decimal>();
        for(String field : YEAR_FIELDS.get(budgetHead)){
            values.add(toDecimal(apa.get(field)));
        }
        return values;
    }

    // Budget Head -> requested Year 1-5 amounts, read fresh from the records when saving.
    private static Map<String, List<Decimal>> requestedYearsByHead(Id proposalId){
        Map<String, List<Decimal>> result = new Map<String, List<Decimal>>{ HOST_SALARY_HEAD => hostSalaryByYear(proposalId) };
        Set<String> fields = new Set<String>();
        for(List<String> names : YEAR_FIELDS.values()){
            fields.addAll(names);
        }
        List<SObject> apas = Database.query(
            'SELECT ' + String.join(new List<String>(fields), ',')
            + ' FROM Applicant_Proposal_Association__c'
            + ' WHERE Proposal__c = :proposalId AND PI_Role__c = \'Team Lead PI\''
            + ' ORDER BY CreatedDate ASC LIMIT 1'
        );
        if(!apas.isEmpty()){
            for(String budgetHead : YEAR_FIELDS.keySet()){
                result.put(budgetHead, yearValues(apas[0], budgetHead));
            }
        }
        return result;
    }

    // Year columns to show: the scheme's duration (5 when it is not set). A later year that holds a requested
    // amount is shown too, so the years always add up to the figures on screen.
    private static Integer yearCount(Id proposalId, List<BudgetSection> sections){
        Proposal__c proposal = [
            SELECT Yearly_Scheme__r.Scheme_Items__r.Duration__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1
        ];
        Decimal duration = proposal.Yearly_Scheme__r == null || proposal.Yearly_Scheme__r.Scheme_Items__r == null
            ? null : proposal.Yearly_Scheme__r.Scheme_Items__r.Duration__c;
        Integer count = duration == null || duration < 1 ? MAX_YEARS
            : Math.min(duration.round(System.RoundingMode.CEILING).intValue(), MAX_YEARS);
        for(BudgetSection section : sections){
            for(BudgetRow row : section.rows){
                for(Integer i = count; i < row.yearRequested.size(); i++){
                    if(row.yearRequested[i] != 0){
                        count = i + 1;
                    }
                }
            }
        }
        return count;
    }

    private static Decimal sum(List<Decimal> values){
        Decimal total = 0;
        for(Decimal value : values){
            total += value;
        }
        return total;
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

    private static void applySaved(BudgetRow row, Expense_Detail__c ed){
        if(ed != null){
            row.expenseId = ed.Id;
            row.approvedAmount = ed.Approved_Amount__c;
            row.reason = ed.Reason__c;
            List<Decimal> saved = new List<Decimal>();
            Boolean hasSplit = false;
            for(String field : APPROVED_YEAR_AMOUNT_FIELDS){
                Decimal value = (Decimal) ed.get(field);
                hasSplit = hasSplit || value != null;
                saved.add(value);
            }
            if(hasSplit){
                row.yearApproved = saved;
            }
        }
    }

    private static String rowKey(String type, String budgetHead){
        return (String.isBlank(type) ? TYPE_TRANSFERABLE : type) + '|' + budgetHead;
    }

    private static Decimal toDecimal(Object value){
        return value == null ? 0 : (Decimal) value;
    }
}