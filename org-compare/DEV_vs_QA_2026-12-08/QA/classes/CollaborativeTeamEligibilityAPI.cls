@RestResource(urlMapping='/collaborativeTeamEligibility')
global without sharing class CollaborativeTeamEligibilityAPI {
    private static final Set<String> SCHEMES = new Set<String>{'Multi_institutional_Collaborative_Grants_MCG','Catalytic_Collaborative_Grants_CCG','Career_Development_Grants_CDG'};
    global class Request {
        public String action;
        public Id proposalId;
        public Id actorContactId;
        public List<CollaborativeEligibilityValidator.Answer> answers;
    }
    global class Response {
        public Boolean success = false;
        public String message;
        public Boolean required = false;
        public String participationStatus;
        public Boolean interestRequired = false;
        public Boolean eligible;
        public List<String> issues;
        public Id apaId;
        public Id yearlySchemeId;
    }
    private class EligibilityException extends Exception {}
    private static Applicant_Proposal_Association__c actor(Request req, Boolean lockRow) {
        if(req == null || req.proposalId == null || req.actorContactId == null) throw new EligibilityException('Proposal and applicant are required.');
        Proposal__c proposal = [SELECT Yearly_Scheme__c,RecordType.DeveloperName,Application_Stages__c FROM Proposal__c WHERE Id=:req.proposalId];
        if(!SCHEMES.contains(proposal.RecordType.DeveloperName) || proposal.Application_Stages__c != 'Full') throw new EligibilityException('Unsupported application.');
        List<Applicant_Proposal_Association__c> rows;
        if(lockRow) rows=[SELECT Id,PI_Role__c,Team_Eligibility_Confirmed_At__c,Proposal__r.Yearly_Scheme__c, Proposal__r.Proposal_Status__c, Team_Participation_Status__c, Team_Interest_Confirmed_At__c, Email_Sent__c FROM Applicant_Proposal_Association__c WHERE Proposal__c=:req.proposalId AND Contact__c=:req.actorContactId AND Type__c='Applicant' FOR UPDATE];
        else rows=[SELECT Id,PI_Role__c,Team_Eligibility_Confirmed_At__c,Proposal__r.Yearly_Scheme__c, Proposal__r.Proposal_Status__c, Team_Participation_Status__c, Team_Interest_Confirmed_At__c, Email_Sent__c FROM Applicant_Proposal_Association__c WHERE Proposal__c=:req.proposalId AND Contact__c=:req.actorContactId AND Type__c='Applicant'];
        if(rows.size()!=1 || !CollaborativeRoles.isInvestigator(rows[0].PI_Role__c)) throw new EligibilityException('Your investigator association could not be verified.');
        return rows[0];
    }
    private static Response status(Applicant_Proposal_Association__c row) {
        Response out=new Response();out.success=true;out.apaId=row.Id;out.yearlySchemeId=row.Proposal__r.Yearly_Scheme__c;
        out.participationStatus=row.PI_Role__c=='Team Lead PI'?'Accepted':CollaborativeTeamParticipation.state(row);
        out.required=CollaborativeRoles.isMember(row.PI_Role__c) && (out.participationStatus!='Accepted' || row.Team_Eligibility_Confirmed_At__c==null);
        out.interestRequired=out.required && row.Team_Interest_Confirmed_At__c==null;
        return out;
    }
    @HttpGet global static Response load() {
        try {
            Request req=new Request();req.proposalId=RestContext.request.params.get('proposalId');req.actorContactId=RestContext.request.params.get('actorContactId');
            return status(actor(req,false));
        } catch(Exception error) {return failure(error);}
    }
    @HttpPost global static Response save() {
        Savepoint checkpoint=Database.setSavepoint();
        try {
            Request req=(Request)JSON.deserialize(RestContext.request.requestBody.toString(),Request.class);
            Applicant_Proposal_Association__c row=actor(req,true);
            if(!CollaborativeRoles.isMember(row.PI_Role__c)) throw new EligibilityException('This check is for Team PIs only.');
            if(row.Proposal__r.Proposal_Status__c!='Draft') throw new EligibilityException('Participation can only be changed while the proposal is a draft.');
            String current=CollaborativeTeamParticipation.state(row);
            if(current=='Not Interested') throw new EligibilityException('You declined this invitation. Contact the Team Lead PI.');
            if(current=='Accepted' && row.Team_Eligibility_Confirmed_At__c!=null) return status(row);
            if(req.action=='decline') {
                row.Team_Participation_Status__c='Not Interested';
                update new Applicant_Proposal_Association__c(Id=row.Id,Team_Participation_Status__c='Not Interested',Team_Participation_Responded_At__c=System.now());
                return status(row);
            }
            if(req.action=='interest') {
                if(row.Team_Interest_Confirmed_At__c==null) {
                    row.Team_Interest_Confirmed_At__c=System.now();
                    update new Applicant_Proposal_Association__c(Id=row.Id,Team_Interest_Confirmed_At__c=row.Team_Interest_Confirmed_At__c);
                }
                return status(row);
            }
            if(req.action!=null && req.action!='assess') throw new EligibilityException('Unsupported participation action.');
            if(row.Team_Interest_Confirmed_At__c==null) throw new EligibilityException('Confirm that you are interested before submitting eligibility.');
            CollaborativeEligibilityValidator.Assessment assessment=CollaborativeEligibilityValidator.assessForRole(row.Proposal__r.Yearly_Scheme__c,req.answers,row.PI_Role__c);
            for(Eligibility_Response__c answer:assessment.responses) answer.Applicant_Proposal_Association__c=row.Id;
            if(!assessment.responses.isEmpty()) insert assessment.responses;
            row.Team_Participation_Status__c=assessment.eligible?'Accepted':'Not Eligible';
            row.Team_Eligibility_Confirmed_At__c=assessment.eligible?System.now():null;
            update new Applicant_Proposal_Association__c(Id=row.Id,Team_Participation_Status__c=row.Team_Participation_Status__c,Team_Eligibility_Checked_At__c=System.now(),Team_Participation_Responded_At__c=System.now(),Team_Eligibility_Confirmed_At__c=row.Team_Eligibility_Confirmed_At__c);
            Response out=status(row);out.eligible=assessment.eligible;out.issues=assessment.issues;return out;
        } catch(Exception error) {Database.rollback(checkpoint);return failure(error);}
    }
    private static Response failure(Exception error) {
        RestContext.response.statusCode=400;Response out=new Response();out.message=error.getMessage();return out;
    }
}