/**
 * GET /services/apexrest/getPatentsPublicationsGrantsDetails
 *
 * Params:
 *   apaId      - one Applicant_Proposal_Association__c (takes priority when both are sent)
 *   proposalId - used when apaId is not passed: every APA of the proposal
 *
 * Returns a list of APAs ("applicants"). Under each APA: its Patents__c, Publications__c, Other_Grants__c and Existing_Grants__c records.
 * Other Grants are split by Grants_Type__c into previousDbtGrants ('Previous DBT Grants') and otherGrants ('Other Grants').
 * Only the APA's own records are returned - there is no fallback to the Contact.
 * preInterviewDocumentationVerified: the proposal's Pre_Interview_Documentation_Verified__c (top level, and on each applicant).
 * hostNotForProfitDocument: the Applicant_Host_Association__c rows (Host) of the APA(s)' proposal(s) with their Document_Status__c / Document_URL__c.
 */
@RestResource(urlMapping='/getPatentsPublicationsGrantsDetails')
global without sharing class getPatentsPublicationsGrantsDetails {

    private static final String TYPE_PREVIOUS_DBT = 'Previous DBT Grants';
    private static final String TYPE_OTHER = 'Other Grants';

    @HttpGet
    global static ResponseWrapper getPatentsPublicationsGrantsDetails() {
        ResponseWrapper response = new ResponseWrapper();
        response.applicants = new List<ApaWrapper>();

        try {
            RestRequest req = RestContext.request;
            String apaIdParam = req.params.get('apaId');
            String proposalIdParam = req.params.get('proposalId');

            // ---- Resolve the APA(s): apaId first, otherwise every APA of the proposal ----
            List<Applicant_Proposal_Association__c> apaRecords;
            if (String.isNotBlank(apaIdParam)) {
                apaRecords = [
                    SELECT Id, Proposal__c, Proposal__r.Pre_Interview_Documentation_Verified__c, Proposal__r.Other_Comment_Applicant__c, Contact__c, Contact__r.Name, Type__c, Pre_Interview_Documentation_Submitted__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Id = :apaIdParam
                ];
                if (apaRecords.isEmpty()) {
                    response.success = false;
                    response.message = 'No Applicant Proposal Association record found for the given apaId';
                    return response;
                }
            } else if (String.isNotBlank(proposalIdParam)) {
                apaRecords = [
                    SELECT Id, Proposal__c, Proposal__r.Pre_Interview_Documentation_Verified__c, Proposal__r.Other_Comment_Applicant__c, Contact__c, Contact__r.Name, Type__c, Pre_Interview_Documentation_Submitted__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c = :proposalIdParam
                    ORDER BY CreatedDate ASC
                ];
                if (apaRecords.isEmpty()) {
                    response.success = false;
                    response.message = 'No Applicant Proposal Association found for the provided proposalId';
                    return response;
                }
            } else {
                response.success = false;
                response.message = 'Missing required field: provide either apaId or proposalId';
                return response;
            }

            Set<Id> apaIds = new Map<Id, Applicant_Proposal_Association__c>(apaRecords).keySet();

            // ---- One query per object for all the APAs, grouped by APA ----
            Map<Id, List<PatentWrapper>> patentsByApa = new Map<Id, List<PatentWrapper>>();
            for (Patents__c patent : [
                SELECT Id, Title__c, Inventors__c, Patent_Number__c, Granting_Agency_Country__c,
                       Filing_Granted_Date__c, Granted_Date__c, Status__c, Applicant_Proposal_Association__c,
                       Added_in_PreInterview__c, Submitted_in_Preinterview__c
                FROM Patents__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
                ORDER BY CreatedDate ASC
            ]) {
                PatentWrapper pw = new PatentWrapper();
                pw.patentId = patent.Id;
                pw.title = patent.Title__c;
                pw.inventors = patent.Inventors__c;
                pw.patentNumber = patent.Patent_Number__c;
                pw.status = patent.Status__c;
                pw.grantingAgencyCountry = patent.Granting_Agency_Country__c;
                pw.filingGrantedDate = patent.Filing_Granted_Date__c;
                pw.grantedDate = patent.Granted_Date__c;
                pw.apaId = patent.Applicant_Proposal_Association__c;
                pw.addedInPreInterview = patent.Added_in_PreInterview__c;
                pw.submittedInPreinterview = patent.Submitted_in_Preinterview__c;
                if (!patentsByApa.containsKey(pw.apaId)) {
                    patentsByApa.put(pw.apaId, new List<PatentWrapper>());
                }
                patentsByApa.get(pw.apaId).add(pw);
            }

            Map<Id, List<PublicationWrapper>> publicationsByApa = new Map<Id, List<PublicationWrapper>>();
            for (Publications__c pub : [
                SELECT Id, Name, Applicant_Proposal_Association__c, Applicant_Role__c, Author_Names__c,
                       CurrencyIsoCode, Journal_Name__c, Date_of_Publication__c, Number_of_citations_at_present__c,
                       PMID_DOI_URL__c, Sr_No__c, Title__c,
                       Added_in_PreInterview__c, Submitted_in_Preinterview__c
                FROM Publications__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
                ORDER BY CreatedDate ASC NULLS LAST
            ]) {
                PublicationWrapper pw = new PublicationWrapper();
                pw.publicationId = pub.Id;
                pw.publicationName = pub.Name;
                pw.apaId = pub.Applicant_Proposal_Association__c;
                pw.applicantRole = pub.Applicant_Role__c;
                pw.authorNames = pub.Author_Names__c;
                pw.currencyPicklist = pub.CurrencyIsoCode;
                pw.journalName = pub.Journal_Name__c;
                pw.dateOfPublication = pub.Date_of_Publication__c;
                pw.numberOfCitationsAtPresent = pub.Number_of_citations_at_present__c;
                pw.pmidDoiUrl = pub.PMID_DOI_URL__c;
                pw.srNo = pub.Sr_No__c;
                pw.title = pub.Title__c;
                pw.addedInPreInterview = pub.Added_in_PreInterview__c;
                pw.submittedInPreinterview = pub.Submitted_in_Preinterview__c;
                if (!publicationsByApa.containsKey(pw.apaId)) {
                    publicationsByApa.put(pw.apaId, new List<PublicationWrapper>());
                }
                publicationsByApa.get(pw.apaId).add(pw);
            }

            Map<Id, List<PreviousDbtGrantWrapper>> previousByApa = new Map<Id, List<PreviousDbtGrantWrapper>>();
            Map<Id, List<OtherGrantWrapper>> otherByApa = new Map<Id, List<OtherGrantWrapper>>();
            for (Other_Grants__c og : [
                SELECT Id, Name, Grants_Type__c, CurrencyIsoCode, Applicant_Proposal_Association__c,
                       Previous_Application_Reference_Number__c,
                       Previous_Scheme__c,
                       Previous_Application_Project_Title__c,
                       Decision_on_previous_application__c,
                       Key_difference_from_previous_application__c,
                       Name_of_Ongoing_funding_agency_Scheme__c,
                       Ongoing_Project_Title__c,
                       Abstract_Ongoing__c,
                       Overlap_with_current_IA_application__c,
                       Type_of_funding__c,
                       Your_Role_on_the_Application__c,
                       Expected_date_of_decision__c,
                       Added_in_PreInterview__c, Submitted_in_Preinterview__c
                FROM Other_Grants__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
                ORDER BY CreatedDate ASC
            ]) {
                Id apaId = og.Applicant_Proposal_Association__c;
                if (og.Grants_Type__c == TYPE_PREVIOUS_DBT) {
                    PreviousDbtGrantWrapper w = new PreviousDbtGrantWrapper();
                    w.id = og.Id;
                    w.name = og.Name;
                    w.grantsType = og.Grants_Type__c;
                    w.apaId = apaId;
                    w.currencyIsoCode = og.CurrencyIsoCode;
                    w.previousApplReferenceNumber = og.Previous_Application_Reference_Number__c;
                    w.previousScheme = og.Previous_Scheme__c;
                    w.previousApplProjectTitle_Alliance = og.Previous_Application_Project_Title__c;
                    w.prevoiusApplDecision = og.Decision_on_previous_application__c;
                    w.keyDifferencesFromPreviousApplication = og.Key_difference_from_previous_application__c;
                    w.addedInPreInterview = og.Added_in_PreInterview__c;
                    w.submittedInPreinterview = og.Submitted_in_Preinterview__c;
                    if (!previousByApa.containsKey(apaId)) {
                        previousByApa.put(apaId, new List<PreviousDbtGrantWrapper>());
                    }
                    previousByApa.get(apaId).add(w);
                } else if (og.Grants_Type__c == TYPE_OTHER) {
                    OtherGrantWrapper w = new OtherGrantWrapper();
                    w.id = og.Id;
                    w.name = og.Name;
                    w.grantsType = og.Grants_Type__c;
                    w.apaId = apaId;
                    w.currencyIsoCode = og.CurrencyIsoCode;
                    w.nameOfFundingAgencyAndScheme = og.Name_of_Ongoing_funding_agency_Scheme__c;
                    w.projectTitle_Ongoing = og.Ongoing_Project_Title__c;
                    w.abstract_Ongoing = og.Abstract_Ongoing__c;
                    w.degreeOfOverlapWithCurrentAllianceApplication = og.Overlap_with_current_IA_application__c;
                    w.typeOfFunding_Ongoing = og.Type_of_funding__c;
                    w.yourRoleOnApplication_Ongoing = og.Your_Role_on_the_Application__c;
                    w.expectedDateOfDecision_Ongoing = og.Expected_date_of_decision__c;
                    w.addedInPreInterview = og.Added_in_PreInterview__c;
                    w.submittedInPreinterview = og.Submitted_in_Preinterview__c;
                    if (!otherByApa.containsKey(apaId)) {
                        otherByApa.put(apaId, new List<OtherGrantWrapper>());
                    }
                    otherByApa.get(apaId).add(w);
                }
            }

            Map<Id, List<ExistingGrantWrapper>> existingByApa = new Map<Id, List<ExistingGrantWrapper>>();
            for (Existing_Grants__c eg : [
                SELECT Id, Name, Title__c, Funding_Agency__c, Type__c,
                       Role_of_Applicant__c, Start_Date__c, End_Date__c,
                       Duration_In_Months__c, Total_Award_Amount__c,
                       Currency__c, CurrencyIsoCode, Other_Currency__c,
                       Abstracts_of_ongoing_grants_fellowship__c,
                       Applicant_Proposal_Association__c,
                       Added_in_PreInterview__c, Submitted_in_Preinterview__c
                FROM Existing_Grants__c
                WHERE Applicant_Proposal_Association__c IN :apaIds
                ORDER BY CreatedDate ASC
            ]) {
                ExistingGrantWrapper w = new ExistingGrantWrapper();
                w.id = eg.Id;
                w.name = eg.Name;
                w.apaId = eg.Applicant_Proposal_Association__c;
                w.title = eg.Title__c;
                w.fundingAgency = eg.Funding_Agency__c;
                w.type = eg.Type__c;
                w.roleOfApplicant = eg.Role_of_Applicant__c;
                w.startDate = eg.Start_Date__c;
                w.endDate = eg.End_Date__c;
                w.durationInMonths = eg.Duration_In_Months__c;
                w.totalAwardAmount = eg.Total_Award_Amount__c;
                w.currencyPicklist = eg.Currency__c;
                w.otherCurrency = eg.Other_Currency__c;
                w.abstractOfOngoingGrant = eg.Abstracts_of_ongoing_grants_fellowship__c;
                w.addedInPreInterview = eg.Added_in_PreInterview__c;
                w.submittedInPreinterview = eg.Submitted_in_Preinterview__c;
                if (!existingByApa.containsKey(w.apaId)) {
                    existingByApa.put(w.apaId, new List<ExistingGrantWrapper>());
                }
                existingByApa.get(w.apaId).add(w);
            }

            // ---- Host not-for-profit document: the AHA (Host) rows of the APAs' proposals ----
            Set<Id> proposalIds = new Set<Id>();
            for (Applicant_Proposal_Association__c apa : apaRecords) {
                if (apa.Proposal__c != null) {
                    proposalIds.add(apa.Proposal__c);
                }
            }
            response.hostNotForProfitDocument = new List<HostNotForProfitDocumentWrapper>();
            for (Applicant_Host_Association__c aha : [
                SELECT Id, Proposal__c, Host__c, Host__r.Name, Is_the_Host_Instituition_not_for_profit__c,
                       Document_Status__c, Document_URL__c
                FROM Applicant_Host_Association__c
                WHERE Proposal__c IN :proposalIds AND Host__c != null AND Status__c = 'Active'
                ORDER BY CreatedDate ASC
            ]) {
                HostNotForProfitDocumentWrapper hw = new HostNotForProfitDocumentWrapper();
                hw.ahaId = aha.Id;
                hw.proposalId = aha.Proposal__c;
                hw.hostId = aha.Host__c;
                hw.hostName = aha.Host__r.Name;
                hw.isNonProfit = aha.Is_the_Host_Instituition_not_for_profit__c;
                hw.documentStatus = aha.Document_Status__c;
                hw.documentUrl = aha.Document_URL__c;
                response.hostNotForProfitDocument.add(hw);
            }

            // ---- One entry per APA; an APA with no records still appears, with empty lists ----
            for (Applicant_Proposal_Association__c apa : apaRecords) {
                ApaWrapper aw = new ApaWrapper();
                aw.apaId = apa.Id;
                aw.proposalId = apa.Proposal__c;
                aw.contactId = apa.Contact__c;
                aw.contactName = apa.Contact__r != null ? apa.Contact__r.Name : null;
                aw.apaType = apa.Type__c;
                aw.preInterviewDocumentationSubmitted = apa.Pre_Interview_Documentation_Submitted__c;
                aw.preInterviewDocumentationVerified = apa.Proposal__r != null ? apa.Proposal__r.Pre_Interview_Documentation_Verified__c : null;
                aw.otherCommentApplicant = apa.Proposal__r != null ? apa.Proposal__r.Other_Comment_Applicant__c : null;
                aw.patents = patentsByApa.containsKey(apa.Id) ? patentsByApa.get(apa.Id) : new List<PatentWrapper>();
                aw.publications = publicationsByApa.containsKey(apa.Id) ? publicationsByApa.get(apa.Id) : new List<PublicationWrapper>();
                aw.previousDbtGrants = previousByApa.containsKey(apa.Id) ? previousByApa.get(apa.Id) : new List<PreviousDbtGrantWrapper>();
                aw.otherGrants = otherByApa.containsKey(apa.Id) ? otherByApa.get(apa.Id) : new List<OtherGrantWrapper>();
                aw.existingGrants = existingByApa.containsKey(apa.Id) ? existingByApa.get(apa.Id) : new List<ExistingGrantWrapper>();
                response.applicants.add(aw);
            }

            // The proposal's Pre-Interview documentation status (Proposal__c.Pre_Interview_Documentation_Verified__c); the save API takes the same key.
            response.preInterviewDocumentationVerified = apaRecords[0].Proposal__r != null
                ? apaRecords[0].Proposal__r.Pre_Interview_Documentation_Verified__c : null;
            response.otherCommentApplicant = apaRecords[0].Proposal__r != null ? apaRecords[0].Proposal__r.Other_Comment_Applicant__c : null;

            response.success = true;
            response.message = 'Patents, publications and grants fetched successfully';
        } catch (Exception e) {
            response.success = false;
            response.message = e.getMessage();
        }
        return response;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        // Proposal__c.Pre_Interview_Documentation_Verified__c of the proposal (Pending / Verified / Returned / Re-Submitted)
        public String preInterviewDocumentationVerified;
        // Proposal__c.Other_Comment_Applicant__c; the save API takes the same key
        public String otherCommentApplicant;
        public List<ApaWrapper> applicants;
        public List<HostNotForProfitDocumentWrapper> hostNotForProfitDocument;
    }

    // Applicant_Host_Association__c of the proposal(s): the Host and its not-for-profit document
    global class HostNotForProfitDocumentWrapper {
        public Id ahaId;
        public Id proposalId;
        public Id hostId;
        public String hostName;
        public String isNonProfit;
        public String documentStatus;   // Document_Status__c
        public String documentUrl;      // Document_URL__c
    }

    // One Applicant_Proposal_Association__c with its own records
    global class ApaWrapper {
        public Id apaId;
        public Id proposalId;
        public Id contactId;
        public String contactName;
        public String apaType;
        public Boolean preInterviewDocumentationSubmitted;
        public String preInterviewDocumentationVerified;   // the proposal's value, same as the top-level key
        public String otherCommentApplicant;               // the proposal's value, same as the top-level key
        public List<PatentWrapper> patents;
        public List<PublicationWrapper> publications;
        public List<PreviousDbtGrantWrapper> previousDbtGrants;
        public List<OtherGrantWrapper> otherGrants;
        public List<ExistingGrantWrapper> existingGrants;
    }

    global class PatentWrapper {
        public String patentId;
        public String title;
        public String inventors;
        public String patentNumber;
        public String status;
        public String grantingAgencyCountry;
        public Date filingGrantedDate;
        public Date grantedDate;
        public String apaId;
        public Boolean addedInPreInterview;
        public Boolean submittedInPreinterview;
    }

    global class PublicationWrapper {
        public String publicationId;
        public String publicationName;
        public String apaId;
        public Boolean addedInPreInterview;
        public Boolean submittedInPreinterview;
        public String applicantRole;
        public String authorNames;
        public String currencyPicklist;
        public String journalName;
        public Date dateOfPublication;
        public Decimal numberOfCitationsAtPresent;
        public String pmidDoiUrl;
        public Decimal srNo;
        public String title;
    }

    // Other_Grants__c where Grants_Type__c = 'Previous DBT Grants'
    global class PreviousDbtGrantWrapper {
        public Id id;
        public String name;
        public String grantsType;
        public Id apaId;
        public String currencyIsoCode;
        public String previousApplReferenceNumber;
        public String previousScheme;
        public String previousApplProjectTitle_Alliance;
        public String prevoiusApplDecision;
        public String keyDifferencesFromPreviousApplication;
        public Boolean addedInPreInterview;
        public Boolean submittedInPreinterview;
    }

    // Existing_Grants__c
    global class ExistingGrantWrapper {
        public Id id;
        public String name;
        public Id apaId;
        public String title;
        public String fundingAgency;
        public String type;
        public String roleOfApplicant;
        public Date startDate;
        public Date endDate;
        public Decimal durationInMonths;
        public Decimal totalAwardAmount;
        public String currencyPicklist;
        public String otherCurrency;
        public String abstractOfOngoingGrant;
        public Boolean addedInPreInterview;
        public Boolean submittedInPreinterview;
    }

    // Other_Grants__c where Grants_Type__c = 'Other Grants'
    global class OtherGrantWrapper {
        public Id id;
        public String name;
        public String grantsType;
        public Id apaId;
        public String currencyIsoCode;
        public String nameOfFundingAgencyAndScheme;
        public String projectTitle_Ongoing;
        public String abstract_Ongoing;
        public String degreeOfOverlapWithCurrentAllianceApplication;
        public String typeOfFunding_Ongoing;
        public String yourRoleOnApplication_Ongoing;
        public Date expectedDateOfDecision_Ongoing;
        public Boolean addedInPreInterview;
        public Boolean submittedInPreinterview;
    }
}