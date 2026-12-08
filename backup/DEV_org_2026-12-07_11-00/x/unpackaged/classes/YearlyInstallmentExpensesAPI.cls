/**
 * GET /services/apexrest/YearlyInstallmentExpenses?proposalId=<Proposal__c Id>[&yearlyInstallmentId=<Yearly_Installments__c Id>]
 *
 * Returns the proposal (Id, Name, proposedEndDate = Proposed_End_Date__c) with its yearly installments (Id, Name), each holding the fields of the
 * "Spent Report" section of the Yearly Installment record page. yearlyInstallmentId is optional and limits
 * the result to that one installment.
 * projectMilestones holds every Project_Milestone__c of the proposal, with all of its fields.
 * coordinators holds the proposal's Applicant Proposal Associations with Is_Coordinator__c = true, each with
 * its Patents__c and Publications__c records (all fields).
 */
@RestResource(urlMapping='/YearlyInstallmentExpenses')
global with sharing class YearlyInstallmentExpensesAPI {

    @HttpGet
    global static void getExpenses() {
        ExpensesResponse response = new ExpensesResponse();
        try {
            Map<String, String> params = RestContext.request.params;
            Id proposalId = toId(params.get('proposalId'), Proposal__c.SObjectType);
            if (proposalId == null) {
                send(response, 400, 'A valid proposalId is required.');
                return;
            }
            Boolean singleInstallment = String.isNotBlank(params.get('yearlyInstallmentId'));
            Id requestedInstallmentId = toId(params.get('yearlyInstallmentId'), Yearly_Installments__c.SObjectType);
            if (singleInstallment && requestedInstallmentId == null) {
                send(response, 400, 'yearlyInstallmentId is not a valid yearly installment Id.');
                return;
            }

            List<Proposal__c> proposals = [SELECT Id, Name, Proposed_End_Date__c FROM Proposal__c WHERE Id = :proposalId];
            if (proposals.isEmpty()) {
                send(response, 404, 'No proposal found for the given proposalId.');
                return;
            }
            response.proposalId = proposals[0].Id;
            response.proposalName = proposals[0].Name;
            response.proposedEndDate = proposals[0].Proposed_End_Date__c;

            for (Yearly_Installments__c installment : [
                SELECT Id, Name,
                       Spent_Staff__c, Spent_Equipment__c, Spent_Access_Charges__c,
                       Spent_Animal_Purchase_Cost__c, Spent_Animal_Experimental_Cost__c,
                       Spent_Animal_Maintenance_Cost__c, Spent_Animal_Associated_Cost__c,
                       Spent_Travel_to_Meeting__c, Spent_Miscellaneous__c, Spent_Flexible_Funding__c,
                       Spent_WOHI_Allowance__c, Spent_Host_Institution_Salary__c, Spent_IA_Salary__c,
                       Spent_WOHI_Period_Salary__c, Spent_Training__c, Spent_Materials_and_Consumables__c
                FROM Yearly_Installments__c
                WHERE Proposal__c = :proposalId
                ORDER BY Year_Number__c, Name
            ]) {
                if (singleInstallment && installment.Id != requestedInstallmentId) {
                    continue;
                }
                response.yearlyInstallments.add(new InstallmentRow(installment));
            }
            if (singleInstallment && response.yearlyInstallments.isEmpty()) {
                send(response, 404, 'No yearly installment found for the given proposal.');
                return;
            }
            response.yearlyInstallmentCount = response.yearlyInstallments.size();
            addMilestones(response, proposalId);
            addCoordinators(response, proposalId);

            response.success = true;
            send(response, 200, response.yearlyInstallments.isEmpty() ? 'No yearly installments found for this proposal.' : 'OK');
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, e.getMessage() + '\n' + e.getStackTraceString());
            response.success = false;
            send(response, 500, 'Unable to retrieve proposal details: ' + e.getMessage());
        }
    }

    // milestones belong to the proposal (not to an installment), so the installment filter does not apply
    private static void addMilestones(ExpensesResponse response, Id proposalId) {
        List<String> fieldNames = allFieldNames(Project_Milestone__c.SObjectType);
        String query = 'SELECT ' + String.join(fieldNames, ', ') +
            ' FROM Project_Milestone__c' +
            ' WHERE Proposal__c = :proposalId' +
            ' ORDER BY Start_Date__c ASC NULLS LAST, CreatedDate ASC';

        for (SObject milestone : Database.query(query)) {
            response.projectMilestones.add(toMap(milestone, fieldNames));
        }
        response.projectMilestoneCount = response.projectMilestones.size();
    }

    // patents and publications of the proposal's coordinator(s): Applicant Proposal Association with Is_Coordinator__c
    private static void addCoordinators(ExpensesResponse response, Id proposalId) {
        Map<Id, CoordinatorRow> coordinatorById = new Map<Id, CoordinatorRow>();
        for (Applicant_Proposal_Association__c association : [
            SELECT Id, Name, Contact__c, Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Is_Coordinator__c = TRUE
            ORDER BY CreatedDate
        ]) {
            CoordinatorRow row = new CoordinatorRow();
            row.applicantProposalAssociationId = association.Id;
            row.applicantProposalAssociationName = association.Name;
            row.contactId = association.Contact__c;
            row.contactName = association.Contact__r?.Name;
            coordinatorById.put(association.Id, row);
            response.coordinators.add(row);
        }
        response.coordinatorCount = response.coordinators.size();
        if (coordinatorById.isEmpty()) {
            return;
        }
        Set<Id> associationIds = coordinatorById.keySet();

        List<String> patentFields = allFieldNames(Patents__c.SObjectType);
        String patentQuery = 'SELECT ' + String.join(patentFields, ', ') +
            ' FROM Patents__c' +
            ' WHERE Applicant_Proposal_Association__c IN :associationIds' +
            ' ORDER BY CreatedDate ASC';
        for (SObject patent : Database.query(patentQuery)) {
            CoordinatorRow row = coordinatorById.get((Id) patent.get('Applicant_Proposal_Association__c'));
            row.patents.add(toMap(patent, patentFields));
            row.patentCount++;
        }

        List<String> publicationFields = allFieldNames(Publications__c.SObjectType);
        String publicationQuery = 'SELECT ' + String.join(publicationFields, ', ') +
            ' FROM Publications__c' +
            ' WHERE Applicant_Proposal_Association__c IN :associationIds' +
            ' ORDER BY Date_of_Publication__c DESC NULLS LAST, CreatedDate ASC';
        for (SObject publication : Database.query(publicationQuery)) {
            CoordinatorRow row = coordinatorById.get((Id) publication.get('Applicant_Proposal_Association__c'));
            row.publications.add(toMap(publication, publicationFields));
            row.publicationCount++;
        }
    }

    private static List<String> allFieldNames(Schema.SObjectType objectType) {
        List<String> fieldNames = new List<String>();
        for (Schema.SObjectField field : objectType.getDescribe().fields.getMap().values()) {
            fieldNames.add(field.getDescribe().getName());
        }
        fieldNames.sort();
        return fieldNames;
    }

    // every field is present in the output, empty ones as null
    private static Map<String, Object> toMap(SObject record, List<String> fieldNames) {
        Map<String, Object> values = new Map<String, Object>();
        for (String fieldName : fieldNames) {
            values.put(fieldName, record.get(fieldName));
        }
        return values;
    }

    // null when the value is blank, not an Id, or an Id of another object
    private static Id toId(String value, Schema.SObjectType expectedType) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            Id recordId = Id.valueOf(value.trim());
            return recordId.getSObjectType() == expectedType ? recordId : null;
        } catch (Exception e) {
            return null;
        }
    }

    // the body is written directly because Apex REST cannot return Map<String, Object>
    private static void send(ExpensesResponse response, Integer statusCode, String message) {
        response.statusCode = statusCode;
        response.message = message;
        RestContext.response.statusCode = statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(response));
    }

    public class ExpensesResponse {
        public Boolean success = false;
        public Integer statusCode;
        public String message;
        public Id proposalId;
        public String proposalName;
        public Date proposedEndDate;   // Proposal__c.Proposed_End_Date__c
        public Integer yearlyInstallmentCount = 0;
        public List<InstallmentRow> yearlyInstallments = new List<InstallmentRow>();
        public Integer projectMilestoneCount = 0;
        public List<Map<String, Object>> projectMilestones = new List<Map<String, Object>>();
        public Integer coordinatorCount = 0;
        public List<CoordinatorRow> coordinators = new List<CoordinatorRow>();
    }

    public class CoordinatorRow {
        public Id applicantProposalAssociationId;
        public String applicantProposalAssociationName;
        public Id contactId;
        public String contactName;
        public Integer patentCount = 0;
        public List<Map<String, Object>> patents = new List<Map<String, Object>>();
        public Integer publicationCount = 0;
        public List<Map<String, Object>> publications = new List<Map<String, Object>>();
    }

    public class InstallmentRow {
        public Id yearlyInstallmentId;
        public String yearlyInstallmentName;
        public SpentReport spentReport;

        private InstallmentRow(Yearly_Installments__c installment) {
            yearlyInstallmentId = installment.Id;
            yearlyInstallmentName = installment.Name;
            spentReport = new SpentReport(installment);
        }
    }

    // same order as the record page section
    public class SpentReport {
        public Decimal spentStaff;
        public Decimal spentEquipment;
        public Decimal spentAccessCharges;
        public Decimal spentAnimalPurchaseCost;
        public Decimal spentAnimalExperimentalCost;
        public Decimal spentAnimalMaintenanceCost;
        public Decimal spentAnimalAssociatedCost;
        public Decimal spentTravelToMeeting;
        public Decimal spentMiscellaneous;
        public Decimal spentFlexibleFunding;
        public Decimal spentWohiAllowance;
        public Decimal spentHostInstitutionSalary;
        public Decimal spentIaSalary;
        public Decimal spentWohiPeriodSalary;
        public Decimal spentTraining;
        public Decimal spentMaterialsAndConsumables;

        private SpentReport(Yearly_Installments__c installment) {
            spentStaff = installment.Spent_Staff__c;
            spentEquipment = installment.Spent_Equipment__c;
            spentAccessCharges = installment.Spent_Access_Charges__c;
            spentAnimalPurchaseCost = installment.Spent_Animal_Purchase_Cost__c;
            spentAnimalExperimentalCost = installment.Spent_Animal_Experimental_Cost__c;
            spentAnimalMaintenanceCost = installment.Spent_Animal_Maintenance_Cost__c;
            spentAnimalAssociatedCost = installment.Spent_Animal_Associated_Cost__c;
            spentTravelToMeeting = installment.Spent_Travel_to_Meeting__c;
            spentMiscellaneous = installment.Spent_Miscellaneous__c;
            spentFlexibleFunding = installment.Spent_Flexible_Funding__c;
            spentWohiAllowance = installment.Spent_WOHI_Allowance__c;
            spentHostInstitutionSalary = installment.Spent_Host_Institution_Salary__c;
            spentIaSalary = installment.Spent_IA_Salary__c;
            spentWohiPeriodSalary = installment.Spent_WOHI_Period_Salary__c;
            spentTraining = installment.Spent_Training__c;
            spentMaterialsAndConsumables = installment.Spent_Materials_and_Consumables__c;
        }
    }
}