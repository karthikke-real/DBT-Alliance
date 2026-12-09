/**
 * @description POST API that saves a Service Request together with its Host (AHA), Participant (PPA) and User Document rows.
 * Merges SaveServiceRequestHostParticipantAPI with the Service_Request__c / User_Documents__c composite call.
 *
 * POST /services/apexrest/SaveHostParticipantServiceRequest
 *
 * Body (all-or-nothing: any error rolls the whole request back):
 * {
 *   "proposalId": "a0m...",                      // required: the active grant (Service_Request__c.Active_Grant__c)
 *   "contactId": "003...",                       // optional: Applicant of the SR and of NEW AHA rows, default = proposal coordinator
 *   "serviceRequestId": "a1S...",                // optional: update this request instead of creating a new one
 *   "serviceRequest": {                          // optional block; omit for a hosts / participants only save
 *     "requestType": "Host Institution Transfer (HIT)",   // required when creating
 *     "status": "Under Approval",                //   from payload; blank = 'Under Approval' on create, untouched on update
 *     "nameOfProposedNewHostInstitution": "...", "department": "...", "cityTown": "...", "state": "...", "country": "India",
 *     "proposedStartDateInNhi": "2027-01-31", "considerationsLedForThisInstitution": "...", "nameOfSponsorAtNhi": "...",
 *     "fellowshipSupervisorNameAtNhi": "...", "existingInfrastructureUseful": "...", "transitionPlanOfResearchActivity": "..."
 *   },
 *   "userDocuments": [                           // optional: rows with an id are updated, rows without are inserted (never deleted)
 *     { "id": "a0U...", "userDocumentName": "...", "title": "...", "documentLink": "..." }
 *   ],
 *   "hosts": [
 *     {
 *       "associationId": "a0X...",               // AHA Id: update it. Omit to create (or reuse the flagged AHA of the same host)
 *       "isNonProfit": "Yes",
 *       "host": { "id": "001...", "name": "...", "phone": "...", "email": "...", "district": "...",
 *                 "billingStreet": "...", "billingCity": "...", "billingState": "...", "billingPostalCode": "...", "billingCountry": "..." }
 *     }
 *   ],
 *   "participants": [
 *     {
 *       "ppaId": "a0P...",                       // PPA Id: update it. Omit to create (or reuse the flagged PPA of the same contact)
 *       "role": "Supervisor", "relationshipOfCurrentApplicant": "...", "notifyThroughEmail": true, "documentUploaded": true, ...
 *       "contactId": "003...",                   // given: tag it (supplied contact fields update the Contact)
 *       "firstName": "...", "lastName": "...", "email": "...", ...   // used to create a new Contact
 *       "accountId": "001...",                   // new Contact only: its Account
 *       "account": { "name": "...", ... }        // new Contact, no accountId: a new Account is created first
 *     }
 *   ]
 * }
 *
 * Service_Request__c.Applicant_Host_Association__c = the AHA of the FIRST host in "hosts" (created or updated here).
 * Every AHA / PPA written here has Added_at_Service_Request__c = true. A blank / missing field is left untouched.
 * Every AHA written here also gets Old_AhaId__c = the proposal's old AHA (Status__c = 'Active' and Added_at_Service_Request__c = false).
 * A newly created AHA / PPA gets Status__c = 'Inactive'; updating an existing row does not change its Status__c.
 */
