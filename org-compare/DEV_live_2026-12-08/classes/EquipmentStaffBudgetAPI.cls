/**
 * Portal endpoint returning an APA's Equipment and Staff budget, each with the matching
 * Expense Detail record(s) of the APA's Proposal. The two are returned separately.
 *
 * GET /services/apexrest/EquipmentStaffBudget/get?apaId=<Id>
 */
@RestResource(urlMapping='/EquipmentStaffBudget/get/*')
global without sharing class EquipmentStaffBudgetAPI {

    private static final String EQUIPMENT_HEAD = 'Equipment';
    private static final String STAFF_HEAD = 'Staff';
    private static final String STAFF_RECORD_TYPE = 'Staff';

    @HttpGet
    global static ResponseWrapper getEquipmentStaffBudget() {
        ResponseWrapper response = new ResponseWrapper();

        try {
            String apaId = RestContext.request.params.get('apaId');
            if (String.isBlank(apaId)) {
                response.message = 'apaId must be provided.';
                return response;
            }

            List<Applicant_Proposal_Association__c> apaList = [
                SELECT Id, Proposal__c, Proposal__r.Overall_Spent_Equipment__c, Proposal__r.Overall_Spent_Staff__c
                FROM Applicant_Proposal_Association__c
                WHERE Id = :apaId
                LIMIT 1
            ];
            if (apaList.isEmpty()) {
                response.message = 'No Applicant Proposal Association found for the given apaId.';
                return response;
            }
            Applicant_Proposal_Association__c apa = apaList[0];

            response.apaId = apa.Id;
            response.proposalId = apa.Proposal__c;
            response.equipment = new EquipmentSection();
            response.equipment.overallSpent = apa.Proposal__r?.Overall_Spent_Equipment__c;
            response.equipment.records = getEquipment(apa.Id);
            response.staffBudget = new StaffSection();
            response.staffBudget.overallSpent = apa.Proposal__r?.Overall_Spent_Staff__c;
            response.staffBudget.records = getStaffBudget(apa.Id);

            // one query for both heads, split between the two sections
            if (apa.Proposal__c != null) {
                for (Expense_Detail__c detail : [
                    SELECT Id, Name, Budget_Head__c, Type__c,
                           Approved_Year1_Amount__c, Approved_Year2_Amount__c, Approved_Year3_Amount__c,
                           Approved_Year4_Amount__c, Approved_Year5_Amount__c, Approved_Amount__c
                    FROM Expense_Detail__c
                    WHERE Proposal__c = :apa.Proposal__c
                    AND Budget_Head__c IN (:EQUIPMENT_HEAD, :STAFF_HEAD)
                    ORDER BY CreatedDate, Name
                ]) {
                    if (EQUIPMENT_HEAD.equalsIgnoreCase(detail.Budget_Head__c)) {
                        response.equipment.expenseDetails.add(new ExpenseDetailWrapper(detail));
                    } else {
                        response.staffBudget.expenseDetails.add(new ExpenseDetailWrapper(detail));
                    }
                }
            }

            response.success = true;
            response.message = 'Equipment and Staff budget fetched successfully.';
        } catch (Exception e) {
            response = new ResponseWrapper();
            response.message = 'Error while fetching Equipment and Staff budget: ' + e.getMessage();
        }
        return response;
    }

    private static List<EquipmentWrapper> getEquipment(Id apaId) {
        List<EquipmentWrapper> records = new List<EquipmentWrapper>();
        for (Equipment__c equipment : [
            SELECT Id, Name, Equipment_Name__c, Cost_per_Item__c, Quantity__c, Maintain_Charges__c,
                   Contribution_from_other_sources__c, Total_Charges__c, Year_Required__c
            FROM Equipment__c
            WHERE Applicant_Proposal_Association__c = :apaId
            ORDER BY CreatedDate, Name
        ]) {
            records.add(new EquipmentWrapper(equipment));
        }
        return records;
    }

    private static List<StaffBudgetWrapper> getStaffBudget(Id apaId) {
        List<StaffBudgetWrapper> records = new List<StaffBudgetWrapper>();
        for (Staff_Budget__c staff : [
            SELECT Id, Name, Job_Title__c, Year_1__c, Year_2__c, Year_3__c, Year_4__c, Year_5__c,
                   Total__c, Start_Date__c, End_Date__c
            FROM Staff_Budget__c
            WHERE Applicant_Proposal_Association__c = :apaId
            AND RecordType.DeveloperName = :STAFF_RECORD_TYPE
            ORDER BY CreatedDate, Name
        ]) {
            records.add(new StaffBudgetWrapper(staff));
        }
        return records;
    }

    global class ResponseWrapper {
        global Boolean success = false;
        global String message;
        global Id apaId;
        global Id proposalId;
        global EquipmentSection equipment;
        global StaffSection staffBudget;
    }

    global class EquipmentSection {
        // Overall_Spent_Equipment__c of the Proposal
        global Decimal overallSpent;
        global List<EquipmentWrapper> records = new List<EquipmentWrapper>();
        global List<ExpenseDetailWrapper> expenseDetails = new List<ExpenseDetailWrapper>();
    }

    global class StaffSection {
        // Overall_Spent_Staff__c of the Proposal
        global Decimal overallSpent;
        global List<StaffBudgetWrapper> records = new List<StaffBudgetWrapper>();
        global List<ExpenseDetailWrapper> expenseDetails = new List<ExpenseDetailWrapper>();
    }

    global class EquipmentWrapper {
        global Id id;
        global String name;
        global String equipmentName;
        global Decimal costPerItem;
        global Decimal quantity;
        global Decimal maintainCharges;
        global Decimal contributionFromOtherSources;
        global Decimal totalCharges;
        global String yearRequired;

        private EquipmentWrapper(Equipment__c record) {
            id = record.Id;
            name = record.Name;
            equipmentName = record.Equipment_Name__c;
            costPerItem = record.Cost_per_Item__c;
            quantity = record.Quantity__c;
            maintainCharges = record.Maintain_Charges__c;
            contributionFromOtherSources = record.Contribution_from_other_sources__c;
            totalCharges = record.Total_Charges__c;
            yearRequired = record.Year_Required__c;
        }
    }

    global class StaffBudgetWrapper {
        global Id id;
        global String name;
        global String jobTitle;
        global Decimal year1;
        global Decimal year2;
        global Decimal year3;
        global Decimal year4;
        global Decimal year5;
        global Decimal total;
        global Date startDate;
        global Date endDate;

        private StaffBudgetWrapper(Staff_Budget__c record) {
            id = record.Id;
            name = record.Name;
            jobTitle = record.Job_Title__c;
            year1 = record.Year_1__c;
            year2 = record.Year_2__c;
            year3 = record.Year_3__c;
            year4 = record.Year_4__c;
            year5 = record.Year_5__c;
            total = record.Total__c;
            startDate = record.Start_Date__c;
            endDate = record.End_Date__c;
        }
    }

    global class ExpenseDetailWrapper {
        global Id id;
        global String name;
        global String budgetHead;
        global String type;
        global Decimal approvedYear1Amount;
        global Decimal approvedYear2Amount;
        global Decimal approvedYear3Amount;
        global Decimal approvedYear4Amount;
        global Decimal approvedYear5Amount;
        global Decimal approvedAmount;

        private ExpenseDetailWrapper(Expense_Detail__c record) {
            id = record.Id;
            name = record.Name;
            budgetHead = record.Budget_Head__c;
            type = record.Type__c;
            approvedYear1Amount = record.Approved_Year1_Amount__c;
            approvedYear2Amount = record.Approved_Year2_Amount__c;
            approvedYear3Amount = record.Approved_Year3_Amount__c;
            approvedYear4Amount = record.Approved_Year4_Amount__c;
            approvedYear5Amount = record.Approved_Year5_Amount__c;
            approvedAmount = record.Approved_Amount__c;
        }
    }
}