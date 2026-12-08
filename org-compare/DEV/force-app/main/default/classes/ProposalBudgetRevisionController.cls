public without sharing class ProposalBudgetRevisionController {

    public static final String TYPE_TRANSFERABLE = 'Transferable';
    public static final String TYPE_RING_FENCED = 'Ring Fenced';

    // {Expense_Detail__c.Type__c, Budget Head label, formula field on Applicant_Proposal_Association__c} in display order
    private static final List<List<String>> BUDGET_HEADS = new List<List<String>>{
        new List<String>{TYPE_TRANSFERABLE, 'Staff', 'Staff_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Materials and Consumables', 'Materials_and_Consumables_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Equipment', 'Equipment_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Access Charges', 'Access_Charges_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Purchase Cost', 'Purchase_Cost_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Experimental Procedure Cost', 'Exp_Procedure_Cost_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Maintenance Cost', 'Maintenance_Cost_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Animal - Associated Cost', 'Animal_Associated_Cost_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Travel to Meeting', 'Travel_to_Meeting_Cost_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Miscellaneous', 'Miscellaneous_Total__c'},
        new List<String>{TYPE_TRANSFERABLE, 'Flexible Funding', 'Total_FA_cost__c'},
        new List<String>{TYPE_RING_FENCED, 'WOHI Allowance', 'WOHI_Allowance_Total__c'},
        new List<String>{TYPE_RING_FENCED, 'Host Institution Salary', 'Total_Host_Salary__c'},
        new List<String>{TYPE_RING_FENCED, 'IA Salary', 'Total_IA_Salary__c'},
        new List<String>{TYPE_RING_FENCED, 'WOHI Period Salary', 'Total_Personal_Salary__c'}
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
            SELECT Id, Type__c, Budget_Head__c, Approved_Amount__c, Reason__c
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
            Expense_Detail__c ed = existing.get(rowKey(head[0], head[1]));
            if(ed == null && head[1] == 'Flexible Funding'){
                ed = existing.get(rowKey(head[0], 'Total FA Cost')); // head's former name; saving renames the same record
            }
            if(ed != null){
                row.expenseId = ed.Id;
                row.approvedAmount = ed.Approved_Amount__c;
                row.reason = ed.Reason__c;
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
                        Reason__c = r.reason
                    );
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