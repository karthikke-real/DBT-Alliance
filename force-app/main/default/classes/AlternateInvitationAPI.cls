// Public endpoint for the MCG Team PI Alternate invitation (react page team-pi-alternate-invitation).
// The link is single-use: it can be answered once (Invited -> Accepted/Rejected) and only until
// Invitation_Expires_At__c. The token is never returned; it is checked against Invitation_Token_Hash__c
// (see MCGAlternateNotificationJob.digest). A reminder issues a new token, which invalidates older links.
@RestResource(urlMapping='/alternateInvitation')
global without sharing class AlternateInvitationAPI {
    global class Request { public Id participantId; public String token; public String action; }
    global class Pi {
        public String name;
        public String institution;
        public Boolean isLead = false;
    }
    global class Response {
        public Boolean success = false;
        public String message;
        public Id participantId;
        public String participationStatus;
        public Boolean canRespond = false;
        public Datetime expiresAt;
        public String alternateName;
        public String alternateEmail;
        public String piName;
        public String piInstitution;
        public String leadPIName;
        public List<String> piNames = new List<String>();
        public List<String> hostInstitutions = new List<String>();
        public List<Pi> pis = new List<Pi>();
        public String proposalReference;
        public String projectTitle;
        public String scheme;
    }
    private class InvitationException extends Exception {}
    private static final String INVALID = 'This link is invalid or has expired. Ask the Team Lead PI to resend it.';

    private static Additional_Partcipant__c verified(Request req, Boolean locked) {
        if (req == null || req.participantId == null || req.participantId.getSObjectType() != Additional_Partcipant__c.SObjectType
            || String.isBlank(req.token) || !Pattern.matches('^[a-f0-9]{64}$', req.token)) throw new InvitationException(INVALID);
        Id recordId = req.participantId;
        List<Additional_Partcipant__c> rows = Database.query('SELECT Id, Proposal__c, Contact__c, Email__c, Roles__c, Notify_through_Email__c, Participation_Status__c,'
            + ' Invitation_Token_Hash__c, Invitation_Expires_At__c, Contact__r.Name, Applicant_Proposal_Association__r.Contact__r.Name,'
            + ' Applicant_Proposal_Association__r.Contact__r.Account.Name, Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c,'
            + ' Proposal__r.Proposal_Status__c, Proposal__r.RecordType.DeveloperName'
            + ' FROM Additional_Partcipant__c WHERE Id = :recordId' + (locked ? ' FOR UPDATE' : ''));
        if (rows.size() != 1) throw new InvitationException(INVALID);
        Additional_Partcipant__c row = rows[0];
        if (row.Roles__c != 'Alternate PI' || row.Notify_through_Email__c != true || row.Proposal__c == null
            || row.Proposal__r.RecordType.DeveloperName != MCGTeamPIInvitationHandler.MCG_RECORD_TYPE
            || String.isBlank(row.Invitation_Token_Hash__c) || row.Invitation_Expires_At__c == null || row.Invitation_Expires_At__c <= System.now()
            || row.Invitation_Token_Hash__c != MCGAlternateNotificationJob.digest(req.token, row)) throw new InvitationException(INVALID);
        return row;
    }

    // Answers are accepted while the application is Draft, or after submission while the Lead PI's Other Roles section is reopened.
    private static Boolean open(Additional_Partcipant__c row) {
        return row.Proposal__r.Proposal_Status__c == 'Draft' || CollaborativeSponsorEndorsementRules.reopened(row.Proposal__c);
    }

    private static Response response(Additional_Partcipant__c row) {
        Response out = new Response();
        out.success = true; out.participantId = row.Id; out.participationStatus = row.Participation_Status__c; out.expiresAt = row.Invitation_Expires_At__c;
        out.canRespond = row.Participation_Status__c == 'Invited' && open(row);
        out.alternateName = row.Contact__r == null ? null : row.Contact__r.Name; out.alternateEmail = row.Email__c;
        if (row.Applicant_Proposal_Association__r != null && row.Applicant_Proposal_Association__r.Contact__r != null) {
            out.piName = row.Applicant_Proposal_Association__r.Contact__r.Name;
            out.piInstitution = row.Applicant_Proposal_Association__r.Contact__r.Account == null ? null : row.Applicant_Proposal_Association__r.Contact__r.Account.Name;
        }
        for (Applicant_Proposal_Association__c lead : [SELECT Contact__r.Name FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :row.Proposal__c AND PI_Role__c = 'Team Lead PI' AND Type__c = 'Applicant' ORDER BY CreatedDate LIMIT 1]) out.leadPIName = lead.Contact__r.Name;
        MCGAlternateNotificationJob.PiSummary summary = MCGAlternateNotificationJob.piSummaries(new Set<Id>{row.Proposal__c}).get(row.Proposal__c);
        if (summary != null) { out.piNames = summary.names; out.hostInstitutions = summary.institutions; }
        out.pis = pis(row.Proposal__c);
        out.proposalReference = row.Proposal__r.Proposal_Id__c; out.projectTitle = row.Proposal__r.Project_Title__c; out.scheme = 'mcg';
        return out;
    }

    // Every PI of the proposal (Applicant associations, whatever their status), Team Lead PI first, one entry per person,
    // each with that PI's own host institution.
    private static List<Pi> pis(Id proposalId) {
        List<Pi> result = new List<Pi>(); Map<Id, Pi> byContact = new Map<Id, Pi>(); List<Pi> leads = new List<Pi>();
        for (Applicant_Proposal_Association__c apa : [SELECT Contact__c, PI_Role__c, Contact__r.Name, Contact__r.Account.Name FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId AND Type__c = 'Applicant' AND Contact__c != null ORDER BY CreatedDate, Id]) {
            Pi entry = byContact.get(apa.Contact__c);
            if (entry == null) {
                entry = new Pi(); entry.name = apa.Contact__r.Name; entry.institution = apa.Contact__r.Account == null ? null : apa.Contact__r.Account.Name;
                byContact.put(apa.Contact__c, entry); result.add(entry);
            }
            if (apa.PI_Role__c == 'Team Lead PI') entry.isLead = true;
        }
        for (Pi entry : result) if (entry.isLead) leads.add(entry);
        for (Pi entry : result) if (!entry.isLead) leads.add(entry);
        return leads;
    }

    @HttpGet global static Response load() {
        try {
            Request req = new Request();
            req.participantId = (Id)RestContext.request.params.get('participantId'); req.token = RestContext.request.params.get('token');
            return response(verified(req, false));
        } catch (Exception error) { return failure(error); }
    }

    @HttpPost global static Response respond() {
        try {
            Request req = (Request)JSON.deserialize(RestContext.request.requestBody.toString(), Request.class);
            if (req == null || (req.action != 'accept' && req.action != 'reject')) throw new InvitationException('Choose accept or reject.');
            Additional_Partcipant__c row = verified(req, true);
            if (row.Participation_Status__c != 'Invited') throw new InvitationException('This link has already been used. Ask the Team Lead PI to resend the invitation.');
            if (!open(row)) throw new InvitationException('This application has been submitted, so the invitation can no longer be answered.');
            row.Participation_Status__c = req.action == 'accept' ? 'Accepted' : 'Rejected';
            update new Additional_Partcipant__c(Id = row.Id, Participation_Status__c = row.Participation_Status__c);
            return response(row);
        } catch (Exception error) { return failure(error); }
    }

    private static Response failure(Exception error) {
        RestContext.response.statusCode = 400;
        Response out = new Response();
        // Only our own messages are shown to the user; anything unexpected gets the generic one.
        out.message = error instanceof InvitationException ? error.getMessage() : INVALID;
        return out;
    }
}