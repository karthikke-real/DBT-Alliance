/**
 * @description POST API for a Sponsor / Supervisor change Service Request.
 *
 * POST /services/apexrest/SaveSponsorSupervisorChange
 *
 * Body (all-or-nothing: any error rolls the whole request back):
 * {
 *   "proposalId": "a0Y...",              // required: the active grant (Service_Request__c.Active_Grant__c)
 *   "applicantContactId": "003...",      // optional: Service_Request__c.Applicant__c, default = proposal coordinator
 *   "oldPpaId": "a0P...",                // required: the PPA being replaced (must belong to the proposal)
 *   "serviceRequestId": "a1S...",        // optional: update this request instead of creating a new one
 *   "requestStatus": "Under Approval",   // Service_Request__c.Status__c; blank = 'Under Approval' on create, untouched on update
 *   "participant": {                     // the new / updated Sponsor or Supervisor
 *     "ppaId": "a0P...",                 //   PPA Id: update it. Omit to create (or reuse the flagged PPA of the same contact)
 *     "role": "Supervisor",              //   default = the old PPA's role
 *     "relationshipOfCurrentApplicant": "...",
 *     "contactId": "003...",             //   given: tag it (supplied contact fields update the Contact)
 *     "firstName": "...", "lastName": "...", "email": "...", ...   // used to create a new Contact
 *     "accountId": "001..."              //   required when creating a new Contact: its Account
 *   }
 * }
 *
 * Creates (or updates) the Service Request: Request_Type__c = 'Sponsor / Supervisor Change', Status__c = requestStatus,
 * Active_Grant__c, Applicant__c, Proposal_Participant_Association__c = the new / updated PPA.
 * The PPA has Added_at_Service_Request__c = true and Old_PPA__c = oldPpaId. A newly created PPA gets Status__c = 'Inactive'.
 * A blank / missing field is left untouched on update.
 */
