/**
 * @description GET API for the Service Request "Host / Participant" step.
 *
 * GET /services/apexrest/GetServiceRequestHostParticipant?proposalId=<Proposal Id>[&hostAccountId=<Account Id>][&serviceRequestId=<Service Request Id>]
 *
 *   serviceRequestId -> serviceRequests: only that Service Request (with its documents); if proposalId is also sent,
 *                       the Service Request must belong to that proposal
 *
 *   proposalId     -> hosts: Applicant_Host_Association__c (Added_at_Service_Request__c = true) with the Host Account
 *                     participants: Proposal_Participant_Association__c (Added_at_Service_Request__c = true) with the Contact
 *                     serviceRequests: Service_Request__c (Active_Grant__c = proposalId) with their User_Documents__c
 *                     oldHost: the host being replaced = the Old_AhaId__c tagged on the new AHA. It holds the old AHA (all
 *                     fields), the old host Account and oldParticipants = PPAs (Added_at_Service_Request__c = false, any
 *                     status) whose Participant's Account is the old host (all PPA fields + the Contact data)
 *                     existingHost: the proposal's current host = its AHA with Added_at_Service_Request__c = false (the Active
 *                     one if there are several, else the latest). It holds the AHA (all fields), the host Account and the
 *                     participants = PPAs (Added_at_Service_Request__c = false) whose Contact belongs to that host
 *   hostAccountId  -> hostAccount: the Account details, hostAccountContacts: all Contacts of that Account
 *
 * At least one of proposalId / hostAccountId / serviceRequestId is required; they can be sent together.
 */