@RestResource(urlMapping='/SaveHostParticipantServiceRequest/*')
global without sharing class SaveHostParticipantServiceRequestAPI {

    private static final String DEFAULT_REQUEST_STATUS = 'Under Approval';
    private static final String PPA_STAGE = 'Full';
    private static final String ROLE_SPONSOR = 'Sponsor';
    private static final String ROLE_SUPERVISOR = 'Supervisor';
    private static final String HOST_ACCOUNT_TYPE = 'Host';
    private static final String STATUS_INACTIVE = 'Inactive';

    @HttpPost
    global static ResponseWrapper save() {
        ResponseWrapper response = new ResponseWrapper();
        response.hostAssociationIds = new List<Id>();
        response.participantAssociationIds = new List<Id>();
        response.userDocumentIds = new List<Id>();
        response.createdAccountIds = new List<Id>();
        response.createdContactIds = new List<Id>();
        Savepoint sp = Database.setSavepoint();

        try {
            RequestWrapper reqBody = (RequestWrapper) JSON.deserialize(
                RestContext.request.requestBody.toString(), RequestWrapper.class
            );

            if (String.isBlank(reqBody.proposalId)) {
                return fail(response, 'proposalId is required.');
            }
            Id proposalId = toId(reqBody.proposalId, Proposal__c.SObjectType, 'proposalId');
            if ([SELECT COUNT() FROM Proposal__c WHERE Id = :proposalId] == 0) {
                return fail(response, 'Proposal record could not be found.');
            }
            response.proposalId = proposalId;

            Boolean hasHosts = reqBody.hosts != null && !reqBody.hosts.isEmpty();
            Boolean hasParticipants = reqBody.participants != null && !reqBody.participants.isEmpty();
            Boolean hasDocuments = reqBody.userDocuments != null && !reqBody.userDocuments.isEmpty();

            Id serviceRequestId = null;
            if (String.isNotBlank(reqBody.serviceRequestId)) {
                serviceRequestId = toId(reqBody.serviceRequestId, Service_Request__c.SObjectType, 'serviceRequestId');
                if ([SELECT COUNT() FROM Service_Request__c WHERE Id = :serviceRequestId AND Active_Grant__c = :proposalId] == 0) {
                    return fail(response, 'serviceRequestId ' + reqBody.serviceRequestId + ' does not belong to this Proposal.');
                }
            }
            Boolean hasServiceRequest = reqBody.serviceRequest != null || serviceRequestId != null;
            if (reqBody.serviceRequest != null && serviceRequestId == null && String.isBlank(reqBody.serviceRequest.requestType)) {
                return fail(response, 'serviceRequest.requestType is required to create a Service Request.');
            }
            if (hasDocuments && !hasServiceRequest) {
                return fail(response, 'userDocuments need a serviceRequest block or a serviceRequestId.');
            }
            if (!hasHosts && !hasParticipants && !hasServiceRequest) {
                response.success = true;
                response.message = 'Nothing to save.';
                return response;
            }

            // Applicant of the SR and of newly created AHA rows: contactId from the body, else the proposal's coordinator.
            Id applicantId = resolveApplicant(reqBody.contactId, proposalId);

            // 1. Hosts -> AHA, 2. Participants -> PPA
            if (hasHosts) {
                saveHosts(reqBody, proposalId, applicantId, response);
            }
            if (hasParticipants) {
                saveParticipants(reqBody, proposalId, response);
            }

            // 3. Service Request (tagged with the first AHA), 4. User Documents
            if (hasServiceRequest) {
                Id srId = saveServiceRequest(reqBody.serviceRequest, serviceRequestId, proposalId, applicantId, response);
                if (hasDocuments) {
                    saveUserDocuments(reqBody.userDocuments, srId, response);
                }
            }

            response.success = true;
            response.message = 'Service request details saved successfully.';
        } catch (Exception ex) {
            Database.rollback(sp);
            response.success = false;
            response.message = 'An error occurred while saving: ' + ex.getMessage();
        }
        return response;
    }

    // contactId from the body, else the proposal's coordinator (may be null)
    private static Id resolveApplicant(String contactId, Id proposalId) {
        if (String.isNotBlank(contactId)) {
            return toId(contactId, Contact.SObjectType, 'contactId');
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

    // =========================================================
    // Service Request + User Documents
    // =========================================================
    private static Id saveServiceRequest(
        ServiceRequestInput s, Id serviceRequestId, Id proposalId, Id applicantId, ResponseWrapper response
    ) {
        Service_Request__c sr = new Service_Request__c();
        if (serviceRequestId == null) {
            if (applicantId == null) {
                throw new SaveException('contactId is required (no coordinator found on the Proposal).');
            }
            sr.Active_Grant__c = proposalId;
            sr.Applicant__c = applicantId;
            sr.Status__c = DEFAULT_REQUEST_STATUS;
        } else {
            sr.Id = serviceRequestId;
        }
        if (s != null) {
            if (String.isNotBlank(s.requestType)) { sr.Request_Type__c = s.requestType; }
            if (String.isNotBlank(s.status)) { sr.Status__c = s.status; }
            if (s.nameOfProposedNewHostInstitution != null) { sr.Name_of_Proposed_New_Host_institution__c = s.nameOfProposedNewHostInstitution; }
            if (s.department != null) { sr.Department__c = s.department; }
            if (s.cityTown != null) { sr.City_Town__c = s.cityTown; }
            if (s.state != null) { sr.State__c = s.state; }
            if (s.country != null) { sr.Country__c = s.country; }
            if (s.proposedStartDateInNhi != null) { sr.Proposed_Start_Date_in_NHI__c = s.proposedStartDateInNhi; }
            if (s.considerationsLedForThisInstitution != null) { sr.Considerations_led_for_this_institution__c = s.considerationsLedForThisInstitution; }
            if (s.nameOfSponsorAtNhi != null) { sr.Name_of_Sponsor_at_NHI__c = s.nameOfSponsorAtNhi; }
            if (s.fellowshipSupervisorNameAtNhi != null) { sr.lFellowship_Supervisor_Name_at_NHI__c = s.fellowshipSupervisorNameAtNhi; }
            if (s.existingInfrastructureUseful != null) { sr.Existing_infrastructure_useful__c = s.existingInfrastructureUseful; }
            if (s.transitionPlanOfResearchActivity != null) { sr.Transition_plan_of_research_activity__c = s.transitionPlanOfResearchActivity; }
        }
        // AHA tag: the first host written in this request; without hosts an existing tag is left untouched
        if (!response.hostAssociationIds.isEmpty()) {
            sr.Applicant_Host_Association__c = response.hostAssociationIds[0];
        }
        if (serviceRequestId != null) {
            update sr;
        } else {
            insert sr;
        }
        response.serviceRequestId = sr.Id;
        return sr.Id;
    }

    // id given -> update (must belong to the Service Request); no id -> insert. Nothing is deleted.
    private static void saveUserDocuments(List<UserDocumentInput> docs, Id serviceRequestId, ResponseWrapper response) {
        List<User_Documents__c> rows = new List<User_Documents__c>();
        Set<Id> existingIds = new Set<Id>();
        for (UserDocumentInput d : docs) {
            User_Documents__c row = new User_Documents__c();
            if (String.isNotBlank(d.id)) {
                row.Id = toId(d.id, User_Documents__c.SObjectType, 'userDocuments.id');
                existingIds.add(row.Id);
            } else {
                row.Service_Request__c = serviceRequestId;
            }
            if (d.userDocumentName != null) { row.User_Document_Name__c = d.userDocumentName; }
            if (d.title != null) { row.Title__c = d.title; }
            if (d.documentLink != null) { row.Document_Link__c = d.documentLink; }
            rows.add(row);
        }
        if (!existingIds.isEmpty()
            && [SELECT COUNT() FROM User_Documents__c WHERE Id IN :existingIds AND Service_Request__c = :serviceRequestId] != existingIds.size()) {
            throw new SaveException('A userDocuments id does not belong to this Service Request.');
        }
        upsert rows;
        for (User_Documents__c row : rows) {
            response.userDocumentIds.add(row.Id);
        }
    }

    // =========================================================
    // Hosts -> Account (tag / create) -> AHA (Added_at_Service_Request__c = true)
    // =========================================================
    private static void saveHosts(RequestWrapper reqBody, Id proposalId, Id applicantId, ResponseWrapper response) {
        // The host being replaced: tagged on every AHA written here (Old_AhaId__c)
        Id oldAhaId = findOldAssociationId(proposalId);

        Set<Id> handledAhaIds = new Set<Id>();
        for (HostInput h : reqBody.hosts) {
            Id hostAccountId = resolveAccount(h.host, null, true, response);
            if (hostAccountId == null) {
                throw new SaveException('host.id or host.name is required for every host.');
            }

            Id ahaId = findAssociationId(h.associationId, hostAccountId, proposalId);
            if (ahaId != null && !handledAhaIds.add(ahaId)) {
                continue; // same AHA sent twice in one request
            }

            Applicant_Host_Association__c aha = new Applicant_Host_Association__c(
                Host__c = hostAccountId,
                Added_at_Service_Request__c = true
            );
            if (h.isNonProfit != null) {
                aha.Is_the_Host_Instituition_not_for_profit__c = h.isNonProfit;
            }
            if (oldAhaId != null && oldAhaId != ahaId) {
                aha.Old_AhaId__c = oldAhaId;   // an AHA never points at itself
            }
            if (ahaId != null) {
                aha.Id = ahaId;
                update aha;
            } else {
                aha.Proposal__c = proposalId;
                aha.Applicant__c = applicantId;
                aha.Status__c = STATUS_INACTIVE;   // new rows start Inactive
                insert aha;
                handledAhaIds.add(aha.Id);
            }
            response.hostAssociationIds.add(aha.Id);
        }
    }

    // The old AHA of the proposal: Active and not added at a Service Request (the latest when there are several).
    private static Id findOldAssociationId(Id proposalId) {
        for (Applicant_Host_Association__c old : [
            SELECT Id
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId AND Status__c = 'Active' AND Added_at_Service_Request__c = false
            ORDER BY CreatedDate DESC
            LIMIT 1
        ]) {
            return old.Id;
        }
        return null;
    }

    // The AHA to update: the supplied associationId (must belong to the proposal), else the flagged AHA of the same host.
    private static Id findAssociationId(String associationId, Id hostAccountId, Id proposalId) {
        if (String.isNotBlank(associationId)) {
            Id ahaId = toId(associationId, Applicant_Host_Association__c.SObjectType, 'associationId');
            if ([SELECT COUNT() FROM Applicant_Host_Association__c WHERE Id = :ahaId AND Proposal__c = :proposalId] == 0) {
                throw new SaveException('associationId ' + associationId + ' does not belong to this Proposal.');
            }
            return ahaId;
        }
        for (Applicant_Host_Association__c existing : [
            SELECT Id
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId AND Host__c = :hostAccountId AND Added_at_Service_Request__c = true
            ORDER BY CreatedDate ASC
            LIMIT 1
        ]) {
            return existing.Id;
        }
        return null;
    }

    // =========================================================
    // Participants -> Contact (tag / create, with Account) -> PPA (Added_at_Service_Request__c = true)
    // =========================================================
    private static void saveParticipants(RequestWrapper reqBody, Id proposalId, ResponseWrapper response) {
        Set<Id> handledPpaIds = new Set<Id>();
        for (ParticipantInput p : reqBody.participants) {
            Id contactId = resolveContact(p, response);

            Id ppaId = findParticipationId(p.ppaId, contactId, proposalId);
            if (ppaId != null && !handledPpaIds.add(ppaId)) {
                continue; // same PPA sent twice in one request
            }

            Proposal_Participant_Association__c ppa = new Proposal_Participant_Association__c(
                Added_at_Service_Request__c = true
            );
            if (String.isNotBlank(p.role)) {
                ppa.Roles__c = p.role;
            }
            // Only the supplied (non-null) PPA fields are set, so an update never blanks a field the caller did not send.
            if (p.relationshipOfCurrentApplicant != null) { ppa.Relationship_of_current_app_to_Host__c = p.relationshipOfCurrentApplicant; }
            if (p.howWillYouSupportApplicantsCareer != null) { ppa.How_will_you_support_Applicant_s_career__c = p.howWillYouSupportApplicantsCareer; }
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
                handledPpaIds.add(ppa.Id);
            }
            response.participantAssociationIds.add(ppa.Id);
        }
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

    // Existing contactId -> tag it (supplied fields update it). Otherwise create the Contact, creating its Account first when needed.
    private static Id resolveContact(ParticipantInput p, ResponseWrapper response) {
        Contact con = new Contact();
        applyContactFields(con, p);

        if (String.isNotBlank(p.contactId)) {
            con.Id = toId(p.contactId, Contact.SObjectType, 'contactId');
            update con;
            return con.Id;
        }

        Id accountId = resolveAccount(p.account, p.accountId, false, response);
        if (accountId == null) {
            throw new SaveException('A new participant needs accountId, or account.name to create one.');
        }
        con.AccountId = accountId;
        if (String.isBlank(con.LastName)) {
            con.LastName = 'Unknown';
        }
        insert con;
        response.createdContactIds.add(con.Id);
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

    // Account Id (input.id, else fallbackId) -> tag it, updating it with any supplied fields.
    // No Id but a name -> create the Account. Returns null when neither is available.
    private static Id resolveAccount(AccountInput input, String fallbackId, Boolean isHost, ResponseWrapper response) {
        String idValue = input != null && String.isNotBlank(input.id) ? input.id : fallbackId;

        Account acc = new Account();
        Boolean hasFields = false;
        if (input != null) {
            if (String.isNotBlank(input.name)) { acc.Name = input.name; hasFields = true; }
            if (input.phone != null) { acc.Phone = input.phone; hasFields = true; }
            if (input.email != null) { acc.Email__c = input.email; hasFields = true; }
            if (input.district != null) { acc.District__c = input.district; hasFields = true; }
            if (input.billingStreet != null) { acc.BillingStreet = input.billingStreet; hasFields = true; }
            if (input.billingCity != null) { acc.BillingCity = input.billingCity; hasFields = true; }
            if (input.billingState != null) { acc.BillingState = input.billingState; hasFields = true; }
            if (input.billingPostalCode != null) { acc.BillingPostalCode = input.billingPostalCode; hasFields = true; }
            if (input.billingCountry != null) { acc.BillingCountry = input.billingCountry; hasFields = true; }
        }

        if (String.isNotBlank(idValue)) {
            acc.Id = toId(idValue, Account.SObjectType, 'account id');
            if (hasFields) {
                update acc;
            }
            return acc.Id;
        }
        if (String.isBlank(acc.Name)) {
            return null;
        }
        if (isHost) {
            acc.Type = HOST_ACCOUNT_TYPE;
        }
        insert acc;
        response.createdAccountIds.add(acc.Id);
        return acc.Id;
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
        public String contactId;
        public String serviceRequestId;
        public ServiceRequestInput serviceRequest;
        public List<UserDocumentInput> userDocuments;
        public List<HostInput> hosts;
        public List<ParticipantInput> participants;
    }

    global class ServiceRequestInput {
        public String requestType;
        public String status;
        public String nameOfProposedNewHostInstitution;
        public String department;
        public String cityTown;
        public String state;
        public String country;
        public Date proposedStartDateInNhi;
        public String considerationsLedForThisInstitution;
        public String nameOfSponsorAtNhi;
        public String fellowshipSupervisorNameAtNhi;
        public String existingInfrastructureUseful;
        public String transitionPlanOfResearchActivity;
    }

    global class UserDocumentInput {
        public String id;              // User_Documents__c Id: update it. Omit to create
        public String userDocumentName;
        public String title;
        public String documentLink;
    }

    global class HostInput {
        public String associationId;   // Applicant_Host_Association__c Id
        public String isNonProfit;
        public AccountInput host;
    }

    global class AccountInput {
        public String id;
        public String name;
        public String phone;
        public String email;
        public String district;
        public String billingStreet;
        public String billingCity;
        public String billingState;
        public String billingPostalCode;
        public String billingCountry;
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
        public String accountId;       // new Contact only
        public AccountInput account;   // new Contact without accountId: create this Account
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
        public Id proposalId;
        public Id serviceRequestId;
        public List<Id> hostAssociationIds;
        public List<Id> participantAssociationIds;
        public List<Id> userDocumentIds;
        public List<Id> createdAccountIds;
        public List<Id> createdContactIds;
    }
}
