// Budget Revision for the Collaborative Applications > Award tab (clone of ProposalBudgetRevisionController, which stays
// untouched for the other schemes). Differences from the original:
//  - Ring Fenced has only "Host Institution Salary"; its requested amount is the sum, over ALL the proposal's
//    Applicant_Proposal_Association__c records, of Personal_Support_Tab_Cost_Year1..5__c.
//  - Transferable also has "Internship Training" and "Faculty Training" (Total_Internship_Training_Cost__c /
//    Total_Faculty_Training_Cost__c of the main APA).
//  - The main APA is the Team Lead PI one (PI_Role__c = 'Team Lead PI'), not Is_Coordinator__c.
// Everything else (where the data is read from and where the approved amounts / reasons are stored) is the same.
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

    // Requested amounts always come live from the Applicant_Proposal_Association__c records; approved amount / reason
    // are pre-filled from any previously saved Expense_Detail__c rows.
    @AuraEnabled
    public static BudgetData getBudgetData(Id proposalId){
        BudgetData data = new BudgetData();

        Set<String> fields = new Set<String>{TRANSFER_TOTAL_FIELD};
        for(List<String> head : TRANSFERABLE_HEADS){
            fields.add(head[1]);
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

        BudgetSection transferable = new BudgetSection();
        transferable.sectionType = TYPE_TRANSFERABLE;
        transferable.totalApproved = prop.Total_Transfer_Approved_Amount__c;
        transferable.totalReason = prop.Reason_for_Approved_Amount__c;
        Decimal transferableTotal = toDecimal(apa.get(TRANSFER_TOTAL_FIELD));

        for(List<String> head : TRANSFERABLE_HEADS){
            BudgetRow row = new BudgetRow();
            row.budgetHead = head[0];
            row.requestedAmount = toDecimal(apa.get(head[1]));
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
        hostSalary.requestedAmount = hostSalaryTotal(proposalId);
        applySaved(hostSalary, existing.get(rowKey(TYPE_RING_FENCED, HOST_SALARY_HEAD)));
        ringFenced.rows.add(hostSalary);
        ringFenced.totalRequested = hostSalary.requestedAmount;

        data.sections.add(transferable);
        data.sections.add(ringFenced);
        return data;
    }

    @AuraEnabled
    public static void saveBudget(Id proposalId, String sectionsJson){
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

    // Sum of Personal_Support_Tab_Cost_Year1..5__c over every Applicant_Proposal_Association__c of the proposal.
    private static Decimal hostSalaryTotal(Id proposalId){
        Decimal total = 0;
        for(Applicant_Proposal_Association__c apa : [
            SELECT Personal_Support_Tab_Cost_Year1__c, Personal_Support_Tab_Cost_Year2__c, Personal_Support_Tab_Cost_Year3__c,
                   Personal_Support_Tab_Cost_Year4__c, Personal_Support_Tab_Cost_Year5__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
        ]){
            total += toDecimal(apa.Personal_Support_Tab_Cost_Year1__c) + toDecimal(apa.Personal_Support_Tab_Cost_Year2__c)
                + toDecimal(apa.Personal_Support_Tab_Cost_Year3__c) + toDecimal(apa.Personal_Support_Tab_Cost_Year4__c)
                + toDecimal(apa.Personal_Support_Tab_Cost_Year5__c);
        }
        return total;
    }

    private static void applySaved(BudgetRow row, Expense_Detail__c ed){
        if(ed != null){
            row.expenseId = ed.Id;
            row.approvedAmount = ed.Approved_Amount__c;
            row.reason = ed.Reason__c;
        }
    }

    private static String rowKey(String type, String budgetHead){
        return (String.isBlank(type) ? TYPE_TRANSFERABLE : type) + '|' + budgetHead;
    }

    private static Decimal toDecimal(Object value){
        return value == null ? 0 : (Decimal) value;
    }
}