@RestResource(urlMapping='/GetServiceRequestHostParticipant/*')
global without sharing class GetServiceRequestHostParticipantAPI {

    @HttpGet
    global static ResponseWrapper getDetails() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            String proposalIdParam = RestContext.request.params.get('proposalId');
            String hostAccountIdParam = RestContext.request.params.get('hostAccountId');
            String serviceRequestIdParam = RestContext.request.params.get('serviceRequestId');

            if (String.isBlank(proposalIdParam) && String.isBlank(hostAccountIdParam)
                && String.isBlank(serviceRequestIdParam)) {
                response.success = false;
                response.message = 'proposalId, hostAccountId or serviceRequestId is required.';
                return response;
            }

            Id proposalId;
            Id serviceRequestId;
            if (String.isNotBlank(serviceRequestIdParam)) {
                serviceRequestId = toId(serviceRequestIdParam, Service_Request__c.SObjectType, 'serviceRequestId');
            }

            if (String.isNotBlank(proposalIdParam)) {
                proposalId = toId(proposalIdParam, Proposal__c.SObjectType, 'proposalId');
                List<Proposal__c> proposals = [SELECT Id FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
                if (proposals.isEmpty()) {
                    response.success = false;
                    response.message = 'No Proposal found for the given proposalId.';
                    return response;
                }
                response.proposalId = proposalId;
                response.hosts = getHosts(proposalId);
                response.participants = getParticipants(proposalId);

                // The host being replaced (tagged in Old_AhaId__c of the new AHA) with its participants
                response.oldHost = getOldHost(proposalId);

                // The existing (current) host of the proposal: its AHA, the host Account and the participants
                response.existingHost = getExistingHost(proposalId);
            }

            if (proposalId != null || serviceRequestId != null) {
                response.serviceRequests = getServiceRequests(proposalId, serviceRequestId);
                if (serviceRequestId != null && response.serviceRequests.isEmpty()) {
                    response.success = false;
                    response.message = 'No Service Request found for the given serviceRequestId.';
                    return response;
                }
            }

            if (String.isNotBlank(hostAccountIdParam)) {
                Id hostAccountId = toId(hostAccountIdParam, Account.SObjectType, 'hostAccountId');
                HostWrapper hostAccount = getHostAccount(hostAccountId);
                if (hostAccount == null) {
                    response.success = false;
                    response.message = 'No Account found for the given hostAccountId.';
                    return response;
                }
                response.hostAccount = hostAccount;
                response.hostAccountContacts = getAccountContacts(hostAccountId);
            }

            response.success = true;
            response.message = 'Service request host and participant details retrieved successfully.';
        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving details: ' + ex.getMessage();
        }
        return response;
    }

    private static Id toId(String value, Schema.SObjectType expectedType, String paramName) {
        try {
            Id recordId = (Id) value;
            if (recordId.getSObjectType() == expectedType) {
                return recordId;
            }
        } catch (Exception e) {
            // falls through to the error below
        }
        throw new ServiceRequestException('Invalid ' + paramName + '.');
    }

    // Hosts added at Service Request time: AHA + the Host Account.
    private static List<AssociationWrapper> getHosts(Id proposalId) {
        List<Applicant_Host_Association__c> ahaList = [
            SELECT Id, Name, Host__c, Applicant__c, Status__c, Old_AhaId__c,
                   Is_the_Host_Instituition_not_for_profit__c, Added_at_Service_Request__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId
            AND Added_at_Service_Request__c = true
            AND Host__c != null
            ORDER BY CreatedDate ASC
        ];

        Set<Id> hostIds = new Set<Id>();
        for (Applicant_Host_Association__c aha : ahaList) {
            hostIds.add(aha.Host__c);
        }
        Map<Id, Account> accountMap = hostIds.isEmpty()
            ? new Map<Id, Account>()
            : new Map<Id, Account>([
                SELECT Id, Name, Phone, Email__c, District__c,
                       BillingStreet, BillingCity, BillingState, BillingPostalCode, BillingCountry
                FROM Account
                WHERE Id IN :hostIds
            ]);

        List<AssociationWrapper> result = new List<AssociationWrapper>();
        for (Applicant_Host_Association__c aha : ahaList) {
            AssociationWrapper aw = new AssociationWrapper();
            aw.associationId = aha.Id;
            aw.associationName = aha.Name;
            aw.applicantId = aha.Applicant__c;
            aw.status = aha.Status__c;
            aw.isNonProfit = aha.Is_the_Host_Instituition_not_for_profit__c;
            aw.addedAtServiceRequest = aha.Added_at_Service_Request__c;
            aw.oldAssociationId = aha.Old_AhaId__c;
            if (accountMap.containsKey(aha.Host__c)) {
                aw.host = new HostWrapper(accountMap.get(aha.Host__c));
            }
            result.add(aw);
        }
        return result;
    }

    // The host being replaced. Found through the new AHA of the proposal (Added_at_Service_Request__c = true): its
    // Old_AhaId__c is the old AHA (the latest new AHA that carries the tag). Returns the old AHA with all its fields, the old
    // host Account, and the old participants = PPAs not added at a Service Request (any status) whose Contact belongs to the
    // old host Account, with all PPA fields and the Contact data. Null when no new AHA is tagged.
    private static OldHostWrapper getOldHost(Id proposalId) {
        Id oldAhaId;
        for (Applicant_Host_Association__c newAha : [
            SELECT Old_AhaId__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId AND Added_at_Service_Request__c = true AND Old_AhaId__c != null
            ORDER BY CreatedDate DESC
            LIMIT 1
        ]) {
            oldAhaId = newAha.Old_AhaId__c;
        }
        if (oldAhaId == null) {
            return null;
        }

        List<Applicant_Host_Association__c> ahaRows = Database.query(
            'SELECT ' + allFields(Applicant_Host_Association__c.SObjectType) + ' FROM Applicant_Host_Association__c WHERE Id = :oldAhaId'
        );
        if (ahaRows.isEmpty()) {
            return null;
        }
        OldHostWrapper result = new OldHostWrapper();
        result.oldAhaId = oldAhaId;
        result.oldAha = ahaRows[0];
        result.oldParticipants = new List<OldParticipantWrapper>();

        Id oldHostId = ahaRows[0].Host__c;
        if (oldHostId == null) {
            return result;
        }
        result.oldHostAccountId = oldHostId;
        result.oldHostAccount = getHostAccount(oldHostId);
        result.oldParticipants = getHostParticipants(proposalId, oldHostId);
        return result;
    }

    // The existing host of the proposal: its current AHA (Added_at_Service_Request__c = false, with a Host) with all its
    // fields, the host Account, and the participants (PPAs not added at a Service Request whose Contact belongs to that
    // host Account, all PPA fields + the Contact data). When there are several such AHAs the Active one wins, otherwise
    // the latest. Null when the proposal has no such AHA.
    private static ExistingHostWrapper getExistingHost(Id proposalId) {
        Id ahaId;
        for (Applicant_Host_Association__c aha : [
            SELECT Id, Status__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposalId AND Added_at_Service_Request__c = false AND Host__c != null
            ORDER BY CreatedDate DESC
        ]) {
            // if (aha.Status__c == 'Active') {
            //     ahaId = aha.Id;
            //     break;
            // }
            if (ahaId == null) {
                ahaId = aha.Id;
            }
        }
        if (ahaId == null) {
            return null;
        }

        List<Applicant_Host_Association__c> ahaRows = Database.query(
            'SELECT ' + allFields(Applicant_Host_Association__c.SObjectType) + ' FROM Applicant_Host_Association__c WHERE Id = :ahaId'
        );
        if (ahaRows.isEmpty()) {
            return null;
        }
        ExistingHostWrapper result = new ExistingHostWrapper();
        result.ahaId = ahaId;
        result.aha = ahaRows[0];
        result.hostAccountId = ahaRows[0].Host__c;
        result.hostAccount = getHostAccount(ahaRows[0].Host__c);
        result.participants = getHostParticipants(proposalId, ahaRows[0].Host__c);
        return result;
    }

    private static List<ContactInfo> getAccountContacts(Id accountId) {
        List<ContactInfo> result = new List<ContactInfo>();
        for (Contact con : [
            SELECT Id, Name, Salutation, FirstName, MiddleName, LastName, Suffix, Account.Name,
                   AccountId, Email, Birthdate, Department, Gender__c, Nationality__c, Position__c, Phone,
                   Research_Experience_After_Viva_Date_Yrs__c, Research_Experience_After_Viva_Date_Mont__c,
                   MailingStreet, MailingCity, MailingState, MailingPostalCode, MailingCountry
            FROM Contact
            WHERE AccountId = :accountId
            ORDER BY Name ASC
        ]) {
            ContactInfo ci = new ContactInfo();
            fillContact(ci, con);
            result.add(ci);
        }
        return result;
    }

    private static HostWrapper getHostAccount(Id hostId) {
        for (Account acc : [
            SELECT Id, Name, Phone, Email__c, District__c,
                   BillingStreet, BillingCity, BillingState, BillingPostalCode, BillingCountry
            FROM Account
            WHERE Id = :hostId
        ]) {
            return new HostWrapper(acc);
        }
        return null;
    }

    // PPAs of the proposal not added at a Service Request whose Contact belongs to the host Account: all PPA fields + Contact data.
    private static List<OldParticipantWrapper> getHostParticipants(Id proposalId, Id hostId) {
        List<OldParticipantWrapper> result = new List<OldParticipantWrapper>();
        List<Proposal_Participant_Association__c> ppaRows = Database.query(
            'SELECT ' + allFields(Proposal_Participant_Association__c.SObjectType) + ' FROM Proposal_Participant_Association__c'
            + ' WHERE Proposal__c = :proposalId AND Added_at_Service_Request__c = false AND Participant__c != null'
            + ' AND Participant__r.AccountId = :hostId ORDER BY CreatedDate ASC'
        );
        Map<Id, ParticipantWrapper> contactDataByPpa = new Map<Id, ParticipantWrapper>();
        for (ParticipantWrapper pw : toParticipantWrappers(ppaRows)) {
            contactDataByPpa.put(pw.ppaId, pw);
        }
        for (Proposal_Participant_Association__c ppa : ppaRows) {
            ParticipantWrapper contactData = contactDataByPpa.get(ppa.Id);
            if (contactData == null) {
                continue;   // the Contact can't be read
            }
            OldParticipantWrapper op = new OldParticipantWrapper();
            op.oldPpaId = ppa.Id;
            op.oldParticipantId = ppa.Participant__c;
            op.oldPpa = ppa;
            op.participant = contactData;
            result.add(op);
        }
        return result;
    }

    // Every field of the object the running user can read, for a SELECT that returns "all fields of the record".
    private static String allFields(Schema.SObjectType objectType) {
        List<String> names = new List<String>();
        for (Schema.SObjectField f : objectType.getDescribe().fields.getMap().values()) {
            if (f.getDescribe().isAccessible()) {
                names.add(f.getDescribe().getName());
            }
        }
        return String.join(names, ', ');
    }

    // Participants added at Service Request time: PPA + the Contact.
    private static List<ParticipantWrapper> getParticipants(Id proposalId) {
        return toParticipantWrappers([
            SELECT Id, Participant__c, Roles__c, Stage__c, Status__c,
                   Relationship_of_current_app_to_Host__c, Added_at_Service_Request__c
            FROM Proposal_Participant_Association__c
            WHERE Proposal__c = :proposalId
            AND Added_at_Service_Request__c = true
            AND Participant__c != null
            ORDER BY CreatedDate ASC
        ]);
    }

    // PPA + the Contact of each (a PPA whose Contact can't be read is skipped).
    private static List<ParticipantWrapper> toParticipantWrappers(List<Proposal_Participant_Association__c> ppaList) {
        Set<Id> contactIds = new Set<Id>();
        for (Proposal_Participant_Association__c ppa : ppaList) {
            contactIds.add(ppa.Participant__c);
        }
        Map<Id, Contact> contactMap = contactIds.isEmpty()
            ? new Map<Id, Contact>()
            : new Map<Id, Contact>([
                SELECT Id, Name, Salutation, FirstName, MiddleName, LastName, Suffix, Account.Name,
                       AccountId, Email, Birthdate, Department, Gender__c, Nationality__c, Position__c, Phone,
                       Research_Experience_After_Viva_Date_Yrs__c, Research_Experience_After_Viva_Date_Mont__c,
                       MailingStreet, MailingCity, MailingState, MailingPostalCode, MailingCountry
                FROM Contact
                WHERE Id IN :contactIds
            ]);

        List<ParticipantWrapper> result = new List<ParticipantWrapper>();
        for (Proposal_Participant_Association__c ppa : ppaList) {
            Contact con = contactMap.get(ppa.Participant__c);
            if (con == null) {
                continue;
            }
            ParticipantWrapper pw = new ParticipantWrapper();
            fillContact(pw, con);
            pw.ppaId = ppa.Id;
            pw.role = ppa.Roles__c;
            pw.stage = ppa.Stage__c;
            pw.status = ppa.Status__c;
            pw.relationshipOfCurrentApplicant = ppa.Relationship_of_current_app_to_Host__c;
            pw.addedAtServiceRequest = ppa.Added_at_Service_Request__c;
            result.add(pw);
        }
        return result;
    }

    // Service Requests of the proposal (Active_Grant__c) and/or a single Service Request, with their documents.
    private static List<ServiceRequestWrapper> getServiceRequests(Id proposalId, Id serviceRequestId) {
        List<String> filters = new List<String>();
        if (proposalId != null) {
            filters.add('Active_Grant__c = :proposalId');
        }
        if (serviceRequestId != null) {
            filters.add('Id = :serviceRequestId');
        }
        List<Service_Request__c> srList = Database.query(
            'SELECT Id, Name, Request_Type__c, Status__c, CreatedDate, Applicant__c, Applicant__r.Name, '
            + 'Name_of_Proposed_New_Host_institution__c, Department__c, City_Town__c, State__c, Country__c, '
            + 'Proposed_Start_Date_in_NHI__c, Considerations_led_for_this_institution__c, '
            + 'Name_of_Sponsor_at_NHI__c, lFellowship_Supervisor_Name_at_NHI__c, '
            + 'Existing_infrastructure_useful__c, Transition_plan_of_research_activity__c '
            + 'FROM Service_Request__c WHERE ' + String.join(filters, ' AND ')
            + ' ORDER BY CreatedDate DESC'
        );

        Map<Id, List<DocumentWrapper>> docsBySr = new Map<Id, List<DocumentWrapper>>();
        if (!srList.isEmpty()) {
            for (User_Documents__c doc : [
                SELECT Id, Name, User_Document_Name__c, Title__c, Document_Link__c, Service_Request__c
                FROM User_Documents__c
                WHERE Service_Request__c IN :srList
                ORDER BY CreatedDate ASC
            ]) {
                if (!docsBySr.containsKey(doc.Service_Request__c)) {
                    docsBySr.put(doc.Service_Request__c, new List<DocumentWrapper>());
                }
                docsBySr.get(doc.Service_Request__c).add(new DocumentWrapper(doc));
            }
        }

        List<ServiceRequestWrapper> result = new List<ServiceRequestWrapper>();
        for (Service_Request__c sr : srList) {
            ServiceRequestWrapper w = new ServiceRequestWrapper(sr);
            w.documents = docsBySr.containsKey(sr.Id) ? docsBySr.get(sr.Id) : new List<DocumentWrapper>();
            result.add(w);
        }
        return result;
    }

    private static void fillContact(ContactInfo ci, Contact con) {
        ci.contactId = con.Id;
        ci.name = con.Name;
        ci.salutation = con.Salutation;
        ci.firstName = con.FirstName;
        ci.middleName = con.MiddleName;
        ci.lastName = con.LastName;
        ci.suffix = con.Suffix;
        ci.accountId = con.AccountId;
        ci.organisation = con.Account.Name;
        ci.email = con.Email;
        ci.birthdate = con.Birthdate;
        ci.department = con.Department;
        ci.gender = con.Gender__c;
        ci.nationality = con.Nationality__c;
        ci.currentPosition = con.Position__c;
        ci.telePhone = con.Phone;
        ci.experienceinMonths = con.Research_Experience_After_Viva_Date_Mont__c;
        ci.experienceinYears = con.Research_Experience_After_Viva_Date_Yrs__c;
        ci.mailingStreet = con.MailingStreet;
        ci.mailingCity = con.MailingCity;
        ci.mailingState = con.MailingState;
        ci.mailingPostalCode = con.MailingPostalCode;
        ci.mailingCountry = con.MailingCountry;
    }

    global class ServiceRequestException extends Exception {}

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global Id proposalId;
        global List<AssociationWrapper> hosts;          // proposalId: AHA with Added_at_Service_Request__c = true
        global List<ParticipantWrapper> participants;   // proposalId: PPA with Added_at_Service_Request__c = true
        global List<ServiceRequestWrapper> serviceRequests; // proposalId: Service Requests with their documents
        global OldHostWrapper oldHost;                  // proposalId: the host being replaced (Old_AhaId__c of the new AHA)
        global ExistingHostWrapper existingHost;        // proposalId: the proposal's current host (AHA with Added_at_Service_Request__c = false)
        global HostWrapper hostAccount;                 // hostAccountId: the Account
        global List<ContactInfo> hostAccountContacts;   // hostAccountId: the Account's Contacts
    }

    // The existing host: its AHA (every field), the host Account, and the participants that belong to that host
    global class ExistingHostWrapper {
        global Id ahaId;
        global Applicant_Host_Association__c aha;          // all fields of the existing AHA
        global Id hostAccountId;
        global HostWrapper hostAccount;                    // the host Account
        global List<OldParticipantWrapper> participants;   // PPAs (Added_at_Service_Request__c = false) whose Contact belongs to the host
    }

    // The old host: the old AHA (every field), its Host Account, and the old participants
    global class OldHostWrapper {
        global Id oldAhaId;
        global Applicant_Host_Association__c oldAha;       // all fields of the old AHA
        global Id oldHostAccountId;
        global HostWrapper oldHostAccount;                 // the old host Account
        global List<OldParticipantWrapper> oldParticipants;
    }

    // An old participant: PPA (Added_at_Service_Request__c = false) whose Contact belongs to the old host Account
    global class OldParticipantWrapper {
        global Id oldPpaId;
        global Id oldParticipantId;                        // the Contact Id
        global Proposal_Participant_Association__c oldPpa; // all fields of the old PPA
        global ParticipantWrapper participant;             // the Contact data (plus the PPA's role / stage / status)
    }

    global class ServiceRequestWrapper {
        global Id id;
        global String requestId;       // Service_Request__c Name (auto number)
        global String requestType;
        global String status;
        global Datetime createdDate;
        global Id applicantId;
        global String applicantName;
        global String newHostInstitutionName;
        global String department;
        global String cityTown;
        global String state;
        global String country;
        global Date proposedStartDateInNHI;
        global String considerationsForInstitution;
        global String sponsorNameAtNHI;
        global String fellowshipSupervisorNameAtNHI;
        global String existingInfrastructureUseful;
        global String transitionPlan;
        global List<DocumentWrapper> documents;

        global ServiceRequestWrapper(Service_Request__c sr) {
            this.id = sr.Id;
            this.requestId = sr.Name;
            this.requestType = sr.Request_Type__c;
            this.status = sr.Status__c;
            this.createdDate = sr.CreatedDate;
            this.applicantId = sr.Applicant__c;
            this.applicantName = sr.Applicant__r.Name;
            this.newHostInstitutionName = sr.Name_of_Proposed_New_Host_institution__c;
            this.department = sr.Department__c;
            this.cityTown = sr.City_Town__c;
            this.state = sr.State__c;
            this.country = sr.Country__c;
            this.proposedStartDateInNHI = sr.Proposed_Start_Date_in_NHI__c;
            this.considerationsForInstitution = sr.Considerations_led_for_this_institution__c;
            this.sponsorNameAtNHI = sr.Name_of_Sponsor_at_NHI__c;
            this.fellowshipSupervisorNameAtNHI = sr.lFellowship_Supervisor_Name_at_NHI__c;
            this.existingInfrastructureUseful = sr.Existing_infrastructure_useful__c;
            this.transitionPlan = sr.Transition_plan_of_research_activity__c;
        }
    }

    global class DocumentWrapper {
        global Id id;
        global String name;
        global String userDocumentName;
        global String title;
        global String documentLink;

        global DocumentWrapper(User_Documents__c doc) {
            this.id = doc.Id;
            this.name = doc.Name;
            this.userDocumentName = doc.User_Document_Name__c;
            this.title = doc.Title__c;
            this.documentLink = doc.Document_Link__c;
        }
    }

    global class AssociationWrapper {
        global Id associationId;       // Applicant_Host_Association__c Id
        global String associationName;
        global Id applicantId;
        global String status;
        global String isNonProfit;
        global Boolean addedAtServiceRequest;
        global Id oldAssociationId;    // Old_AhaId__c: the AHA this one replaces
        global HostWrapper host;
    }

    global class HostWrapper {
        global Id id;
        global String name;
        global String phone;
        global String email;
        global String district;
        global String billingStreet;
        global String billingCity;
        global String billingState;
        global String billingPostalCode;
        global String billingCountry;

        global HostWrapper(Account acc) {
            this.id = acc.Id;
            this.name = acc.Name;
            this.phone = acc.Phone;
            this.email = acc.Email__c;
            this.district = acc.District__c;
            this.billingStreet = acc.BillingStreet;
            this.billingCity = acc.BillingCity;
            this.billingState = acc.BillingState;
            this.billingPostalCode = acc.BillingPostalCode;
            this.billingCountry = acc.BillingCountry;
        }
    }

    global virtual class ContactInfo {
        global Id contactId;
        global String name;
        global String salutation;
        global String firstName;
        global String middleName;
        global String lastName;
        global String suffix;
        global Id accountId;
        global String organisation;
        global String email;
        global Date birthdate;
        global String department;
        global String gender;
        global String nationality;
        global String currentPosition;
        global String telePhone;
        global Decimal experienceinMonths;
        global Decimal experienceinYears;
        global String mailingStreet;
        global String mailingCity;
        global String mailingState;
        global String mailingPostalCode;
        global String mailingCountry;
    }

    global class ParticipantWrapper extends ContactInfo {
        global Id ppaId;               // Proposal_Participant_Association__c Id
        global String role;
        global String stage;
        global String status;
        global String relationshipOfCurrentApplicant;
        global Boolean addedAtServiceRequest;
    }
}