/**
 * GET /services/apexrest/ProposalSpentReport?proposalId=<Proposal__c Id>
 *
 * spentReport: proposal Overall Spent rollups (all yearly installments).
 * projectMilestones: every Project_Milestone__c on the proposal.
 * publications / patents: Publications__c and Patents__c for all APAs on the proposal.
 */
@RestResource(urlMapping='/ProposalSpentReport')
global without sharing class ProposalSpentReportAPI {

    @HttpGet
    global static void getSpentReport() {
        SpentResponse response = new SpentResponse();
        try {
            Id proposalId = toId(RestContext.request.params.get('proposalId'), Proposal__c.SObjectType);
            if (proposalId == null) {
                send(response, 400, 'A valid proposalId is required.');
                return;
            }

            List<Proposal__c> proposals = [
                SELECT Id, Name,
                       Overall_Spent_Staff__c, Overall_Spent_Equipment__c, Overall_Spent_Access_Charges__c,
                       Overall_Spent_Animal_Purchase_Cost__c, Overall_Spent_Animal_Experimental_Cost__c,
                       Overall_Spent_Animal_Maintenance_Cost__c, Overall_Spent_Animal_Associated_Cost__c,
                       Overall_Spent_Travel_to_Meeting__c, Overall_Spent_Miscellaneous__c,
                       Overall_Spent_Flexible_Funding__c, Overall_Spent_WOHI_Allowance__c,
                       Overall_Spent_Host_Institution_Salary__c, Overall_Spent_IA_Salary__c,
                       Overall_Spent_WOHI_Period_Salary__c, Overall_Spent_Training__c,
                       Overall_Spent_Materials_and_Consumables__c
                FROM Proposal__c
                WHERE Id = :proposalId
            ];
            if (proposals.isEmpty()) {
                send(response, 404, 'No proposal found for the given proposalId.');
                return;
            }

            Proposal__c proposal = proposals[0];
            response.proposalId = proposal.Id;
            response.proposalName = proposal.Name;
            response.spentReport = new SpentReport(proposal);
            addMilestones(response, proposalId);
            addPublicationsAndPatents(response, proposalId);

            response.success = true;
            send(response, 200, 'OK');
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, e.getMessage() + '\n' + e.getStackTraceString());
            response.success = false;
            send(response, 500, 'Unable to retrieve spent report: ' + e.getMessage());
        }
    }

    private static void addMilestones(SpentResponse response, Id proposalId) {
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

    private static void addPublicationsAndPatents(SpentResponse response, Id proposalId) {
        List<String> publicationFields = allFieldNames(Publications__c.SObjectType);
        String publicationQuery = 'SELECT ' + String.join(publicationFields, ', ') +
            ' FROM Publications__c' +
            ' WHERE Applicant_Proposal_Association__r.Proposal__c = :proposalId' +
            ' ORDER BY CreatedDate ASC';
        for (SObject publication : Database.query(publicationQuery)) {
            response.publications.add(toMap(publication, publicationFields));
        }
        response.publicationCount = response.publications.size();

        List<String> patentFields = allFieldNames(Patents__c.SObjectType);
        String patentQuery = 'SELECT ' + String.join(patentFields, ', ') +
            ' FROM Patents__c' +
            ' WHERE Applicant_Proposal_Association__r.Proposal__c = :proposalId' +
            ' ORDER BY CreatedDate ASC';
        for (SObject patent : Database.query(patentQuery)) {
            response.patents.add(toMap(patent, patentFields));
        }
        response.patentCount = response.patents.size();
    }

    private static List<String> allFieldNames(Schema.SObjectType objectType) {
        List<String> fieldNames = new List<String>();
        for (Schema.SObjectField field : objectType.getDescribe().fields.getMap().values()) {
            fieldNames.add(field.getDescribe().getName());
        }
        fieldNames.sort();
        return fieldNames;
    }

    private static Map<String, Object> toMap(SObject record, List<String> fieldNames) {
        Map<String, Object> values = new Map<String, Object>();
        for (String fieldName : fieldNames) {
            values.put(fieldName, record.get(fieldName));
        }
        return values;
    }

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

    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }

    private static void send(SpentResponse response, Integer statusCode, String message) {
        response.statusCode = statusCode;
        response.message = message;
        RestContext.response.statusCode = statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(response));
    }

    public class SpentResponse {
        public Boolean success = false;
        public Integer statusCode;
        public String message;
        public Id proposalId;
        public String proposalName;
        public SpentReport spentReport;
        public Integer projectMilestoneCount = 0;
        public List<Map<String, Object>> projectMilestones = new List<Map<String, Object>>();
        public Integer publicationCount = 0;
        public List<Map<String, Object>> publications = new List<Map<String, Object>>();
        public Integer patentCount = 0;
        public List<Map<String, Object>> patents = new List<Map<String, Object>>();
    }

    public class SpentReport {
        public Decimal spentWohiPeriodSalary;
        public Decimal spentWohiAllowance;
        public Decimal spentTravelToMeeting;
        public Decimal spentTraining;
        public Decimal spentStaff;
        public Decimal spentMiscellaneous;
        public Decimal spentMaterialsAndConsumables;
        public Decimal spentIaSalary;
        public Decimal spentHostInstitutionSalary;
        public Decimal spentFlexibleFunding;
        public Decimal spentEquipment;
        public Decimal spentAnimalPurchaseCost;
        public Decimal spentAnimalMaintenanceCost;
        public Decimal spentAnimalExperimentalCost;
        public Decimal spentAnimalAssociatedCost;
        public Decimal spentAccessCharges;

        private SpentReport(Proposal__c proposal) {
            spentWohiPeriodSalary = nz(proposal.Overall_Spent_WOHI_Period_Salary__c);
            spentWohiAllowance = nz(proposal.Overall_Spent_WOHI_Allowance__c);
            spentTravelToMeeting = nz(proposal.Overall_Spent_Travel_to_Meeting__c);
            spentTraining = nz(proposal.Overall_Spent_Training__c);
            spentStaff = nz(proposal.Overall_Spent_Staff__c);
            spentMiscellaneous = nz(proposal.Overall_Spent_Miscellaneous__c);
            spentMaterialsAndConsumables = nz(proposal.Overall_Spent_Materials_and_Consumables__c);
            spentIaSalary = nz(proposal.Overall_Spent_IA_Salary__c);
            spentHostInstitutionSalary = nz(proposal.Overall_Spent_Host_Institution_Salary__c);
            spentFlexibleFunding = nz(proposal.Overall_Spent_Flexible_Funding__c);
            spentEquipment = nz(proposal.Overall_Spent_Equipment__c);
            spentAnimalPurchaseCost = nz(proposal.Overall_Spent_Animal_Purchase_Cost__c);
            spentAnimalMaintenanceCost = nz(proposal.Overall_Spent_Animal_Maintenance_Cost__c);
            spentAnimalExperimentalCost = nz(proposal.Overall_Spent_Animal_Experimental_Cost__c);
            spentAnimalAssociatedCost = nz(proposal.Overall_Spent_Animal_Associated_Cost__c);
            spentAccessCharges = nz(proposal.Overall_Spent_Access_Charges__c);
        }
    }
}