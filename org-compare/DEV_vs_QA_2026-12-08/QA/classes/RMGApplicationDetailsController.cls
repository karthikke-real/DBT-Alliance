/**
 * Read-only data for the RMG (RM Grants) application details page, for Salesforce users.
 * Mirrors the query logic of GetProposalQuestionnaireAPI, GetProposalParticipantFullAPI and
 * getApplicantCVDetailsP3 (plus the Budget / User Documents queries the applicant portal uses),
 * but as a single Aura call - those REST classes depend on RestContext and cannot be called from LWC.
 */
public with sharing class RMGApplicationDetailsController {

    private static final String RMG_RECORD_TYPE = 'RM_Grants_RMG';

    public class QuestionItem {
        @AuraEnabled public String section;
        @AuraEnabled public String question;
        @AuraEnabled public String dataType;
        @AuraEnabled public Decimal displayOrder;
        @AuraEnabled public Boolean isMandatory;
        @AuraEnabled public String answer;
    }

    public class HostDetails {
        @AuraEnabled public String name;
        @AuraEnabled public String city;
        @AuraEnabled public String district;
        @AuraEnabled public String state;
        @AuraEnabled public String country;
        @AuraEnabled public String postalCode;
        @AuraEnabled public String phone;
        @AuraEnabled public String email;
        @AuraEnabled public Boolean isNonProfit;
        @AuraEnabled public Boolean basicBiomedicalResearch;
    }

    public class MilestoneItem {
        @AuraEnabled public String milestone;
        @AuraEnabled public String deliverables;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String location;
    }

    public class EmploymentItem {
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String position;
        @AuraEnabled public String organisation;
        @AuraEnabled public String reportingTo;
        @AuraEnabled public Boolean isCurrentlyWorking;
    }

    public class EducationItem {
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String qualification;
        @AuraEnabled public String subject;
        @AuraEnabled public String country;
        @AuraEnabled public String institution;
        @AuraEnabled public String university;
        @AuraEnabled public String supervisor;
        @AuraEnabled public Decimal grade;
        @AuraEnabled public String higherDegree;
    }

    public class PublicationItem {
        @AuraEnabled public String title;
        @AuraEnabled public String applicantRole;
        @AuraEnabled public Decimal citations;
        @AuraEnabled public String authorNames;
        @AuraEnabled public String journalName;
        @AuraEnabled public String pmidDoiUrl;
        @AuraEnabled public Date dateOfPublication;
    }

    public class BudgetItem {
        @AuraEnabled public String head;
        @AuraEnabled public Decimal cost;
    }

    // RMF budget (Salary / Training / Miscellaneous tabs). Stored on the APA plus Miscellaneous__c
    // rows whose Type__c is 'Training' or 'Miscellaneous'.
    public class CostRow {
        @AuraEnabled public String head;
        @AuraEnabled public Decimal year1;
        @AuraEnabled public Decimal year2;
        @AuraEnabled public Decimal year3;
        @AuraEnabled public Decimal total;
    }

    public class FellowshipBudget {
        @AuraEnabled public Decimal salaryYear1;
        @AuraEnabled public Decimal salaryYear2;
        @AuraEnabled public Decimal salaryYear3;
        @AuraEnabled public Decimal salaryTotal;
        @AuraEnabled public Decimal trainingTotal;
        @AuraEnabled public String trainingJustification;
        @AuraEnabled public List<CostRow> trainingRows = new List<CostRow>();
        @AuraEnabled public Decimal miscellaneousTotal;
        @AuraEnabled public String miscellaneousJustification;
        @AuraEnabled public List<CostRow> miscellaneousRows = new List<CostRow>();
        @AuraEnabled public Decimal totalRequested;
    }

    public class NomineeItem {
        @AuraEnabled public String title;
        @AuraEnabled public String firstName;
        @AuraEnabled public String lastName;
        @AuraEnabled public String gender;
        @AuraEnabled public Date birthdate;
        @AuraEnabled public String nationality;
        @AuraEnabled public String position;
        @AuraEnabled public String department;
        @AuraEnabled public String organisation;
        @AuraEnabled public String address;
        @AuraEnabled public String telephone;
        @AuraEnabled public String email;
        @AuraEnabled public Decimal experienceYears;
        @AuraEnabled public Decimal experienceMonths;
    }

    public class DocumentItem {
        @AuraEnabled public String name;
        @AuraEnabled public String link;
    }

    public class ParticipantItem {
        // Uploaded documents to view: sponsor = PPA Document_URL_for_Full__c / Document_URL__c;
        // additional participant = User_Documents__c (Document_Link__c) rows.
        @AuraEnabled public List<DocumentItem> documents = new List<DocumentItem>();
        @AuraEnabled public String role;
        @AuraEnabled public String title;
        @AuraEnabled public String firstName;
        @AuraEnabled public String lastName;
        @AuraEnabled public String nationality;
        @AuraEnabled public String gender;
        @AuraEnabled public String organisation;
        @AuraEnabled public String position;
        @AuraEnabled public String department;
        @AuraEnabled public String city;
        @AuraEnabled public String state;
        @AuraEnabled public String postalCode;
        @AuraEnabled public String telephone;
        @AuraEnabled public String email;
        @AuraEnabled public Boolean documentUploaded;
    }

    public class AttachmentItem {
        @AuraEnabled public String title;
        @AuraEnabled public String description;
        @AuraEnabled public String link;
        @AuraEnabled public String uploadStatus;
    }

    public class DetailsWrapper {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalIdDisplay;
        @AuraEnabled public String proposalName;
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public String recordTypeName;
        @AuraEnabled public String yearlyScheme;
        @AuraEnabled public String applicantName;
        @AuraEnabled public Decimal requestedAmount;
        @AuraEnabled public List<QuestionItem> questions = new List<QuestionItem>();
        @AuraEnabled public HostDetails host = new HostDetails();
        @AuraEnabled public List<MilestoneItem> milestones = new List<MilestoneItem>();
        @AuraEnabled public List<EmploymentItem> employment = new List<EmploymentItem>();
        @AuraEnabled public List<EducationItem> education = new List<EducationItem>();
        @AuraEnabled public List<PublicationItem> publications = new List<PublicationItem>();
        @AuraEnabled public List<BudgetItem> budgetItems = new List<BudgetItem>();
        @AuraEnabled public String budgetJustification;
        @AuraEnabled public Decimal budgetTotal;
        @AuraEnabled public FellowshipBudget fellowshipBudget = new FellowshipBudget();
        @AuraEnabled public NomineeItem nominee;
        @AuraEnabled public List<ParticipantItem> sponsors = new List<ParticipantItem>();
        @AuraEnabled public List<ParticipantItem> additionalParticipants = new List<ParticipantItem>();
        @AuraEnabled public List<AttachmentItem> attachments = new List<AttachmentItem>();
    }

    @AuraEnabled(cacheable=true)
    public static DetailsWrapper getRMGApplicationDetails(Id proposalId) {
        return buildDetails(proposalId, RMG_RECORD_TYPE);
    }

    // Shared by RMGApplicationDetailsController and RMTBApplicationDetailsController - the data
    // sources are the same for every RM record type, only the record type guard differs.
    public static DetailsWrapper buildDetails(Id proposalId, String recordTypeDeveloperName) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }
        List<Proposal__c> proposals = [
            SELECT Id, Name, Proposal_Id__c, Proposal_Status__c, RecordType.Name, Yearly_Scheme__c,
                   Yearly_Scheme__r.Name, Requested_Amount__c, Proposal_In_Basic_Biomedical_Research__c
            FROM Proposal__c
            WHERE Id = :proposalId AND RecordType.DeveloperName = :recordTypeDeveloperName
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            throw new AuraHandledException('RM proposal not found or access denied.');
        }
        Proposal__c proposal = proposals[0];

        DetailsWrapper out = new DetailsWrapper();
        out.proposalId = proposal.Id;
        out.proposalName = proposal.Name;
        out.proposalIdDisplay = String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : proposal.Name;
        out.proposalStatus = proposal.Proposal_Status__c;
        out.recordTypeName = proposal.RecordType.Name;
        out.yearlyScheme = proposal.Yearly_Scheme__r != null ? proposal.Yearly_Scheme__r.Name : null;
        out.requestedAmount = proposal.Requested_Amount__c;

        // The applicant = the proposal's Nominee association when there is one (RMF), otherwise the
        // first Applicant_Proposal_Association__c (same rule as the list).
        List<Applicant_Proposal_Association__c> apas = [
            SELECT Id, Type__c, Contact__c, Contact__r.Name, Contact__r.Salutation, Contact__r.FirstName,
                   Contact__r.LastName, Contact__r.Gender__c, Contact__r.Birthdate, Contact__r.Nationality__c,
                   Contact__r.Position__c, Contact__r.Department, Contact__r.Account.Name, Contact__r.MailingStreet,
                   Contact__r.Phone, Contact__r.Email, Contact__r.Research_Experience_After_Viva_Date_Yrs__c,
                   Contact__r.Research_Experience_After_Viva_Date_Mont__c,
                   Miscellaneous_Justification__c, Training_Justification__c, Total_Budget_Requested__c,
                   Personal_Salary_Year1__c, Personal_Salary_Year2__c, Personal_Salary_Year3__c,
                   Total_Personal_Salary__c, Training_Total_Cost__c, Miscellaneous_Total__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Contact__c != null
            ORDER BY CreatedDate ASC
        ];
        Applicant_Proposal_Association__c apa = apas.isEmpty() ? null : apas[0];
        for (Applicant_Proposal_Association__c candidate : apas) {
            if (candidate.Type__c == 'Nominee') {
                apa = candidate;
                break;
            }
        }
        if (apa != null) {
            out.applicantName = apa.Contact__r.Name;
            NomineeItem nominee = new NomineeItem();
            nominee.title = apa.Contact__r.Salutation;
            nominee.firstName = apa.Contact__r.FirstName;
            nominee.lastName = apa.Contact__r.LastName;
            nominee.gender = apa.Contact__r.Gender__c;
            nominee.birthdate = apa.Contact__r.Birthdate;
            nominee.nationality = apa.Contact__r.Nationality__c;
            nominee.position = apa.Contact__r.Position__c;
            nominee.department = apa.Contact__r.Department;
            nominee.organisation = apa.Contact__r.Account != null ? apa.Contact__r.Account.Name : null;
            nominee.address = apa.Contact__r.MailingStreet;
            nominee.telephone = apa.Contact__r.Phone;
            nominee.email = apa.Contact__r.Email;
            nominee.experienceYears = apa.Contact__r.Research_Experience_After_Viva_Date_Yrs__c;
            nominee.experienceMonths = apa.Contact__r.Research_Experience_After_Viva_Date_Mont__c;
            out.nominee = nominee;
        }

        loadQuestions(out, proposal);
        loadHost(out, proposal);
        loadMilestones(out, proposalId);
        if (apa != null) {
            loadCv(out, apa);
            loadBudget(out, apa, proposal);
            loadAttachments(out, apa.Id);
        }
        loadParticipants(out, proposalId);
        return out;
    }

    // RM_Questionnaire__c templates for the proposal's Yearly Scheme, overlaid with the saved
    // Proposal_Questionnaire__c answers (same merge as GetProposalQuestionnaireAPI).
    private static void loadQuestions(DetailsWrapper out, Proposal__c proposal) {
        if (proposal.Yearly_Scheme__c == null) {
            return;
        }
        List<RM_Questionnaire__c> templates = [
            SELECT Id, Data_Type__c, Display_Order__c, Is_Mandatory__c, Question__c, Section__c
            FROM RM_Questionnaire__c
            WHERE Yearly_Schemes__c = :proposal.Yearly_Scheme__c
            ORDER BY Section__c ASC, Display_Order__c ASC NULLS LAST
        ];
        Map<Id, Proposal_Questionnaire__c> savedByTemplate = new Map<Id, Proposal_Questionnaire__c>();
        for (Proposal_Questionnaire__c pq : [
            SELECT RM_Questionnaire__c, Answer__c, Data_Type__c, Display_Order__c, Is_Mandatory__c, Question__c, Section__c
            FROM Proposal_Questionnaire__c
            WHERE Proposal__c = :proposal.Id AND RM_Questionnaire__c IN :new Map<Id, RM_Questionnaire__c>(templates).keySet()
        ]) {
            savedByTemplate.put(pq.RM_Questionnaire__c, pq);
        }
        for (RM_Questionnaire__c rm : templates) {
            Proposal_Questionnaire__c pq = savedByTemplate.get(rm.Id);
            QuestionItem item = new QuestionItem();
            item.section = pq != null ? pq.Section__c : rm.Section__c;
            item.question = pq != null ? pq.Question__c : rm.Question__c;
            item.dataType = pq != null ? pq.Data_Type__c : rm.Data_Type__c;
            item.displayOrder = pq != null ? pq.Display_Order__c : rm.Display_Order__c;
            item.isMandatory = pq != null ? pq.Is_Mandatory__c : rm.Is_Mandatory__c;
            item.answer = pq != null ? pq.Answer__c : null;
            out.questions.add(item);
        }
    }

    private static void loadHost(DetailsWrapper out, Proposal__c proposal) {
        out.host.basicBiomedicalResearch = proposal.Proposal_In_Basic_Biomedical_Research__c;
        List<Applicant_Host_Association__c> associations = [
            SELECT Host__c, Is_the_Host_Instituition_not_for_profit__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposal.Id
            ORDER BY CreatedDate ASC
            LIMIT 1
        ];
        if (associations.isEmpty()) {
            return;
        }
        out.host.isNonProfit = 'Yes'.equalsIgnoreCase(associations[0].Is_the_Host_Instituition_not_for_profit__c);
        if (associations[0].Host__c == null) {
            return;
        }
        for (Account host : [
            SELECT Name, Phone, Email__c, District__c, BillingCity, BillingState, BillingPostalCode, BillingCountry
            FROM Account
            WHERE Id = :associations[0].Host__c
            LIMIT 1
        ]) {
            out.host.name = host.Name;
            out.host.city = host.BillingCity;
            out.host.district = host.District__c;
            out.host.state = host.BillingState;
            out.host.country = host.BillingCountry;
            out.host.postalCode = host.BillingPostalCode;
            out.host.phone = host.Phone;
            out.host.email = host.Email__c;
        }
    }

    private static void loadMilestones(DetailsWrapper out, Id proposalId) {
        for (Project_Milestone__c pm : [
            SELECT Milestone__c, Deliverables_mapped_to_the_objective__c, Start_Date__c, End_Date__c,
                   Location_Expected_to_Deliver_Milestone__c
            FROM Project_Milestone__c
            WHERE Proposal__c = :proposalId
            ORDER BY Start_Date__c ASC NULLS LAST, CreatedDate ASC
        ]) {
            MilestoneItem item = new MilestoneItem();
            item.milestone = pm.Milestone__c;
            item.deliverables = pm.Deliverables_mapped_to_the_objective__c;
            item.startDate = pm.Start_Date__c;
            item.endDate = pm.End_Date__c;
            item.location = pm.Location_Expected_to_Deliver_Milestone__c;
            out.milestones.add(item);
        }
    }

    // Employment / Education / Publications: the APA's own records first, falling back to the
    // Contact master when the APA has none (same rule as getApplicantCVDetailsP3).
    private static void loadCv(DetailsWrapper out, Applicant_Proposal_Association__c apa) {
        List<Employment_Details__c> employment = [
            SELECT Organisation__c, Position__c, I_am_currently_working_here__c, End_Date__c, Start_Date__c, Reporting_To__c
            FROM Employment_Details__c
            WHERE Applicant_Proposal_Association__c = :apa.Id
            ORDER BY End_Date__c DESC NULLS FIRST
        ];
        if (employment.isEmpty()) {
            employment = [
                SELECT Organisation__c, Position__c, I_am_currently_working_here__c, End_Date__c, Start_Date__c, Reporting_To__c
                FROM Employment_Details__c
                WHERE Contact__c = :apa.Contact__c
                ORDER BY End_Date__c DESC NULLS FIRST
            ];
        }
        for (Employment_Details__c e : employment) {
            EmploymentItem item = new EmploymentItem();
            item.startDate = e.Start_Date__c;
            item.endDate = e.End_Date__c;
            item.position = e.Position__c;
            item.organisation = e.Organisation__c;
            item.reportingTo = e.Reporting_To__c;
            item.isCurrentlyWorking = e.I_am_currently_working_here__c;
            out.employment.add(item);
        }

        List<Education_Details__c> education = [
            SELECT Qualification__c, Subject__c, Country__c, Institution__c, University__c, Supervisor__c,
                   End_Date__c, Start_Date__c, Pursuing_Higher_Degree__c, Grade__c
            FROM Education_Details__c
            WHERE Applicant_Proposal_Association__c = :apa.Id
            ORDER BY End_Date__c DESC NULLS FIRST
        ];
        if (education.isEmpty()) {
            education = [
                SELECT Qualification__c, Subject__c, Country__c, Institution__c, University__c, Supervisor__c,
                       End_Date__c, Start_Date__c, Pursuing_Higher_Degree__c, Grade__c
                FROM Education_Details__c
                WHERE Contact__c = :apa.Contact__c
                ORDER BY End_Date__c DESC NULLS FIRST
            ];
        }
        for (Education_Details__c e : education) {
            EducationItem item = new EducationItem();
            item.startDate = e.Start_Date__c;
            item.endDate = e.End_Date__c;
            item.qualification = e.Qualification__c;
            item.subject = e.Subject__c;
            item.country = e.Country__c;
            item.institution = e.Institution__c;
            item.university = e.University__c;
            item.supervisor = e.Supervisor__c;
            item.grade = e.Grade__c;
            item.higherDegree = e.Pursuing_Higher_Degree__c;
            out.education.add(item);
        }

        List<Publications__c> publications = [
            SELECT Title__c, Applicant_Role__c, Number_of_citations_at_present__c, Author_Names__c, Journal_Name__c, PMID_DOI_URL__c, Date_of_Publication__c
            FROM Publications__c
            WHERE Applicant_Proposal_Association__c = :apa.Id
            ORDER BY Sr_No__c ASC NULLS LAST
        ];
        if (publications.isEmpty()) {
            publications = [
                SELECT Title__c, Applicant_Role__c, Number_of_citations_at_present__c, Author_Names__c, Journal_Name__c, PMID_DOI_URL__c, Date_of_Publication__c
                FROM Publications__c
                WHERE Contact__c = :apa.Contact__c
                ORDER BY Sr_No__c ASC NULLS LAST
            ];
        }
        for (Publications__c p : publications) {
            PublicationItem item = new PublicationItem();
            item.title = p.Title__c;
            item.applicantRole = p.Applicant_Role__c;
            item.citations = p.Number_of_citations_at_present__c;
            item.authorNames = p.Author_Names__c;
            item.journalName = p.Journal_Name__c;
            item.pmidDoiUrl = p.PMID_DOI_URL__c;
            item.dateOfPublication = p.Date_of_Publication__c;
            out.publications.add(item);
        }
    }

    private static void loadBudget(DetailsWrapper out, Applicant_Proposal_Association__c apa, Proposal__c proposal) {
        Decimal sum = 0;
        FellowshipBudget fellowship = out.fellowshipBudget;
        for (Miscellaneous__c m : [
            SELECT Cost_Description__c, Type__c, Year_1_Cost__c, Year_2_Cost__c, Year_3_Cost__c, Total_Cost__c
            FROM Miscellaneous__c
            WHERE Applicant_Proposal_Association__c = :apa.Id
            ORDER BY CreatedDate ASC
        ]) {
            BudgetItem item = new BudgetItem();
            item.head = m.Cost_Description__c;
            item.cost = m.Total_Cost__c != null ? m.Total_Cost__c : m.Year_1_Cost__c;
            sum += item.cost != null ? item.cost : 0;
            out.budgetItems.add(item);

            CostRow row = new CostRow();
            row.head = m.Cost_Description__c;
            row.year1 = m.Year_1_Cost__c;
            row.year2 = m.Year_2_Cost__c;
            row.year3 = m.Year_3_Cost__c;
            row.total = m.Total_Cost__c;
            if (m.Type__c == 'Training') {
                fellowship.trainingRows.add(row);
            } else if (m.Type__c == 'Miscellaneous') {
                fellowship.miscellaneousRows.add(row);
            }
        }
        out.budgetJustification = apa.Miscellaneous_Justification__c;
        out.budgetTotal = apa.Total_Budget_Requested__c != null ? apa.Total_Budget_Requested__c : sum;

        fellowship.salaryYear1 = apa.Personal_Salary_Year1__c;
        fellowship.salaryYear2 = apa.Personal_Salary_Year2__c;
        fellowship.salaryYear3 = apa.Personal_Salary_Year3__c;
        fellowship.salaryTotal = apa.Total_Personal_Salary__c;
        fellowship.trainingTotal = apa.Training_Total_Cost__c;
        fellowship.trainingJustification = apa.Training_Justification__c;
        fellowship.miscellaneousTotal = apa.Miscellaneous_Total__c;
        fellowship.miscellaneousJustification = apa.Miscellaneous_Justification__c;
        fellowship.totalRequested = apa.Total_Budget_Requested__c;
    }

    private static void loadAttachments(DetailsWrapper out, Id apaId) {
        for (User_Documents__c doc : [
            SELECT Title__c, Description__c, Document_Link__c, Upload_Status__c
            FROM User_Documents__c
            WHERE Applicant_Proposal_Association__c = :apaId
            ORDER BY CreatedDate ASC
        ]) {
            // Title__c is long text (not filterable), so blank rows are skipped here.
            if (String.isBlank(doc.Title__c)) {
                continue;
            }
            AttachmentItem item = new AttachmentItem();
            item.title = doc.Title__c;
            item.description = doc.Description__c;
            item.link = doc.Document_Link__c;
            item.uploadStatus = doc.Upload_Status__c;
            out.attachments.add(item);
        }
    }

    // Sponsors = Proposal_Participant_Association__c -> Contact; Mentors / Collaborators =
    // Additional_Partcipant__c (same sources as GetProposalParticipantFullAPI).
    private static void loadParticipants(DetailsWrapper out, Id proposalId) {
        List<Proposal_Participant_Association__c> ppas = [
            SELECT Participant__c, Roles__c, Document_Uploaded__c, Document_Uploaded_for_Full__c,
                   Document_URL__c, Document_URL_for_Full__c
            FROM Proposal_Participant_Association__c
            WHERE Proposal__c = :proposalId AND Participant__c != null
        ];
        Map<Id, Proposal_Participant_Association__c> ppaByContact = new Map<Id, Proposal_Participant_Association__c>();
        for (Proposal_Participant_Association__c ppa : ppas) {
            ppaByContact.put(ppa.Participant__c, ppa);
        }
        if (!ppaByContact.isEmpty()) {
            for (Contact con : [
                SELECT Id, Salutation, FirstName, LastName, Nationality__c, Gender__c, Account.Name, Position__c,
                       Department, MailingCity, MailingState, MailingPostalCode, Phone, Email
                FROM Contact
                WHERE Id IN :ppaByContact.keySet()
            ]) {
                ParticipantItem item = new ParticipantItem();
                item.role = ppaByContact.get(con.Id).Roles__c;
                item.title = con.Salutation;
                item.firstName = con.FirstName;
                item.lastName = con.LastName;
                item.nationality = con.Nationality__c;
                item.gender = con.Gender__c;
                item.organisation = con.Account.Name;
                item.position = con.Position__c;
                item.department = con.Department;
                item.city = con.MailingCity;
                item.state = con.MailingState;
                item.postalCode = con.MailingPostalCode;
                item.telephone = con.Phone;
                item.email = con.Email;
                // Full-stage upload first; otherwise fall back to the regular Document_Uploaded__c.
                Proposal_Participant_Association__c sponsorPpa = ppaByContact.get(con.Id);
                item.documentUploaded = sponsorPpa.Document_Uploaded_for_Full__c == true
                    ? true
                    : sponsorPpa.Document_Uploaded__c;
                // Full-stage document first; otherwise the Prelims one.
                String docUrl = String.isNotBlank(sponsorPpa.Document_URL_for_Full__c)
                    ? sponsorPpa.Document_URL_for_Full__c
                    : sponsorPpa.Document_URL__c;
                if (String.isNotBlank(docUrl)) {
                    DocumentItem d = new DocumentItem();
                    d.name = 'Document';
                    d.link = docUrl.trim();
                    item.documents.add(d);
                }
                out.sponsors.add(item);
            }
        }
        List<Additional_Partcipant__c> additionalList = [
            SELECT Id, Roles__c, Title__c, First_Name__c, Last_Name__c, Nationality__c, Gender__c, Organisation__c,
                   Designation__c, Department__c, Telephone__c, Email__c, DocumentUploaded__c
            FROM Additional_Partcipant__c
            WHERE Proposal__c = :proposalId
            ORDER BY CreatedDate ASC
        ];
        // Documents uploaded per additional participant (User_Documents__c.Additional_Partcipant__c).
        Map<Id, List<DocumentItem>> docsByParticipant = new Map<Id, List<DocumentItem>>();
        if (!additionalList.isEmpty()) {
            for (User_Documents__c ud : [
                SELECT Additional_Partcipant__c, User_Document_Name__c, Document_Link__c
                FROM User_Documents__c
                WHERE Additional_Partcipant__c IN :additionalList
                ORDER BY CreatedDate ASC
            ]) {
                if (String.isBlank(ud.Document_Link__c)) {
                    continue;
                }
                DocumentItem d = new DocumentItem();
                d.name = String.isBlank(ud.User_Document_Name__c) ? 'Document' : ud.User_Document_Name__c;
                d.link = ud.Document_Link__c.trim();
                if (!docsByParticipant.containsKey(ud.Additional_Partcipant__c)) {
                    docsByParticipant.put(ud.Additional_Partcipant__c, new List<DocumentItem>());
                }
                docsByParticipant.get(ud.Additional_Partcipant__c).add(d);
            }
        }
        for (Additional_Partcipant__c ap : additionalList) {
            ParticipantItem item = new ParticipantItem();
            if (docsByParticipant.containsKey(ap.Id)) {
                item.documents = docsByParticipant.get(ap.Id);
            }
            item.role = ap.Roles__c;
            item.title = ap.Title__c;
            item.firstName = ap.First_Name__c;
            item.lastName = ap.Last_Name__c;
            item.nationality = ap.Nationality__c;
            item.gender = ap.Gender__c;
            item.organisation = ap.Organisation__c;
            item.position = ap.Designation__c;
            item.department = ap.Department__c;
            item.telephone = ap.Telephone__c;
            item.email = ap.Email__c;
            item.documentUploaded = ap.DocumentUploaded__c;
            out.additionalParticipants.add(item);
        }
    }
}