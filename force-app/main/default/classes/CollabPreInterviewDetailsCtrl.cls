// Read-only data for the collaborativePreInterviewDocs component (Collaborative Applications > Interview > Verify Docs).
// Independent of the REST service getPatentsPublicationsGrantsDetails: it reads the records itself, one list per applicant
// (Applicant_Proposal_Association__c) of the proposal.
public with sharing class CollabPreInterviewDetailsCtrl {
    private static final String TYPE_PREVIOUS_DBT = 'Previous DBT Grants';
    private static final String TYPE_OTHER = 'Other Grants';

    public class ApplicantData {
        @AuraEnabled public Id apaId;
        @AuraEnabled public String contactName;
        @AuraEnabled public String apaType;
        @AuraEnabled public List<Row> publications = new List<Row>();
        @AuraEnabled public List<Row> patents = new List<Row>();
        @AuraEnabled public List<Row> previousDbtGrants = new List<Row>();
        @AuraEnabled public List<Row> otherGrants = new List<Row>();
        @AuraEnabled public List<Row> existingGrants = new List<Row>();
    }

    // One flat row; each table uses the fields it needs.
    public class Row {
        @AuraEnabled public Id id;
        @AuraEnabled public Boolean addedInPreInterview;
        // Publications
        @AuraEnabled public String title;
        @AuraEnabled public String authorNames;
        @AuraEnabled public String applicantRole;
        @AuraEnabled public String journalName;
        @AuraEnabled public Date dateOfPublication;
        @AuraEnabled public Decimal numberOfCitations;
        @AuraEnabled public String pmidDoiUrl;
        // Patents
        @AuraEnabled public String patentNumber;
        @AuraEnabled public String inventors;
        @AuraEnabled public Date filingGrantedDate;
        @AuraEnabled public Date grantedDate;
        @AuraEnabled public String grantingAgencyCountry;
        @AuraEnabled public String status;
        // Previous grants
        @AuraEnabled public String name;
        @AuraEnabled public String previousReferenceNumber;
        @AuraEnabled public String previousScheme;
        @AuraEnabled public String previousProjectTitle;
        @AuraEnabled public String previousDecision;
        @AuraEnabled public String keyDifferences;
        // Other ongoing grants
        @AuraEnabled public String fundingAgencyAndScheme;
        @AuraEnabled public String ongoingProjectTitle;
        @AuraEnabled public String ongoingAbstract;
        @AuraEnabled public String overlap;
        @AuraEnabled public String typeOfFunding;
        @AuraEnabled public String roleOnApplication;
        @AuraEnabled public Date expectedDecisionDate;
        // Existing grants
        @AuraEnabled public String fundingSource;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public String currencyName;
        @AuraEnabled public String roleInProject;
    }

    @AuraEnabled
    public static List<ApplicantData> getDetails(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal is required.');
        }
        Map<Id, ApplicantData> byApa = new Map<Id, ApplicantData>();
        List<ApplicantData> result = new List<ApplicantData>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Type__c, Contact__r.Name FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId ORDER BY CreatedDate ASC, Id
        ]) {
            ApplicantData data = new ApplicantData();
            data.apaId = apa.Id; data.apaType = apa.Type__c; data.contactName = apa.Contact__r == null ? null : apa.Contact__r.Name;
            byApa.put(apa.Id, data); result.add(data);
        }
        if (byApa.isEmpty()) {
            return result;
        }
        Set<Id> apaIds = byApa.keySet();

        for (Publications__c record : [
            SELECT Id, Applicant_Proposal_Association__c, Title__c, Author_Names__c, Applicant_Role__c, Journal_Name__c, Date_of_Publication__c,
                   Number_of_citations_at_present__c, PMID_DOI_URL__c, Added_in_PreInterview__c
            FROM Publications__c WHERE Applicant_Proposal_Association__c IN :apaIds ORDER BY CreatedDate ASC, Id
        ]) {
            Row row = new Row(); row.id = record.Id; row.addedInPreInterview = record.Added_in_PreInterview__c;
            row.title = record.Title__c; row.authorNames = record.Author_Names__c; row.applicantRole = record.Applicant_Role__c;
            row.journalName = record.Journal_Name__c; row.dateOfPublication = record.Date_of_Publication__c; row.numberOfCitations = record.Number_of_citations_at_present__c; row.pmidDoiUrl = record.PMID_DOI_URL__c;
            byApa.get(record.Applicant_Proposal_Association__c).publications.add(row);
        }

        for (Patents__c record : [
            SELECT Id, Applicant_Proposal_Association__c, Title__c, Patent_Number__c, Inventors__c, Filing_Granted_Date__c, Granted_Date__c,
                   Granting_Agency_Country__c, Status__c, Added_in_PreInterview__c
            FROM Patents__c WHERE Applicant_Proposal_Association__c IN :apaIds ORDER BY CreatedDate ASC, Id
        ]) {
            Row row = new Row(); row.id = record.Id; row.addedInPreInterview = record.Added_in_PreInterview__c;
            row.title = record.Title__c; row.patentNumber = record.Patent_Number__c; row.inventors = record.Inventors__c;
            row.filingGrantedDate = record.Filing_Granted_Date__c; row.grantedDate = record.Granted_Date__c; row.grantingAgencyCountry = record.Granting_Agency_Country__c; row.status = record.Status__c;
            byApa.get(record.Applicant_Proposal_Association__c).patents.add(row);
        }

        for (Other_Grants__c record : [
            SELECT Id, Name, Grants_Type__c, Applicant_Proposal_Association__c, Previous_Application_Reference_Number__c, Previous_Scheme__c,
                   Previous_Application_Project_Title__c, Decision_on_previous_application__c, Key_difference_from_previous_application__c,
                   Name_of_Ongoing_funding_agency_Scheme__c, Ongoing_Project_Title__c, Abstract_Ongoing__c, Overlap_with_current_IA_application__c,
                   Type_of_funding__c, Your_Role_on_the_Application__c, Expected_date_of_decision__c, Added_in_PreInterview__c
            FROM Other_Grants__c WHERE Applicant_Proposal_Association__c IN :apaIds ORDER BY CreatedDate ASC, Id
        ]) {
            Row row = new Row(); row.id = record.Id; row.name = record.Name; row.addedInPreInterview = record.Added_in_PreInterview__c;
            ApplicantData data = byApa.get(record.Applicant_Proposal_Association__c);
            if (record.Grants_Type__c == TYPE_PREVIOUS_DBT) {
                row.previousReferenceNumber = record.Previous_Application_Reference_Number__c; row.previousScheme = record.Previous_Scheme__c;
                row.previousProjectTitle = record.Previous_Application_Project_Title__c; row.previousDecision = record.Decision_on_previous_application__c;
                row.keyDifferences = record.Key_difference_from_previous_application__c;
                data.previousDbtGrants.add(row);
            } else if (record.Grants_Type__c == TYPE_OTHER) {
                row.fundingAgencyAndScheme = record.Name_of_Ongoing_funding_agency_Scheme__c; row.ongoingProjectTitle = record.Ongoing_Project_Title__c;
                row.ongoingAbstract = record.Abstract_Ongoing__c; row.overlap = record.Overlap_with_current_IA_application__c;
                row.typeOfFunding = record.Type_of_funding__c; row.roleOnApplication = record.Your_Role_on_the_Application__c;
                row.expectedDecisionDate = record.Expected_date_of_decision__c;
                data.otherGrants.add(row);
            }
        }

        for (Existing_Grants__c record : [
            SELECT Id, Applicant_Proposal_Association__c, Funding_Agency__c, Title__c, Start_Date__c, End_Date__c, Total_Award_Amount__c,
                   Currency__c, Other_Currency__c, Role_in_the_Project__c, Added_in_PreInterview__c
            FROM Existing_Grants__c WHERE Applicant_Proposal_Association__c IN :apaIds ORDER BY CreatedDate ASC, Id
        ]) {
            Row row = new Row(); row.id = record.Id; row.addedInPreInterview = record.Added_in_PreInterview__c;
            row.fundingSource = record.Funding_Agency__c; row.title = record.Title__c; row.startDate = record.Start_Date__c; row.endDate = record.End_Date__c;
            row.amount = record.Total_Award_Amount__c; row.currencyName = record.Currency__c == 'Other' && String.isNotBlank(record.Other_Currency__c) ? record.Other_Currency__c : record.Currency__c;
            row.roleInProject = record.Role_in_the_Project__c;
            byApa.get(record.Applicant_Proposal_Association__c).existingGrants.add(row);
        }
        return result;
    }
}