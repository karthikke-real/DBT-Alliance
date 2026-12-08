/*
 * CommitteeInterviewDetailsAPI
 * -----------------------------------------------------------------------
 * GET /services/apexrest/CommitteeInterviewDetails/?proposalId=<Proposal__c Id>[&proposalCommitteeId=<Proposal_Committee__c Id>]
 *
 * Committee portal -> Interview -> application detail page.
 *   header      applicationId (Proposal_Id__c), contactName (coordinator), schemeName (Yearly Scheme > Scheme Item name)
 *   abstract    Proposal__c.Proposed_Research_highlighting_Elements__c
 *   applicant   name, host (AHA Host account), department, designation (Contact.Position__c), email, mailing address
 *   rating      yourRating = Proposal_Committee__c.Committee_Interview_Rating__c of proposalCommitteeId (null when not sent)
 *               overallRating = Proposal__c.Committee_Overall_Interview_Score__c
 *   tabs        committeeMembers  : Proposal_Committee__c rows of the proposal
 *               committeeComments : per Proposal Committee, its Committee_Member_Evaluation__c rows
 *               reviewerComments  : per Reviewer_Mapping__c (Reviewer_Type__c = 'Peer'), its Peer_Evaluation__c rows
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/CommitteeInterviewDetails/*')
global without sharing class CommitteeInterviewDetailsAPI {

    private static final String PEER_TYPE = 'Peer';

    @HttpGet
    global static ResponseWrapper getDetails() {
        ResponseWrapper response = new ResponseWrapper();
        String proposalIdParam = RestContext.request.params.get('proposalId');
        String committeeIdParam = RestContext.request.params.get('proposalCommitteeId');
        try {
            if (String.isBlank(proposalIdParam)) {
                return fail(response, 400, 'proposalId is required.');
            }
            Id proposalId;
            try {
                proposalId = Id.valueOf(proposalIdParam.trim());
            } catch (Exception e) {
                return fail(response, 400, 'proposalId is not a valid Id.');
            }
            if (proposalId.getSobjectType() != Proposal__c.SObjectType) {
                return fail(response, 400, 'proposalId must be a Proposal__c Id.');
            }
            Id committeeId;
            if (!String.isBlank(committeeIdParam)) {
                try {
                    committeeId = Id.valueOf(committeeIdParam.trim());
                } catch (Exception e) {
                    return fail(response, 400, 'proposalCommitteeId is not a valid Id.');
                }
                if (committeeId.getSobjectType() != Proposal_Committee__c.SObjectType) {
                    return fail(response, 400, 'proposalCommitteeId must be a Proposal_Committee__c Id.');
                }
            }

            List<Proposal__c> proposals = [
                SELECT Id, Proposal_Id__c, Proposed_Research_highlighting_Elements__c, All_Committee_Rating_Submitted__c,
                       Committee_Overall_Interview_Score__c,
                       Yearly_Scheme__r.Scheme_Items__r.Name
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];
            if (proposals.isEmpty()) {
                return fail(response, 404, 'Proposal not found.');
            }
            Proposal__c p = proposals[0];

            response.applicationId = p.Proposal_Id__c;
            response.schemeName = p.Yearly_Scheme__r?.Scheme_Items__r?.Name;
            response.abstractText = p.Proposed_Research_highlighting_Elements__c;
            response.overallRating = p.Committee_Overall_Interview_Score__c;
            response.allCommitteeRatingSubmitted = p.All_Committee_Rating_Submitted__c;

            // Coordinator contact
            ApplicantInfo applicant = new ApplicantInfo();
            for (Applicant_Proposal_Association__c apa : [
                SELECT Contact__c, Contact__r.Name, Contact__r.Department, Contact__r.Position__c,
                       Contact__r.Email, Contact__r.MailingStreet, Contact__r.MailingCity,
                       Contact__r.MailingState, Contact__r.MailingPostalCode, Contact__r.MailingCountry
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c = :proposalId AND Is_Coordinator__c = true
                ORDER BY CreatedDate ASC
                LIMIT 1
            ]) {
                Contact c = apa.Contact__r;
                if (c != null) {
                    response.contactName = c.Name;
                    applicant.applicantName = c.Name;
                    applicant.contactId = c.Id;
                    applicant.department = c.Department;
                    applicant.designation = c.Position__c;
                    applicant.email = c.Email;
                    applicant.mailingStreet = c.MailingStreet;
                    applicant.mailingCity = c.MailingCity;
                    applicant.mailingState = c.MailingState;
                    applicant.mailingPostalCode = c.MailingPostalCode;
                    applicant.mailingCountry = c.MailingCountry;
                    applicant.address = joinNonBlank(new List<String>{
                        c.MailingStreet, c.MailingCity, c.MailingState, c.MailingPostalCode, c.MailingCountry
                    });
                }
            }
            for (Applicant_Host_Association__c aha : [
                SELECT Host__r.Name
                FROM Applicant_Host_Association__c
                WHERE Proposal__c = :proposalId AND Host__c != null
                ORDER BY CreatedDate ASC
                LIMIT 1
            ]) {
                applicant.host = aha.Host__r.Name;
            }
            response.applicant = applicant;

            // Proposal Committee rows: members tab, your rating, and the parents of the committee comments.
            response.committeeMembers = new List<CommitteeMemberRow>();
            Map<Id, Proposal_Committee__c> committeeById = new Map<Id, Proposal_Committee__c>();
            for (Proposal_Committee__c pc : [
                SELECT Id, Commitee_Member_Name__c, Committee_Member__r.Committee_Master__r.First_Name__c, Committee_Member__r.Committee_Master__r.Last_Name__c,
                       Type__c, Committee_Reviewer__c, I_DCM__c, Committee_Interview_Rating__c, Conflict_Status__c,
                       Committee_Interview_Rating_Submitted__c
                FROM Proposal_Committee__c
                WHERE Proposal__c = :proposalId
                ORDER BY CreatedDate ASC
            ]) {
                committeeById.put(pc.Id, pc);
                CommitteeMemberRow row = new CommitteeMemberRow();
                row.proposalCommitteeId = pc.Id;
                row.name = memberName(pc);
                row.role = pc.Type__c;
                row.committeeReviewer = pc.Committee_Reviewer__c == true;
                row.dcm = pc.I_DCM__c == true;
                row.conflictStatus = pc.Conflict_Status__c;
                response.committeeMembers.add(row);
            }
            if (committeeId != null) {
                Proposal_Committee__c mine = committeeById.get(committeeId);
                if (mine == null) {
                    return fail(response, 400, 'The proposal committee record does not belong to this proposal.');
                }
                response.proposalCommitteeId = mine.Id;
                response.yourRating = mine.Committee_Interview_Rating__c;
                response.yourConflictStatus = mine.Conflict_Status__c;
                response.yourRatingSubmitted = mine.Committee_Interview_Rating_Submitted__c == true;
            }

            // Committee Comments: Committee_Member_Evaluation__c under each Proposal Committee
            Map<Id, CommitteeCommentGroup> commentGroups = new Map<Id, CommitteeCommentGroup>();
            response.committeeComments = new List<CommitteeCommentGroup>();
            for (Proposal_Committee__c pc : committeeById.values()) {
                // Only committee reviewers (Committee_Reviewer__c = true) are shown in Committee Comments
                if (pc.Committee_Reviewer__c != true) {
                    continue;
                }
                CommitteeCommentGroup g = new CommitteeCommentGroup();
                g.proposalCommitteeId = pc.Id;
                g.memberName = memberName(pc);
                g.role = pc.Type__c;
                g.evaluations = new List<CommitteeEvaluationRow>();
                commentGroups.put(pc.Id, g);
                response.committeeComments.add(g);
            }
            if (!commentGroups.isEmpty()) {
                for (Committee_Member_Evaluation__c e : [
                    SELECT Id, Name, Proposal_Committee__c, Section_Detail__c, Question__c, Answer__c, Description__c,
                           CreatedDate, LastModifiedDate
                    FROM Committee_Member_Evaluation__c
                    WHERE Proposal_Committee__c IN :commentGroups.keySet()
                    ORDER BY CreatedDate ASC
                ]) {
                    CommitteeEvaluationRow r = new CommitteeEvaluationRow();
                    r.id = e.Id;
                    r.name = e.Name;
                    r.proposalCommitteeId = e.Proposal_Committee__c;
                    r.sectionDetail = e.Section_Detail__c;
                    r.question = e.Question__c;
                    r.answer = e.Answer__c;
                    r.description = e.Description__c;
                    r.createdDate = e.CreatedDate;
                    r.lastModifiedDate = e.LastModifiedDate;
                    commentGroups.get(e.Proposal_Committee__c).evaluations.add(r);
                }
            }

            // Reviewer Comments: Peer_Evaluation__c under each Peer Reviewer_Mapping__c of the proposal
            Map<Id, ReviewerCommentGroup> reviewerGroups = new Map<Id, ReviewerCommentGroup>();
            response.reviewerComments = new List<ReviewerCommentGroup>();
            for (Reviewer_Mapping__c rm : [
                SELECT Id, Reviewer_Name__c, Reviewer_Type__c
                FROM Reviewer_Mapping__c
                WHERE Proposal__c = :proposalId AND Reviewer_Type__c = :PEER_TYPE
                ORDER BY CreatedDate ASC
            ]) {
                ReviewerCommentGroup g = new ReviewerCommentGroup();
                g.reviewerMappingId = rm.Id;
                g.reviewerName = rm.Reviewer_Name__c;
                g.reviewerType = rm.Reviewer_Type__c;
                g.evaluations = new List<PeerEvaluationRow>();
                reviewerGroups.put(rm.Id, g);
                response.reviewerComments.add(g);
            }
            if (!reviewerGroups.isEmpty()) {
                for (Peer_Evaluation__c e : [
                    SELECT Id, Name, Reviewer_Mapping__c, Question__c, Answer__c, Description__c,
                           CreatedDate, LastModifiedDate
                    FROM Peer_Evaluation__c
                    WHERE Reviewer_Mapping__c IN :reviewerGroups.keySet()
                    ORDER BY CreatedDate ASC
                ]) {
                    PeerEvaluationRow r = new PeerEvaluationRow();
                    r.id = e.Id;
                    r.name = e.Name;
                    r.reviewerMappingId = e.Reviewer_Mapping__c;
                    r.question = e.Question__c;
                    r.answer = e.Answer__c;
                    r.description = e.Description__c;
                    r.createdDate = e.CreatedDate;
                    r.lastModifiedDate = e.LastModifiedDate;
                    reviewerGroups.get(e.Reviewer_Mapping__c).evaluations.add(r);
                }
            }

            response.success = true;
            response.message = 'OK';
        } catch (Exception e) {
            return fail(response, 500, e.getMessage());
        }
        return response;
    }

    private static String memberName(Proposal_Committee__c pc) {
        if (!String.isBlank(pc.Commitee_Member_Name__c)) {
            return pc.Commitee_Member_Name__c;
        }
        if (pc.Committee_Member__r != null) {
            return joinNonBlank(new List<String>{ pc.Committee_Member__r.Committee_Master__r?.First_Name__c, pc.Committee_Member__r.Committee_Master__r?.Last_Name__c }, ' ');
        }
        return null;
    }

    private static String joinNonBlank(List<String> parts) {
        return joinNonBlank(parts, ', ');
    }

    private static String joinNonBlank(List<String> parts, String sep) {
        List<String> out = new List<String>();
        for (String s : parts) {
            if (!String.isBlank(s)) {
                out.add(s.trim());
            }
        }
        return out.isEmpty() ? null : String.join(out, sep);
    }

    private static ResponseWrapper fail(ResponseWrapper response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global String applicationId;          // Proposal_Id__c
        global String contactName;            // coordinator
        global String schemeName;             // Yearly Scheme > Scheme Item name
        global String abstractText;           // Proposed_Research_highlighting_Elements__c
        global ApplicantInfo applicant;
        global Id proposalCommitteeId;        // echo of the request parameter
        global Decimal yourRating;            // Proposal_Committee__c.Committee_Interview_Rating__c
        global Boolean allCommitteeRatingSubmitted; // Proposal.All_Committee_Rating_Submitted__c
        global String yourConflictStatus;         // Proposal_Committee__c.Conflict_Status__c
        global Boolean yourRatingSubmitted;       // Proposal_Committee__c.Committee_Interview_Rating_Submitted__c
        global Decimal overallRating;         // Proposal__c.Committee_Overall_Interview_Score__c
        global List<CommitteeMemberRow> committeeMembers;
        global List<CommitteeCommentGroup> committeeComments;
        global List<ReviewerCommentGroup> reviewerComments;
    }

    global class ApplicantInfo {
        global Id contactId;
        global String applicantName;
        global String host;                   // Applicant_Host_Association__c Host account name
        global String department;
        global String designation;            // Contact.Position__c
        global String email;
        global String address;                // mailing address on one line
        global String mailingStreet;
        global String mailingCity;
        global String mailingState;
        global String mailingPostalCode;
        global String mailingCountry;
    }

    global class CommitteeMemberRow {
        global Id proposalCommitteeId;
        global String name;
        global String role;                   // Type__c: Chair / Co-chair / DCM / Member
        global Boolean committeeReviewer;     // Committee_Reviewer__c
        global Boolean dcm;                   // I_DCM__c
        global String conflictStatus;         // Conflict_Status__c
    }

    global class CommitteeCommentGroup {
        global Id proposalCommitteeId;
        global String memberName;
        global String role;
        global List<CommitteeEvaluationRow> evaluations;
    }

    global class CommitteeEvaluationRow {
        global Id id;
        global String name;
        global Id proposalCommitteeId;
        global String sectionDetail;
        global String question;
        global String answer;
        global String description;
        global Datetime createdDate;
        global Datetime lastModifiedDate;
    }

    global class ReviewerCommentGroup {
        global Id reviewerMappingId;
        global String reviewerName;
        global String reviewerType;
        global List<PeerEvaluationRow> evaluations;
    }

    global class PeerEvaluationRow {
        global Id id;
        global String name;
        global Id reviewerMappingId;
        global String question;
        global String answer;
        global String description;
        global Datetime createdDate;
        global Datetime lastModifiedDate;
    }
}