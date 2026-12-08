// Interview proposals for a Committee Master (committee portal -> "Interview" page).
//
// GET /services/apexrest/interviewProposalsByCommittee?committeeMasterId=<Committee_Master__c Id>
//
// Path walked:
//   Committee_Master__c
//     -> Committee_Member__c        (Committee_Master__c lookup; a master can have many members)
//       -> Proposal_Committee__c    (Committee_Member__c lookup)
//         -> Proposal__c            (Proposal__c lookup)  where Proposal_Status__c = 'Interview'
//           -> Applicant_Proposal_Association__c -> Contact (the applicant)
//           -> Interview__c (Proposal__c lookup)  -> Date & Time (latest interview if rescheduled)
//
// A proposal that is reachable through several members of the same committee is returned once.
@RestResource(urlMapping='/interviewProposalsByCommittee/*')
global without sharing class InterviewProposalsByCommitteeAPI {

    private static final String INTERVIEW_STATUS = 'Interview';

    @HttpGet
    global static ResponseWrapper getInterviewProposals() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            String committeeMasterId = RestContext.request.params.get('committeeMasterId');
            if (String.isBlank(committeeMasterId)) {
                return fail(response, 'committeeMasterId is required', 400);
            }
            Id masterId;
            try {
                masterId = Id.valueOf(committeeMasterId.trim());
            } catch (Exception e) {
                return fail(response, 'committeeMasterId is not a valid Id', 400);
            }
            if (masterId.getSobjectType() != Committee_Master__c.SObjectType) {
                return fail(response, 'committeeMasterId must be a Committee_Master__c Id', 400);
            }

            // Committee Master -> Committee Members
            Set<Id> memberIds = new Map<Id, Committee_Member__c>([
                SELECT Id FROM Committee_Member__c WHERE Committee_Master__c = :masterId
            ]).keySet();

            // Committee Members -> Proposals in the Interview status (distinct, newest first)
            Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>();
            Map<Id, List<CommitteeAssignmentWrapper>> assignmentsByProposal = new Map<Id, List<CommitteeAssignmentWrapper>>();
            if (!memberIds.isEmpty()) {
                for (Proposal_Committee__c pc : [
                    SELECT Id, Committee_Member__c, Proposal__c,
                           Proposal__r.Scheme_Name__c,
                           Proposal__r.Proposal_Id__c,
                           Proposal__r.Project_Title__c
                    FROM Proposal_Committee__c
                    WHERE Committee_Member__c IN :memberIds
                    AND Proposal__c != NULL
                    AND Proposal__r.Proposal_Status__c = :INTERVIEW_STATUS
                    ORDER BY Proposal__r.CreatedDate DESC
                ]) {
                    if (!proposals.containsKey(pc.Proposal__c)) {
                        proposals.put(pc.Proposal__c, pc.Proposal__r);
                        assignmentsByProposal.put(pc.Proposal__c, new List<CommitteeAssignmentWrapper>());
                    }
                    assignmentsByProposal.get(pc.Proposal__c).add(new CommitteeAssignmentWrapper(pc));
                }
            }

            // Proposals -> Applicants (Contact via Applicant_Proposal_Association__c)
            Map<Id, List<ApplicantWrapper>> applicantsByProposal = new Map<Id, List<ApplicantWrapper>>();
            if (!proposals.isEmpty()) {
                for (Applicant_Proposal_Association__c apa : [
                    SELECT Proposal__c, Contact__c, Contact__r.Name, Contact__r.Email, PI_Role__c, Is_Coordinator__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c IN :proposals.keySet()
                    AND Contact__c != NULL
                    ORDER BY CreatedDate ASC
                ]) {
                    if (!applicantsByProposal.containsKey(apa.Proposal__c)) {
                        applicantsByProposal.put(apa.Proposal__c, new List<ApplicantWrapper>());
                    }
                    applicantsByProposal.get(apa.Proposal__c).add(new ApplicantWrapper(apa));
                }
            }

            // Proposals -> Interview__c (date & time). A reschedule creates another Interview__c,
            // so the most recently created one per proposal wins.
            Map<Id, Interview__c> interviewByProposal = new Map<Id, Interview__c>();
            if (!proposals.isEmpty()) {
                for (Interview__c interview : [
                    SELECT Id, Proposal__c, Start_Date_Time__c, End_Date_Time__c, Status__c,
                           Committee_Invite_Sent_At__c, Show_to_Committee_Member__c
                    FROM Interview__c
                    WHERE Proposal__c IN :proposals.keySet()
                    ORDER BY CreatedDate DESC
                ]) {
                    if (!interviewByProposal.containsKey(interview.Proposal__c)) {
                        interviewByProposal.put(interview.Proposal__c, interview);
                    }
                }
            }

            for (Proposal__c p : proposals.values()) {
                response.proposals.add(new ProposalWrapper(
                    p, applicantsByProposal.get(p.Id), interviewByProposal.get(p.Id),
                    assignmentsByProposal.get(p.Id)
                ));
            }
            response.success = true;
            response.count = response.proposals.size();
            response.message = response.proposals.isEmpty()
                ? 'No proposals in Interview status for this committee'
                : 'Success';
            RestContext.response.statusCode = 200;
        } catch (Exception e) {
            fail(response, 'Error: ' + e.getMessage(), 500);
        }
        return response;
    }

    private static ResponseWrapper fail(ResponseWrapper response, String message, Integer statusCode) {
        response.success = false;
        response.message = message;
        if (RestContext.response != null) {
            RestContext.response.statusCode = statusCode;
        }
        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global Integer count;
        global List<ProposalWrapper> proposals;

        global ResponseWrapper() {
            this.success = false;
            this.count = 0;
            this.proposals = new List<ProposalWrapper>();
        }
    }

    global class ProposalWrapper {
        global Id proposalRecordId;
        global String schemeName;
        global String proposalId;
        global String projectTitle;
        // Normally one; more than one when the proposal has co-applicants.
        global List<ApplicantWrapper> applicants;
        // Date & Time from Interview__c; all null until an interview has been scheduled.
        global Id interviewId;
        global Datetime startDateTime;
        global Datetime endDateTime;
        global String interviewStatus;
        // Interview__c.Committee_Invite_Sent_At__c and Show_to_Committee_Member__c (same Interview__c as above; set by the "Email to Committee Member" button).
        global Datetime committeeInviteSentAt;
        global Boolean showToCommitteeMember;
        // One entry per Proposal_Committee__c row (Committee_Member__c) linking this proposal to the committee.
        global List<CommitteeAssignmentWrapper> committeeAssignments;

        global ProposalWrapper(
            Proposal__c p, List<ApplicantWrapper> applicants, Interview__c interview,
            List<CommitteeAssignmentWrapper> committeeAssignments
        ) {
            this.committeeAssignments = committeeAssignments == null
                ? new List<CommitteeAssignmentWrapper>()
                : committeeAssignments;
            this.proposalRecordId = p.Id;
            this.schemeName = p.Scheme_Name__c;
            this.proposalId = p.Proposal_Id__c;
            this.projectTitle = p.Project_Title__c;
            this.applicants = applicants == null ? new List<ApplicantWrapper>() : applicants;
            if (interview != null) {
                this.interviewId = interview.Id;
                this.startDateTime = interview.Start_Date_Time__c;
                this.endDateTime = interview.End_Date_Time__c;
                this.interviewStatus = interview.Status__c;
                this.committeeInviteSentAt = interview.Committee_Invite_Sent_At__c;
                this.showToCommitteeMember = interview.Show_to_Committee_Member__c;
            }
        }
    }

    global class CommitteeAssignmentWrapper {
        global Id proposalCommitteeId;
        global Id committeeMemberId;

        global CommitteeAssignmentWrapper(Proposal_Committee__c pc) {
            this.proposalCommitteeId = pc.Id;
            this.committeeMemberId = pc.Committee_Member__c;
        }
    }

    global class ApplicantWrapper {
        global Id contactId;
        global String name;
        global String email;
        global String piRole;
        global Boolean isCordinator;

        global ApplicantWrapper(Applicant_Proposal_Association__c apa) {
            this.contactId = apa.Contact__c;
            this.name = apa.Contact__r.Name;
            this.email = apa.Contact__r.Email;
            this.piRole = apa.PI_Role__c;
            this.isCordinator = apa.Is_Coordinator__c;
        }
    }
}