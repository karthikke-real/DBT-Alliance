@RestResource(urlMapping='/saveApplicantCVDetails')
global without sharing class saveApplicantCVDetailsAPI {

    private static final String PROPOSAL_STATUS_DRAFT = 'Draft';
    private static final String REOPEN_STATUS_CLOSED = 'Closed';

    @HttpPost
    global static ResponseWrapper saveApplicantCVDetails() {
        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint(); // NEW: delete + insert must be all-or-nothing
        try {
            String requestBody = RestContext.request.requestBody.toString();
            System.debug('requestBody'+requestBody);
            RequestWrapper req = (RequestWrapper) JSON.deserialize(requestBody, RequestWrapper.class);
            System.debug('Request--->'+req);
            if(String.isBlank(req.proposalId) || String.isBlank(req.apaId) || String.isBlank(req.contactId)) {
                response.success = false;
                response.message = 'Missing required fields: proposalId, apaId and contactId are mandatory';
                return response;
            }

            Proposal__c updatedProposal = new Proposal__c(
                Id = req.proposalId,
                Title_of_Thesis_Dissertation__c = req.titleThesisDissertation,
                Research_Summary_During_Highest_Degree__c = req.researchSummaryDuringHigherDegree,
                Scientific_Meetings__c = req.scientificMeetings,
                Scientific_career_to_date__c = req.scientificCareerToDate
            );
            update updatedProposal;

            // Contact: Google Scholar link / ORCID iD (the fields getApplicantCVDetailsP3 returns).
            // Only the ones present in the request are written; an omitted key leaves the Contact untouched.
            if(req.googleScholarProfileLink != null || req.orcidId != null) {
                Contact contactToUpdate = new Contact(Id = req.contactId);
                if(req.googleScholarProfileLink != null) {
                    contactToUpdate.Google_Scholar_Profile__c = req.googleScholarProfileLink;
                }
                if(req.orcidId != null) {
                    contactToUpdate.ORCID_ID__c = req.orcidId;
                }
                update contactToUpdate;
            }
            System.debug('updatedProposal--->'+updatedProposal);
            Integer educationInsertedCount = 0;
            Integer educationUpdatedCount = 0;
            Integer patentInsertedCount = 0;
            Integer patentUpdatedCount = 0;
            Integer employmentInsertedCount = 0;
            Integer employmentUpdatedCount = 0;
            Integer publicationInsertedCount = 0; // NEW
            Integer publicationUpdatedCount = 0;  // NEW

            if(req.educationDetails != null && !req.educationDetails.isEmpty()) {
                delete [SELECT Id FROM Education_Details__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Education_Details__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Education_Details__c> educationToInsertApa = new List<Education_Details__c>();
                List<Education_Details__c> educationToInsertContact = new List<Education_Details__c>();

                for(EducationDetailsWrapper education : req.educationDetails) {
                    Education_Details__c apaEducation = buildEducationRecord(education);
                    apaEducation.Applicant_Proposal_Association__c = req.apaId;
                    educationToInsertApa.add(apaEducation);

                    Education_Details__c contactEducation = buildEducationRecord(education);
                    contactEducation.Contact__c = req.contactId;
                    educationToInsertContact.add(contactEducation);
                }

                // Bypass trigger sync so Contact insert does not clone a second APA record
                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert educationToInsertApa;
                    educationInsertedCount += educationToInsertApa.size();
                    insert educationToInsertContact;
                    educationInsertedCount += educationToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }
            System.debug('LINE 809--->'+req.patentsDetails);
            if(req.patentsDetails != null && !req.patentsDetails.isEmpty()) {
                delete [SELECT Id FROM Patents__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Patents__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Patents__c> patentsToInsertApa = new List<Patents__c>();
                List<Patents__c> patentsToInsertContact = new List<Patents__c>();

                for(PatentsDetailsWrapper patent : req.patentsDetails) {
                    Patents__c apaPatent = buildPatentRecord(patent);
                    apaPatent.Applicant_Proposal_Association__c = req.apaId;
                    patentsToInsertApa.add(apaPatent);

                    Patents__c contactPatent = buildPatentRecord(patent);
                    contactPatent.Contact__c = req.contactId;
                    patentsToInsertContact.add(contactPatent);
                }

                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert patentsToInsertApa;
                    patentInsertedCount += patentsToInsertApa.size();
                    insert patentsToInsertContact;
                    patentInsertedCount += patentsToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }

            if(req.employmentDetails != null && !req.employmentDetails.isEmpty()) {
                delete [SELECT Id FROM Employment_Details__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Employment_Details__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Employment_Details__c> employmentToInsertApa = new List<Employment_Details__c>();
                List<Employment_Details__c> employmentToInsertContact = new List<Employment_Details__c>();

                for(EmploymentDetailsWrapper employment : req.employmentDetails) {
                    Employment_Details__c apaEmployment = buildEmploymentRecord(employment);
                    apaEmployment.Applicant_Proposal_Association__c = req.apaId;
                    employmentToInsertApa.add(apaEmployment);

                    Employment_Details__c contactEmployment = buildEmploymentRecord(employment);
                    contactEmployment.Contact__c = req.contactId;
                    employmentToInsertContact.add(contactEmployment);
                }

                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert employmentToInsertApa;
                    employmentInsertedCount += employmentToInsertApa.size();
                    insert employmentToInsertContact;
                    employmentInsertedCount += employmentToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }

            // ---- NEW: Publications__c processing ----
            // Mirrored across two scopes (Contact master + this APA snapshot).
            // Same wipe-and-recreate approach as Education/Patents/Employment above.
            if(req.publicationsDetails != null && !req.publicationsDetails.isEmpty()) {
                delete [SELECT Id FROM Publications__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Publications__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Publications__c> publicationsToInsertApa = new List<Publications__c>();
                List<Publications__c> publicationsToInsertContact = new List<Publications__c>();

                for(PublicationsDetailsWrapper pub : req.publicationsDetails) {
                    Publications__c apaPublication = buildPublicationRecord(pub);
                    apaPublication.Applicant_Proposal_Association__c = req.apaId;
                    publicationsToInsertApa.add(apaPublication);

                    Publications__c contactPublication = buildPublicationRecord(pub);
                    contactPublication.Contact__c = req.contactId;
                    publicationsToInsertContact.add(contactPublication);
                }

                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert publicationsToInsertApa;
                    publicationInsertedCount += publicationsToInsertApa.size();
                    insert publicationsToInsertContact;
                    publicationInsertedCount += publicationsToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }

            response.success = true;
            List<String> messages = new List<String>{ 'Proposal updated successfully' };
            if(educationInsertedCount > 0) {
                messages.add(educationInsertedCount + ' education record(s) inserted');
            }
            if(educationUpdatedCount > 0) {
                messages.add(educationUpdatedCount + ' education record(s) updated');
            }
            if(patentInsertedCount > 0) {
                messages.add(patentInsertedCount + ' patent record(s) inserted');
            }
            if(patentUpdatedCount > 0) {
                messages.add(patentUpdatedCount + ' patent record(s) updated');
            }
            if(employmentInsertedCount > 0) {
                messages.add(employmentInsertedCount + ' employment record(s) inserted');
            }
            if(employmentUpdatedCount > 0) {
                messages.add(employmentUpdatedCount + ' employment record(s) updated');
            }
            // NEW
            if(publicationInsertedCount > 0) {
                messages.add(publicationInsertedCount + ' publication record(s) inserted');
            }
            if(publicationUpdatedCount > 0) {
                messages.add(publicationUpdatedCount + ' publication record(s) updated');
            }
            response.message = String.join(messages, '. ');
            response.proposalId = req.proposalId;
            response.publicationsCreatedCount = publicationInsertedCount; // NEW
            response.publicationsUpdatedCount = publicationUpdatedCount;  // NEW

            // --------------- BLOCK TO UPDATE THE SECTION UPDATE --------------- //
            if (String.isNotBlank(req.sectionName) && String.isNotBlank(req.apaId)) { 
                List<Scheme_Section__c> schemeSectionList = [
                    SELECT Id, Name, Applicant_Proposal_Association__c, Data_Filled_Successfully__c, Section_Name__c,Application_Stages__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :req.apaId
                    AND Section_Name__c = :req.sectionName
                    AND Application_Stages__c ='Prelims'
                ];

                if (!schemeSectionList.isEmpty()) {
                    schemeSectionList[0].Data_Filled_Successfully__c = true;
                    update schemeSectionList;

                    response.sectionId = schemeSectionList[0].Id;
                    response.sectionUpdateResult = true;
                } 
                else {
                    response.sectionUpdateResult = false;
                }
            }
            else {
                response.success = true;
                response.message = 'Section not updated';
                response.sectionId = null;
                response.sectionUpdateResult = false;
            }

            // ---- Submitted Proposal -> close out Scheme_Section__c records ----
            // Proposal_Status__c is not part of the request payload (it is
            // expected to be set by a separate submit process/flow), so it
            // is re-queried here. If Submitted, all Scheme_Section__c
            // records under req.apaId are bulk-closed (Reopen_Status__c =
            // 'Closed'), skipping ones already closed.
            Integer sectionsClosedCount = 0;
            List<Proposal__c> submittedCheck = [
                SELECT Id, Proposal_Status__c
                FROM Proposal__c
                WHERE Id = :req.proposalId
                LIMIT 1
            ];

            if (!submittedCheck.isEmpty()
                && submittedCheck[0].Proposal_Status__c != PROPOSAL_STATUS_DRAFT) {

                List<Scheme_Section__c> sectionsToClose = [
                    SELECT Id, Reopen_Status__c,Application_Stages__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :req.apaId
                    AND Reopen_Status__c != :REOPEN_STATUS_CLOSED AND Section_Name__c = :req.sectionName AND Application_Stages__c ='Prelims'
                ];

                if (!sectionsToClose.isEmpty()) {
                    for (Scheme_Section__c sec : sectionsToClose) {
                        sec.Reopen_Status__c = REOPEN_STATUS_CLOSED;
                    }
                    update sectionsToClose;
                    sectionsClosedCount = sectionsToClose.size();
                }
            }
            response.sectionsClosedCount = sectionsClosedCount;
        }
        catch (Exception e) {
            Database.rollback(sp); // NEW
            response.success = false;
            response.message = e.getMessage();
        }
        return response;
    }

    private static Date parseDate(String dateStr) {
            if (String.isBlank(dateStr)) {
                return null;
            }
            return Date.valueOf(dateStr);
        }

        private static Education_Details__c buildEducationRecord(EducationDetailsWrapper education) {

            Education_Details__c edu = new Education_Details__c();

            edu.Start_Date__c = parseDate(education.startDate);
            edu.End_Date__c = parseDate(education.endDate);
            edu.Qualification__c = education.qualification;
            edu.Subject__c = education.subject;
            edu.Country__c = education.country;
            edu.Institution__c = education.institution;
            edu.Department_School_Division__c = education.department;
            edu.Supervisor__c = education.supervisor;
            edu.Title_of_thesis_Dissertation__c = education.thesisDissertationTitle;
            edu.Pursuing_Higher_Degree__c = education.pursuingHigherDegree;

            return edu;
        }

    private static Patents__c buildPatentRecord(PatentsDetailsWrapper patent) {
        return new Patents__c(
            Title__c = patent.title,
            Inventors__c = patent.inventors,
            Patent_Number__c = patent.patentNumber,
            Status__c = patent.status,
            Granting_Agency_Country__c = patent.grantingAgencyCountry,
            Filing_Granted_Date__c = patent.filingGrantedDate,
            Granted_Date__c = patent.grantedDate
        );
    }

    private static Employment_Details__c buildEmploymentRecord(EmploymentDetailsWrapper employment) {
        return new Employment_Details__c(
            Organisation__c = employment.organisation,
            Position__c = employment.position,
            Roles_Responsibilities__c = employment.description,
            I_am_currently_working_here__c = employment.isCurrentlyWorking == null ? false : employment.isCurrentlyWorking,
            Start_Date__c =  parseDate(employment.startDate),
            End_Date__c =  parseDate(employment.endDate),
            Reporting_To__c = employment.reportingTo
        );
    }

    // NEW
    private static Publications__c buildPublicationRecord(PublicationsDetailsWrapper pub) {
        Publications__c rec = new Publications__c();
        rec.Applicant_Role__c = pub.applicantRole;
        rec.Author_Names__c = pub.authorNames;
        // rec.CurrencyIsoCode = pub.currencyPicklist; // enable only if multi-currency is on and the UI sends it
        rec.Journal_Name__c = pub.journalName;
        rec.Date_of_Publication__c = pub.dateOfPublication;
        rec.Number_of_citations_at_present__c = pub.numberOfCitationsAtPresent;
        rec.PMID_DOI_URL__c = pub.pmidDoiUrl;
        rec.Sr_No__c = pub.srNo;
        rec.Title__c = pub.title;
        return rec;
    }

    global class RequestWrapper {
        public String proposalId;
        public String apaId;
        public String contactId;
        public String titleThesisDissertation;
        public String researchSummaryDuringHigherDegree;
        public String scientificMeetings;
        public String scientificCareerToDate;
        public String googleScholarProfileLink; // Contact.Google_Scholar_Profile__c - updated only when sent (null = leave unchanged)
        public String orcidId;                  // Contact.ORCID_ID__c - updated only when sent (null = leave unchanged)
        public List<EducationDetailsWrapper> educationDetails;
        public List<PatentsDetailsWrapper> patentsDetails;
        public List<EmploymentDetailsWrapper> employmentDetails;
        public List<PublicationsDetailsWrapper> publicationsDetails; // NEW
        public String sectionName;
    }

    global class EducationDetailsWrapper {
        public String educationId;
        public String contactId;
        public String apaId;
        public String startDate;
        public String endDate;
        public String qualification;
        public String subject;
        public String country;
        public String institution;
        public String department;
        public String supervisor;
        public String thesisDissertationTitle;
        public String pursuingHigherDegree;
    }

    global class PatentsDetailsWrapper {
        public String patentId;
        public String contactId;
        public String apaId;
        public String title;
        public String inventors;
        public String patentNumber;
        public String status;
        public String grantingAgencyCountry;
        public Date filingGrantedDate;
        public Date grantedDate;
    }

    global class EmploymentDetailsWrapper {
        public String employmentId;
        public String contactId;
        public String apaId;
        public String organisation;
        public String position;
        public String description;
        public Boolean isCurrentlyWorking;
        public String startDate;
        public String endDate;
        public String reportingTo;
    }

    // NEW
    global class PublicationsDetailsWrapper {
        public String publicationId;
        public String contactId;
        public String apaId;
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

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public String sectionId;
        public Boolean sectionUpdateResult;
        public Integer sectionsClosedCount;
        public Integer publicationsCreatedCount; // NEW
        public Integer publicationsUpdatedCount; // NEW
    }
}









/*latest one
@RestResource(urlMapping='/saveApplicantCVDetails')
global without sharing class saveApplicantCVDetailsAPI {

    private static final String PROPOSAL_STATUS_DRAFT = 'Draft';
    private static final String REOPEN_STATUS_CLOSED = 'Closed';

    @HttpPost
    global static ResponseWrapper saveApplicantCVDetails() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            String requestBody = RestContext.request.requestBody.toString();
            System.debug('requestBody'+requestBody);
            RequestWrapper req = (RequestWrapper) JSON.deserialize(requestBody, RequestWrapper.class);
            System.debug('Request--->'+req);
            if(String.isBlank(req.proposalId) || String.isBlank(req.apaId) || String.isBlank(req.contactId)) {
                response.success = false;
                response.message = 'Missing required fields: proposalId, apaId and contactId are mandatory';
                return response;
            }

            Proposal__c updatedProposal = new Proposal__c(
                Id = req.proposalId,
                Title_of_Thesis_Dissertation__c = req.titleThesisDissertation,
                Research_Summary_During_Highest_Degree__c = req.researchSummaryDuringHigherDegree,
                Scientific_Meetings__c = req.scientificMeetings,
                Scientific_career_to_date__c = req.scientificCareerToDate
            );
            update updatedProposal;
            System.debug('updatedProposal--->'+updatedProposal);
            Integer educationInsertedCount = 0;
            Integer educationUpdatedCount = 0;
            Integer patentInsertedCount = 0;
            Integer patentUpdatedCount = 0;
            Integer employmentInsertedCount = 0;
            Integer employmentUpdatedCount = 0;

            if(req.educationDetails != null && !req.educationDetails.isEmpty()) {
                delete [SELECT Id FROM Education_Details__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Education_Details__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Education_Details__c> educationToInsertApa = new List<Education_Details__c>();
                List<Education_Details__c> educationToInsertContact = new List<Education_Details__c>();

                for(EducationDetailsWrapper education : req.educationDetails) {
                    Education_Details__c apaEducation = buildEducationRecord(education);
                    apaEducation.Applicant_Proposal_Association__c = req.apaId;
                    educationToInsertApa.add(apaEducation);

                    Education_Details__c contactEducation = buildEducationRecord(education);
                    contactEducation.Contact__c = req.contactId;
                    educationToInsertContact.add(contactEducation);
                }

                // Bypass trigger sync so Contact insert does not clone a second APA record
                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert educationToInsertApa;
                    educationInsertedCount += educationToInsertApa.size();
                    insert educationToInsertContact;
                    educationInsertedCount += educationToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }
            System.debug('LINE 809--->'+req.patentsDetails);
            if(req.patentsDetails != null && !req.patentsDetails.isEmpty()) {
                delete [SELECT Id FROM Patents__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Patents__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Patents__c> patentsToInsertApa = new List<Patents__c>();
                List<Patents__c> patentsToInsertContact = new List<Patents__c>();

                for(PatentsDetailsWrapper patent : req.patentsDetails) {
                    Patents__c apaPatent = buildPatentRecord(patent);
                    apaPatent.Applicant_Proposal_Association__c = req.apaId;
                    patentsToInsertApa.add(apaPatent);

                    Patents__c contactPatent = buildPatentRecord(patent);
                    contactPatent.Contact__c = req.contactId;
                    patentsToInsertContact.add(contactPatent);
                }

                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert patentsToInsertApa;
                    patentInsertedCount += patentsToInsertApa.size();
                    insert patentsToInsertContact;
                    patentInsertedCount += patentsToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }

            if(req.employmentDetails != null && !req.employmentDetails.isEmpty()) {
                delete [SELECT Id FROM Employment_Details__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Employment_Details__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Employment_Details__c> employmentToInsertApa = new List<Employment_Details__c>();
                List<Employment_Details__c> employmentToInsertContact = new List<Employment_Details__c>();

                for(EmploymentDetailsWrapper employment : req.employmentDetails) {
                    Employment_Details__c apaEmployment = buildEmploymentRecord(employment);
                    apaEmployment.Applicant_Proposal_Association__c = req.apaId;
                    employmentToInsertApa.add(apaEmployment);

                    Employment_Details__c contactEmployment = buildEmploymentRecord(employment);
                    contactEmployment.Contact__c = req.contactId;
                    employmentToInsertContact.add(contactEmployment);
                }

                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert employmentToInsertApa;
                    employmentInsertedCount += employmentToInsertApa.size();
                    insert employmentToInsertContact;
                    employmentInsertedCount += employmentToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }

            response.success = true;
            List<String> messages = new List<String>{ 'Proposal updated successfully' };
            if(educationInsertedCount > 0) {
                messages.add(educationInsertedCount + ' education record(s) inserted');
            }
            if(educationUpdatedCount > 0) {
                messages.add(educationUpdatedCount + ' education record(s) updated');
            }
            if(patentInsertedCount > 0) {
                messages.add(patentInsertedCount + ' patent record(s) inserted');
            }
            if(patentUpdatedCount > 0) {
                messages.add(patentUpdatedCount + ' patent record(s) updated');
            }
            if(employmentInsertedCount > 0) {
                messages.add(employmentInsertedCount + ' employment record(s) inserted');
            }
            if(employmentUpdatedCount > 0) {
                messages.add(employmentUpdatedCount + ' employment record(s) updated');
            }
            response.message = String.join(messages, '. ');
            response.proposalId = req.proposalId;

            // --------------- BLOCK TO UPDATE THE SECTION UPDATE --------------- //
            if (String.isNotBlank(req.sectionName) && String.isNotBlank(req.apaId)) { 
                List<Scheme_Section__c> schemeSectionList = [
                    SELECT Id, Name, Applicant_Proposal_Association__c, Data_Filled_Successfully__c, Section_Name__c,Application_Stages__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :req.apaId
                    AND Section_Name__c = :req.sectionName
                    AND Application_Stages__c ='Prelims'
                ];

                if (!schemeSectionList.isEmpty()) {
                    schemeSectionList[0].Data_Filled_Successfully__c = true;
                    update schemeSectionList;

                    response.sectionId = schemeSectionList[0].Id;
                    response.sectionUpdateResult = true;
                } 
                else {
                    response.sectionUpdateResult = false;
                }
            }
            else {
                response.success = true;
                response.message = 'Section not updated';
                response.sectionId = null;
                response.sectionUpdateResult = false;
            }

            // ---- Submitted Proposal -> close out Scheme_Section__c records ----
            // Proposal_Status__c is not part of the request payload (it is
            // expected to be set by a separate submit process/flow), so it
            // is re-queried here. If Submitted, all Scheme_Section__c
            // records under req.apaId are bulk-closed (Reopen_Status__c =
            // 'Closed'), skipping ones already closed.
            Integer sectionsClosedCount = 0;
            List<Proposal__c> submittedCheck = [
                SELECT Id, Proposal_Status__c
                FROM Proposal__c
                WHERE Id = :req.proposalId
                LIMIT 1
            ];

            if (!submittedCheck.isEmpty()
                && submittedCheck[0].Proposal_Status__c != PROPOSAL_STATUS_DRAFT) {

                List<Scheme_Section__c> sectionsToClose = [
                    SELECT Id, Reopen_Status__c,Application_Stages__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :req.apaId
                    AND Reopen_Status__c != :REOPEN_STATUS_CLOSED AND Section_Name__c = :req.sectionName AND Application_Stages__c ='Prelims'
                ];

                if (!sectionsToClose.isEmpty()) {
                    for (Scheme_Section__c sec : sectionsToClose) {
                        sec.Reopen_Status__c = REOPEN_STATUS_CLOSED;
                    }
                    update sectionsToClose;
                    sectionsClosedCount = sectionsToClose.size();
                }
            }
            response.sectionsClosedCount = sectionsClosedCount;
        }
        catch (Exception e) {
            response.success = false;
            response.message = e.getMessage();
        }
        return response;
    }

    private static Date parseDate(String dateStr) {
            if (String.isBlank(dateStr)) {
                return null;
            }
            return Date.valueOf(dateStr);
        }

        private static Education_Details__c buildEducationRecord(EducationDetailsWrapper education) {

            Education_Details__c edu = new Education_Details__c();

            edu.Start_Date__c = parseDate(education.startDate);
            edu.End_Date__c = parseDate(education.endDate);
            edu.Qualification__c = education.qualification;
            edu.Subject__c = education.subject;
            edu.Country__c = education.country;
            edu.Institution__c = education.institution;
            edu.Department_School_Division__c = education.department;
            edu.Supervisor__c = education.supervisor;
            edu.Title_of_thesis_Dissertation__c = education.thesisDissertationTitle;
            edu.Pursuing_Higher_Degree__c = education.pursuingHigherDegree;

            return edu;
        }

    private static Patents__c buildPatentRecord(PatentsDetailsWrapper patent) {
        return new Patents__c(
            Title__c = patent.title,
            Inventors__c = patent.inventors,
            Patent_Number__c = patent.patentNumber,
            Status__c = patent.status,
            Granting_Agency_Country__c = patent.grantingAgencyCountry,
            Filing_Granted_Date__c = patent.filingGrantedDate,
            Granted_Date__c = patent.grantedDate
        );
    }

    private static Employment_Details__c buildEmploymentRecord(EmploymentDetailsWrapper employment) {
        return new Employment_Details__c(
            Organisation__c = employment.organisation,
            Position__c = employment.position,
            Roles_Responsibilities__c = employment.description,
            I_am_currently_working_here__c = employment.isCurrentlyWorking == null ? false : employment.isCurrentlyWorking,
            Start_Date__c =  parseDate(employment.startDate),
            End_Date__c =  parseDate(employment.endDate),
            Reporting_To__c = employment.reportingTo
        );
    }

    global class RequestWrapper {
        public String proposalId;
        public String apaId;
        public String contactId;
        public String titleThesisDissertation;
        public String researchSummaryDuringHigherDegree;
        public String scientificMeetings;
        public String scientificCareerToDate;
        public List<EducationDetailsWrapper> educationDetails;
        public List<PatentsDetailsWrapper> patentsDetails;
        public List<EmploymentDetailsWrapper> employmentDetails;
        public String sectionName;
    }

    global class EducationDetailsWrapper {
        public String educationId;
        public String contactId;
        public String apaId;
        public String startDate;
        public String endDate;
        public String qualification;
        public String subject;
        public String country;
        public String institution;
        public String department;
        public String supervisor;
        public String thesisDissertationTitle;
        public String pursuingHigherDegree;
    }

    global class PatentsDetailsWrapper {
        public String patentId;
        public String contactId;
        public String apaId;
        public String title;
        public String inventors;
        public String patentNumber;
        public String status;
        public String grantingAgencyCountry;
        public Date filingGrantedDate;
        public Date grantedDate;
    }

    global class EmploymentDetailsWrapper {
        public String employmentId;
        public String contactId;
        public String apaId;
        public String organisation;
        public String position;
        public String description;
        public Boolean isCurrentlyWorking;
        public String startDate;
        public String endDate;
        public String reportingTo;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public String sectionId;
        public Boolean sectionUpdateResult;
        public Integer sectionsClosedCount;
    }
}*/










/*
@RestResource(urlMapping='/saveApplicantCVDetails')
global without sharing class saveApplicantCVDetailsAPI {

    @HttpPost
    global static ResponseWrapper saveApplicantCVDetails() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            String requestBody = RestContext.request.requestBody.toString();
            System.debug('requestBody'+requestBody);
            RequestWrapper req = (RequestWrapper) JSON.deserialize(requestBody, RequestWrapper.class);
            System.debug('Request--->'+req);
            if(String.isBlank(req.proposalId) || String.isBlank(req.apaId) || String.isBlank(req.contactId)) {
                response.success = false;
                response.message = 'Missing required fields: proposalId, apaId and contactId are mandatory';
                return response;
            }

            Proposal__c updatedProposal = new Proposal__c(
                Id = req.proposalId,
                Title_of_Thesis_Dissertation__c = req.titleThesisDissertation,
                Research_Summary_During_Highest_Degree__c = req.researchSummaryDuringHigherDegree,
                Scientific_Meetings__c = req.scientificMeetings,
                Scientific_career_to_date__c = req.scientificCareerToDate
            );
            update updatedProposal;
            System.debug('updatedProposal--->'+updatedProposal);
            Integer educationInsertedCount = 0;
            Integer educationUpdatedCount = 0;
            Integer patentInsertedCount = 0;
            Integer patentUpdatedCount = 0;
            Integer employmentInsertedCount = 0;
            Integer employmentUpdatedCount = 0;

            if(req.educationDetails != null && !req.educationDetails.isEmpty()) {
                delete [SELECT Id FROM Education_Details__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Education_Details__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Education_Details__c> educationToInsertApa = new List<Education_Details__c>();
                List<Education_Details__c> educationToInsertContact = new List<Education_Details__c>();

                for(EducationDetailsWrapper education : req.educationDetails) {
                    Education_Details__c apaEducation = buildEducationRecord(education);
                    apaEducation.Applicant_Proposal_Association__c = req.apaId;
                    educationToInsertApa.add(apaEducation);

                    Education_Details__c contactEducation = buildEducationRecord(education);
                    contactEducation.Contact__c = req.contactId;
                    educationToInsertContact.add(contactEducation);
                }

                // Bypass trigger sync so Contact insert does not clone a second APA record
                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert educationToInsertApa;
                    educationInsertedCount += educationToInsertApa.size();
                    insert educationToInsertContact;
                    educationInsertedCount += educationToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }
            System.debug('LINE 809--->'+req.patentsDetails);
            if(req.patentsDetails != null && !req.patentsDetails.isEmpty()) {
                delete [SELECT Id FROM Patents__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Patents__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Patents__c> patentsToInsertApa = new List<Patents__c>();
                List<Patents__c> patentsToInsertContact = new List<Patents__c>();

                for(PatentsDetailsWrapper patent : req.patentsDetails) {
                    Patents__c apaPatent = buildPatentRecord(patent);
                    apaPatent.Applicant_Proposal_Association__c = req.apaId;
                    patentsToInsertApa.add(apaPatent);

                    Patents__c contactPatent = buildPatentRecord(patent);
                    contactPatent.Contact__c = req.contactId;
                    patentsToInsertContact.add(contactPatent);
                }

                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert patentsToInsertApa;
                    patentInsertedCount += patentsToInsertApa.size();
                    insert patentsToInsertContact;
                    patentInsertedCount += patentsToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }

            if(req.employmentDetails != null && !req.employmentDetails.isEmpty()) {
                delete [SELECT Id FROM Employment_Details__c WHERE Contact__c = :req.contactId];
                delete [SELECT Id FROM Employment_Details__c WHERE Applicant_Proposal_Association__c = :req.apaId];

                List<Employment_Details__c> employmentToInsertApa = new List<Employment_Details__c>();
                List<Employment_Details__c> employmentToInsertContact = new List<Employment_Details__c>();

                for(EmploymentDetailsWrapper employment : req.employmentDetails) {
                    Employment_Details__c apaEmployment = buildEmploymentRecord(employment);
                    apaEmployment.Applicant_Proposal_Association__c = req.apaId;
                    employmentToInsertApa.add(apaEmployment);

                    Employment_Details__c contactEmployment = buildEmploymentRecord(employment);
                    contactEmployment.Contact__c = req.contactId;
                    employmentToInsertContact.add(contactEmployment);
                }

                GenericApplicantAssociationHandler.bypassAssociationSync = true;
                try {
                    insert employmentToInsertApa;
                    employmentInsertedCount += employmentToInsertApa.size();
                    insert employmentToInsertContact;
                    employmentInsertedCount += employmentToInsertContact.size();
                } finally {
                    GenericApplicantAssociationHandler.bypassAssociationSync = false;
                }
            }

            response.success = true;
            List<String> messages = new List<String>{ 'Proposal updated successfully' };
            if(educationInsertedCount > 0) {
                messages.add(educationInsertedCount + ' education record(s) inserted');
            }
            if(educationUpdatedCount > 0) {
                messages.add(educationUpdatedCount + ' education record(s) updated');
            }
            if(patentInsertedCount > 0) {
                messages.add(patentInsertedCount + ' patent record(s) inserted');
            }
            if(patentUpdatedCount > 0) {
                messages.add(patentUpdatedCount + ' patent record(s) updated');
            }
            if(employmentInsertedCount > 0) {
                messages.add(employmentInsertedCount + ' employment record(s) inserted');
            }
            if(employmentUpdatedCount > 0) {
                messages.add(employmentUpdatedCount + ' employment record(s) updated');
            }
            response.message = String.join(messages, '. ');
            response.proposalId = req.proposalId;

            // --------------- BLOCK TO UPDATE THE SECTION UPDATE --------------- //
            if (String.isNotBlank(req.sectionName) && String.isNotBlank(req.apaId)) { 
                List<Scheme_Section__c> schemeSectionList = [
                    SELECT Id, Name, Applicant_Proposal_Association__c, Data_Filled_Successfully__c, Section_Name__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :req.apaId
                    AND Section_Name__c = :req.sectionName
                ];

                if (!schemeSectionList.isEmpty()) {
                    schemeSectionList[0].Data_Filled_Successfully__c = true;
                    update schemeSectionList;

                    response.sectionId = schemeSectionList[0].Id;
                    response.sectionUpdateResult = true;
                } 
                else {
                    response.sectionUpdateResult = false;
                }
            }
            else {
                response.success = true;
                response.message = 'Section not updated';
                response.sectionId = null;
                response.sectionUpdateResult = false;
            }
        }
        catch (Exception e) {
            response.success = false;
            response.message = e.getMessage();
        }
        return response;
    }

    // private static Education_Details__c buildEducationRecord(EducationDetailsWrapper education) {
    //     return new Education_Details__c(
    //         Start_Date__c = education.startDate,
    //         End_Date__c = education.endDate,
    //         Qualification__c = education.qualification,
    //         Subject__c = education.subject,
    //         Country__c = education.country,
    //         Institution__c = education.institution,
    //         Department_School_Division__c = education.department,
    //         Supervisor__c = education.supervisor,
    //         Title_of_thesis_Dissertation__c = education.thesisDissertationTitle,
    //         Pursuing_Higher_Degree__c = education.pursuingHigherDegree
    //     );
    // }
    private static Date parseDate(String dateStr) {
            if (String.isBlank(dateStr)) {
                return null;
            }
            return Date.valueOf(dateStr);
        }

        private static Education_Details__c buildEducationRecord(EducationDetailsWrapper education) {

            Education_Details__c edu = new Education_Details__c();

            edu.Start_Date__c = parseDate(education.startDate);
            edu.End_Date__c = parseDate(education.endDate);
            edu.Qualification__c = education.qualification;
            edu.Subject__c = education.subject;
            edu.Country__c = education.country;
            edu.Institution__c = education.institution;
            edu.Department_School_Division__c = education.department;
            edu.Supervisor__c = education.supervisor;
            edu.Title_of_thesis_Dissertation__c = education.thesisDissertationTitle;
            edu.Pursuing_Higher_Degree__c = education.pursuingHigherDegree;

            return edu;
        }

    private static Patents__c buildPatentRecord(PatentsDetailsWrapper patent) {
        return new Patents__c(
            Title__c = patent.title,
            Inventors__c = patent.inventors,
            Patent_Number__c = patent.patentNumber,
            Status__c = patent.status,
            Granting_Agency_Country__c = patent.grantingAgencyCountry,
            Filing_Granted_Date__c = patent.filingGrantedDate,
            Granted_Date__c = patent.grantedDate
        );
    }

    private static Employment_Details__c buildEmploymentRecord(EmploymentDetailsWrapper employment) {
        return new Employment_Details__c(
            Organisation__c = employment.organisation,
            Position__c = employment.position,
            Roles_Responsibilities__c = employment.description,
            I_am_currently_working_here__c = employment.isCurrentlyWorking == null ? false : employment.isCurrentlyWorking,
            Start_Date__c =  parseDate(employment.startDate),
            End_Date__c =  parseDate(employment.endDate),
            Reporting_To__c = employment.reportingTo
        );
    }

    global class RequestWrapper {
        public String proposalId;
        public String apaId;
        public String contactId;
        public String titleThesisDissertation;
        public String researchSummaryDuringHigherDegree;
        public String scientificMeetings;
        public String scientificCareerToDate;
        public List<EducationDetailsWrapper> educationDetails;
        public List<PatentsDetailsWrapper> patentsDetails;
        public List<EmploymentDetailsWrapper> employmentDetails;
        public String sectionName;
    }

    // global class EducationDetailsWrapper {
    //     public String educationId;
    //     public String contactId;
    //     public String apaId;
    //     public Date startDate;
    //     public Date endDate;
    //     public String qualification;
    //     public String subject;
    //     public String country;
    //     public String institution;
    //     public String department;
    //     public String supervisor;
    //     public String thesisDissertationTitle;
    //     public String pursuingHigherDegree;
    // }
    global class EducationDetailsWrapper {
        public String educationId;
        public String contactId;
        public String apaId;
        public String startDate;
        public String endDate;
        public String qualification;
        public String subject;
        public String country;
        public String institution;
        public String department;
        public String supervisor;
        public String thesisDissertationTitle;
        public String pursuingHigherDegree;
    }

    global class PatentsDetailsWrapper {
        public String patentId;
        public String contactId;
        public String apaId;
        public String title;
        public String inventors;
        public String patentNumber;
        public String status;
        public String grantingAgencyCountry;
        public Date filingGrantedDate;
        public Date grantedDate;
    }

    global class EmploymentDetailsWrapper {
        public String employmentId;
        public String contactId;
        public String apaId;
        public String organisation;
        public String position;
        public String description;
        public Boolean isCurrentlyWorking;
        public String startDate;
        public String endDate;
        public String reportingTo;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id proposalId;
        public String sectionId;
        public Boolean sectionUpdateResult;
    }
}*/