@RestResource(urlMapping='/SaveSponsorSupervisorChange/*')
global without sharing class SaveSponsorSupervisorChangeAPI {

    private static final String REQUEST_TYPE = 'Sponsor / Supervisor Change';
    private static final String DEFAULT_REQUEST_STATUS = 'Under Approval';
    private static final String PPA_STAGE = 'Full';
    private static final String ROLE_SPONSOR = 'Sponsor';
    private static final String ROLE_SUPERVISOR = 'Supervisor';
    private static final String STATUS_INACTIVE = 'Inactive';

    @HttpPost
    global static ResponseWrapper save() {
        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint();

        try {
            RequestWrapper reqBody = (RequestWrapper) JSON.deserialize(
                RestContext.request.requestBody.toString(), RequestWrapper.class
            );

            if (String.isBlank(reqBody.proposalId)) {
                return fail(response, 'proposalId is required.');
            }
            if (String.isBlank(reqBody.oldPpaId)) {
                return fail(response, 'oldPpaId is required.');
            }
            if (reqBody.participant == null) {
                return fail(response, 'participant is required.');
            }

            Id proposalId = toId(reqBody.proposalId, Proposal__c.SObjectType, 'proposalId');
            if ([SELECT COUNT() FROM Proposal__c WHERE Id = :proposalId] == 0) {
                return fail(response, 'Proposal record could not be found.');
            }

            Id oldPpaId = toId(reqBody.oldPpaId, Proposal_Participant_Association__c.SObjectType, 'oldPpaId');
            List<Proposal_Participant_Association__c> oldPpas = [
                SELECT Id, Roles__c
                FROM Proposal_Participant_Association__c
                WHERE Id = :oldPpaId AND Proposal__c = :proposalId
                LIMIT 1
            ];
            if (oldPpas.isEmpty()) {
                return fail(response, 'oldPpaId ' + reqBody.oldPpaId + ' does not belong to this Proposal.');
            }

            Id applicantId = resolveApplicant(reqBody.applicantContactId, proposalId);
            if (applicantId == null) {
                return fail(response, 'applicantContactId is required (no coordinator found on the Proposal).');
            }

            Id serviceRequestId = null;
            if (String.isNotBlank(reqBody.serviceRequestId)) {
                serviceRequestId = toId(reqBody.serviceRequestId, Service_Request__c.SObjectType, 'serviceRequestId');
                if ([SELECT COUNT() FROM Service_Request__c WHERE Id = :serviceRequestId AND Active_Grant__c = :proposalId] == 0) {
                    return fail(response, 'serviceRequestId ' + reqBody.serviceRequestId + ' does not belong to this Proposal.');
                }
            }

            // 1. Contact (tag / create)
            ParticipantInput p = reqBody.participant;
            if (String.isBlank(p.role)) {
                p.role = oldPpas[0].Roles__c;
            }
            Id contactId = resolveContact(p, response);

            // 2. New / updated PPA, tagged to the old one
            Id ppaId = findParticipationId(p.ppaId, contactId, proposalId);
            if (ppaId != null && ppaId == oldPpaId) {
                return fail(response, 'The new participant PPA cannot be the same as oldPpaId.');
            }
            Proposal_Participant_Association__c ppa = new Proposal_Participant_Association__c(
                Added_at_Service_Request__c = true,
                Old_PPA__c = oldPpaId
            );
            if (String.isNotBlank(p.role)) {
                ppa.Roles__c = p.role;
            }
            // Only the supplied (non-null) PPA fields are set, so an update never blanks a field the caller did not send.
            if (p.relationshipOfCurrentApplicant != null) {
                ppa.Relationship_of_current_app_to_Host__c = p.relationshipOfCurrentApplicant;
            }
            if (p.howWillYouSupportApplicantsCareer != null) {
                ppa.How_will_you_support_Applicant_s_career__c = p.howWillYouSupportApplicantsCareer;
            }
            if (p.notifyThroughEmail != null) { ppa.Notify_through_Email__c = p.notifyThroughEmail; }
            if (p.addedForFull != null) { ppa.Added_for_Full__c = p.addedForFull; }
            if (p.reNotifyCount != null) { ppa.Re_Notify_Count__c = p.reNotifyCount; }
            if (p.numberOfPostdocsTrained != null) { ppa.Number_of_postdocs_trained_in_your_lab__c = p.numberOfPostdocsTrained; }
            if (p.shareYourPlanHowYouWillManage != null) { ppa.Share_your_plan_how_you_will_manage__c = p.shareYourPlanHowYouWillManage; }
            if (p.yourPresentPastRelevantGrants != null) { ppa.Your_present_past_relevant_grants__c = p.yourPresentPastRelevantGrants; }
            if (p.howApplicationAlign != null) { ppa.how_application_align__c = p.howApplicationAlign; }
            if (p.documentStatus != null) { ppa.Document_Status__c = p.documentStatus; }
            if (p.documentUrl != null) { ppa.Document_URL__c = p.documentUrl; }
            if (p.documentUploaded != null) { ppa.Document_Uploaded__c = p.documentUploaded; }
            if (p.documentStatusForFull != null) { ppa.Document_Status_for_Full__c = p.documentStatusForFull; }
            if (p.documentUrlForFull != null) { ppa.Document_URL_for_Full__c = p.documentUrlForFull; }
            if (p.documentUploadedForFull != null) { ppa.Document_Uploaded_for_Full__c = p.documentUploadedForFull; }
            if (ppaId != null) {
                ppa.Id = ppaId;
                update ppa;
            } else {
                ppa.Proposal__c = proposalId;
                ppa.Participant__c = contactId;
                ppa.Stage__c = PPA_STAGE;
                ppa.Status__c = STATUS_INACTIVE;   // new rows start Inactive
                insert ppa;
            }
            response.newPpaId = ppa.Id;
            response.oldPpaId = oldPpaId;
            response.contactId = contactId;

            // 3. Service Request
            Service_Request__c sr = new Service_Request__c(
                Request_Type__c = REQUEST_TYPE,
                Active_Grant__c = proposalId,
                Applicant__c = applicantId,
                Proposal_Participant_Association__c = ppa.Id
            );
            if (String.isNotBlank(reqBody.requestStatus)) {
                sr.Status__c = reqBody.requestStatus;
            } else if (serviceRequestId == null) {
                sr.Status__c = DEFAULT_REQUEST_STATUS;   // new request with no status supplied
            }
            if (serviceRequestId != null) {
                sr.Id = serviceRequestId;
                update sr;
            } else {
                insert sr;
            }
            response.serviceRequestId = sr.Id;

            response.success = true;
            response.message = 'Sponsor / Supervisor change request saved successfully.';
        } catch (Exception ex) {
            Database.rollback(sp);
            response.success = false;
            response.message = 'An error occurred while saving: ' + ex.getMessage();
        }
        return response;
    }

    // applicantContactId from the body, else the proposal's coordinator
    private static Id resolveApplicant(String applicantContactId, Id proposalId) {
        if (String.isNotBlank(applicantContactId)) {
            return toId(applicantContactId, Contact.SObjectType, 'applicantContactId');
        }
        for (Applicant_Proposal_Association__c apa : [
            SELECT Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true AND Contact__c != null
            ORDER BY CreatedDate ASC
            LIMIT 1
        ]) {
            return apa.Contact__c;
        }
        return null;
    }

    // The PPA to update: the supplied ppaId (must belong to the proposal), else the flagged PPA of the same contact.
    private static Id findParticipationId(String ppaIdValue, Id contactId, Id proposalId) {
        if (String.isNotBlank(ppaIdValue)) {
            Id ppaId = toId(ppaIdValue, Proposal_Participant_Association__c.SObjectType, 'ppaId');
            if ([SELECT COUNT() FROM Proposal_Participant_Association__c WHERE Id = :ppaId AND Proposal__c = :proposalId] == 0) {
                throw new SaveException('ppaId ' + ppaIdValue + ' does not belong to this Proposal.');
            }
            return ppaId;
        }
        for (Proposal_Participant_Association__c existing : [
            SELECT Id
            FROM Proposal_Participant_Association__c
            WHERE Proposal__c = :proposalId AND Participant__c = :contactId AND Added_at_Service_Request__c = true
            ORDER BY CreatedDate ASC
            LIMIT 1
        ]) {
            return existing.Id;
        }
        return null;
    }

    // Existing contactId -> tag it (supplied fields update it). Otherwise create the Contact under the supplied accountId.
    private static Id resolveContact(ParticipantInput p, ResponseWrapper response) {
        Contact con = new Contact();
        applyContactFields(con, p);

        if (String.isNotBlank(p.contactId)) {
            con.Id = toId(p.contactId, Contact.SObjectType, 'contactId');
            update con;
            return con.Id;
        }

        if (String.isBlank(p.accountId)) {
            throw new SaveException('accountId is required to create a new participant Contact.');
        }
        con.AccountId = toId(p.accountId, Account.SObjectType, 'accountId');
        if (String.isBlank(con.LastName)) {
            con.LastName = 'Unknown';
        }
        insert con;
        response.createdContactId = con.Id;
        return con.Id;
    }

    // Only the supplied (non-null) fields are set, so an update never blanks a field the caller did not send.
    private static void applyContactFields(Contact con, ParticipantInput p) {
        if (p.salutation != null) { con.Salutation = p.salutation; }
        if (p.firstName != null) { con.FirstName = p.firstName; }
        if (p.middleName != null) { con.MiddleName = p.middleName; }
        if (String.isNotBlank(p.lastName)) { con.LastName = p.lastName; }
        if (p.suffix != null) { con.Suffix = p.suffix; }
        if (p.email != null) { con.Email = p.email; }
        if (p.birthdate != null) { con.Birthdate = p.birthdate; }
        if (p.department != null) { con.Department = p.department; }
        if (p.gender != null) { con.Gender__c = p.gender; }
        if (p.nationality != null) { con.Nationality__c = p.nationality; }
        if (p.currentPosition != null) { con.Position__c = p.currentPosition; }
        if (p.telePhone != null) { con.Phone = p.telePhone; }
        if (p.mailingStreet != null) { con.MailingStreet = p.mailingStreet; }
        if (p.mailingCity != null) { con.MailingCity = p.mailingCity; }
        if (p.mailingState != null) { con.MailingState = p.mailingState; }
        if (p.mailingPostalCode != null) { con.MailingPostalCode = p.mailingPostalCode; }
        if (p.mailingCountry != null) { con.MailingCountry = p.mailingCountry; }
        if (p.experienceinMonths != null) { con.Research_Experience_After_Viva_Date_Mont__c = p.experienceinMonths; }
        if (p.experienceinYears != null) { con.Research_Experience_After_Viva_Date_Yrs__c = p.experienceinYears; }
        if (p.role == ROLE_SPONSOR) { con.Added_as_Sponsor__c = true; }
        if (p.role == ROLE_SUPERVISOR) { con.Added_as_Supervisor__c = true; }
    }

    private static Id toId(String value, Schema.SObjectType expectedType, String fieldName) {
        try {
            Id recordId = (Id) value;
            if (recordId.getSObjectType() == expectedType) {
                return recordId;
            }
        } catch (Exception e) {
            // falls through to the error below
        }
        throw new SaveException('Invalid ' + fieldName + ': ' + value);
    }

    private static ResponseWrapper fail(ResponseWrapper response, String message) {
        response.success = false;
        response.message = message;
        return response;
    }

    global class SaveException extends Exception {}

    // ---------- Request wrappers ----------

    global class RequestWrapper {
        public String proposalId;
        public String applicantContactId;
        public String oldPpaId;
        public String serviceRequestId;
        public String requestStatus;   // Service_Request__c.Status__c
        public ParticipantInput participant;
    }

    global class ParticipantInput {
        public String ppaId;           // Proposal_Participant_Association__c Id
        public String role;
        public String relationshipOfCurrentApplicant;
        public String howWillYouSupportApplicantsCareer;
        public Boolean notifyThroughEmail;
        public Boolean addedForFull;
        public Decimal reNotifyCount;
        public Decimal numberOfPostdocsTrained;
        public String shareYourPlanHowYouWillManage;
        public String yourPresentPastRelevantGrants;
        public String howApplicationAlign;
        public String documentStatus;
        public String documentUrl;
        public Boolean documentUploaded;
        public String documentStatusForFull;
        public String documentUrlForFull;
        public Boolean documentUploadedForFull;
        public String contactId;
        public String accountId;       // required when creating a new Contact
        public String salutation;
        public String firstName;
        public String middleName;
        public String lastName;
        public String suffix;
        public String email;
        public Date birthdate;
        public String department;
        public String gender;
        public String nationality;
        public String currentPosition;
        public String telePhone;
        public Decimal experienceinMonths;
        public Decimal experienceinYears;
        public String mailingStreet;
        public String mailingCity;
        public String mailingState;
        public String mailingPostalCode;
        public String mailingCountry;
    }

    // ---------- Response wrapper ----------

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public Id serviceRequestId;
        public Id oldPpaId;
        public Id newPpaId;
        public Id contactId;
        public Id createdContactId;
    }
}