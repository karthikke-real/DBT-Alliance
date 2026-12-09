@RestResource(urlMapping='/InstitutionApplicationsAPI/*')
global without sharing class InstitutionApplicationsAPI {

    // Proposal RecordType DeveloperName -> role that is allowed to submit for that record type.
    // ECF/CPHE require Supervisor; IF/CPHI require Sponsor.
    private static final Map<String, String> RECORD_TYPE_TO_REQUIRED_ROLE = new Map<String, String>{
        'Early_Career_Fellowship_Basic_ECF' => 'Supervisor',
        'Clinical_and_Public_Health_Early_Career_Research_Fellowship_CPHE' => 'Supervisor',
        'Intermediate_Fellowship_Basic' => 'Sponsor',
        'Clinical_and_Public_Health_Intermediate_Research_Fellowship_CPHI' => 'Sponsor'
    };

    // Proposals in these statuses are post-award and are not listed by this API.
    private static final Set<String> EXCLUDED_PROPOSAL_STATUSES = new Set<String>{
        'Award', 'Finance', 'Monitor', 'Closure'
    };

    @HttpGet
    global static ResponseWrapper getApplications() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            String contactId = req.params.get('contactId');

            if (String.isBlank(contactId)) {
                response.success = false;
                response.message = 'contactId is required.';
                return response;
            }

            Id conId;
            try {
                conId = (Id) contactId;
                if (conId.getSObjectType() != Contact.SObjectType) {
                    response.success = false;
                    response.message = 'Invalid contactId: not a Contact Id.';
                    return response;
                }
            } catch (Exception e) {
                response.success = false;
                response.message = 'Invalid contactId format.';
                return response;
            }

            // Step 1: query PPA (Proposal_Participant_Association__c) by
            // Participant__c = the passed-in contactId. This contact is the
            // participant/endorser sitting directly on the proposal
            // (e.g. Supervisor/Sponsor), not resolved via any Account/host.
            List<Proposal_Participant_Association__c> ppaList = [
                SELECT Id, Participant__c, Participant__r.Name, Document_Status__c, Document_Uploaded__c, Document_URL__c,
                       Document_Status_for_Full__c, Document_Uploaded_for_Full__c, Document_URL_for_Full__c, Roles__c,
                       Proposal__r.Peer_Application_Stage__c,
                       Proposal__r.RecordType.DeveloperName,
                       Proposal__c, Proposal__r.Name, Proposal__r.Proposal_Id__c, Proposal__r.Proposal_Status__c,
                       Proposal__r.Application_Stages__c, Proposal__r.Sponsor_Supervisor_Same__c, Added_for_Full__c,
                       Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name, CreatedDate, Status__c
                FROM Proposal_Participant_Association__c
                WHERE Participant__c = :conId
                AND Proposal__c != null
                AND Proposal__r.Proposal_Status__c NOT IN :EXCLUDED_PROPOSAL_STATUSES
            ];

            if (ppaList.isEmpty()) {
                response.success = true;
                response.message = 'No applications found for this contact.';
                response.data    = new List<ApplicationItem>();
                return response;
            }

            Set<Id> proposalIds = new Set<Id>();
            for (Proposal_Participant_Association__c ppa : ppaList) {
                proposalIds.add(ppa.Proposal__c);
            }

            // Step 2: resolve the coordinating applicant per proposal via APA
            // (Applicant_Proposal_Association__c) where Is_Coordinator__c = true.
            Map<Id, Applicant_Proposal_Association__c> proposalToCoordinatorApa = new Map<Id, Applicant_Proposal_Association__c>();
            List<Applicant_Proposal_Association__c> coordinatorApaList = [
                SELECT Id, Proposal__c, Contact__c, Contact__r.Name
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds
                AND Is_Coordinator__c = true
            ];
            for (Applicant_Proposal_Association__c apa : coordinatorApaList) {
                // First match wins; expected to be unique per proposal.
                if (!proposalToCoordinatorApa.containsKey(apa.Proposal__c)) {
                    proposalToCoordinatorApa.put(apa.Proposal__c, apa);
                }
            }

            List<ApplicationItem> applications = new List<ApplicationItem>();

            for (Proposal_Participant_Association__c ppa : ppaList) {
                Applicant_Proposal_Association__c coordinatorApa = proposalToCoordinatorApa.get(ppa.Proposal__c);

                ApplicationItem item = new ApplicationItem();
                item.applicantName    = coordinatorApa != null ? coordinatorApa.Contact__r.Name : null;
                item.applicantId      = coordinatorApa != null ? coordinatorApa.Contact__c : null;
                item.apaId            = coordinatorApa != null ? coordinatorApa.Id : null; // Is_Coordinator__c = true APA record
                item.ppaId            = ppa.Id;
                item.participantId    = ppa.Participant__c;
                item.participantName  = ppa.Participant__r.Name;
                item.participantRole  = ppa.Roles__c;
                item.applicationName  = ppa.Proposal__r.Name;
                item.proposalId       = ppa.Proposal__r.Proposal_Id__c;
                item.proposalRecordId = ppa.Proposal__c;
                item.proposalPeerApplicationStage = ppa.Proposal__r.Peer_Application_Stage__c;
                item.scheme           = ppa.Proposal__r.Yearly_Scheme__r.Scheme_Items__r != null ? ppa.Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name : null;
                item.stage            = ppa.Proposal__r.Application_Stages__c!= null ? ppa.Proposal__r.Application_Stages__c : 'Full';
                item.status           = ppa.Proposal__r.Proposal_Status__c;
                item.documentStatus   = ppa.Document_Status__c;
                item.documentUrl      = ppa.Document_URL__c;
                item.documentStatusForFull = ppa.Document_Status_for_Full__c;
                item.documentUrlForFull = ppa.Document_URL_for_Full__c;
                item.createdDate      = ppa.CreatedDate != null ? ppa.CreatedDate.format('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'', 'UTC') : null;
                item.addedForFull     = ppa.Added_for_Full__c;
                item.sponsorSupervisorSame = ppa.Proposal__r.Sponsor_Supervisor_Same__c;
                item.supervisorOrsponsorActiveStatus = ppa.Status__c;
                item.participantCanSubmit = computeCanSubmit(
                    ppa.Proposal__r.RecordType.DeveloperName,
                    item.participantRole
                );
                applications.add(item);
            }

            response.success = true;
            response.message = 'Applications retrieved successfully.';
            response.data    = applications;
            return response;

        } catch (Exception e) {
            response.success = false;
            response.message = 'Error: ' + e.getMessage();
            return response;
        }
    }

    // Determines whether this participant's role is the one allowed to
    // submit for the proposal's record type (ECF/CPHE -> Supervisor, IF/CPHI -> Sponsor).
    // Role comparison is case-insensitive and matches on "contains" since
    // Roles__c may be a multi-select / semicolon-delimited value.
    private static Boolean computeCanSubmit(String recordTypeDevName, String participantRole) {
        if (String.isBlank(recordTypeDevName) || String.isBlank(participantRole)) {
            return false;
        }
        String requiredRole = RECORD_TYPE_TO_REQUIRED_ROLE.get(recordTypeDevName);
        if (String.isBlank(requiredRole)) {
            return false;
        }
        return participantRole.toLowerCase().contains(requiredRole.toLowerCase());
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global List<ApplicationItem> data;
    }

    // Single wrapper combining the PPA (participant/document) row with the
    // resolved coordinating applicant identity and the proposal's
    // scheme/stage/status, for a table sourced entirely by contactId
    // (PPA.Participant__c = contactId).
    global class ApplicationItem {
        global String applicantName;
        global String applicantId;
        global Id apaId; // Is_Coordinator__c = true APA record for this proposal
        global Id ppaId; // this PPA record's own Id
        global String participantId;
        global String participantName;
        global String participantRole; // PPA.Roles__c - this participant's role (e.g. Supervisor/Sponsor)
        global String applicationName;
        global String proposalId;
        global String proposalRecordId;
        global String proposalPeerApplicationStage;
        global String scheme;
        global String stage;
        global String status;
        global String documentStatus;
        global String documentUrl;
        global String documentStatusForFull;
        global String documentUrlForFull;
        global String createdDate;
        global Boolean addedForFull;
        global Boolean sponsorSupervisorSame; // Proposal.Sponsor_Supervisor_Same__c
        global String supervisorOrsponsorActiveStatus; // PPA.Status__c
        global Boolean participantCanSubmit; // true if this participant's role matches the record type's required submitter role
    }
}