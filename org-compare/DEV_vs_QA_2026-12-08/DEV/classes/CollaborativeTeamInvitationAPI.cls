@RestResource(urlMapping='/collaborativeTeamInvitation')
global without sharing class CollaborativeTeamInvitationAPI {
    global class Request { public Id apaId; public String token; public String action; }
    global class Response {
        public Boolean success=false;
        public String message;
        public String participationStatus;
        public String proposalReference;
        public String email;
        public String scheme;
        public Id proposalId;
        public Id apaId;
        public Id contactId;
        public Id yearlySchemeId;
    }
    private class InvitationException extends Exception {}
    private static Applicant_Proposal_Association__c verified(Request req, Boolean locked) {
        if(req==null || req.apaId==null || String.isBlank(req.token) || !Pattern.matches('^[a-f0-9]{64}$',req.token)) throw new InvitationException('This invitation is invalid or expired. Ask the Team Lead PI for a new invitation.');
        List<Applicant_Proposal_Association__c> rows;
        String query='SELECT Id, Contact__c, Contact__r.Email, Proposal__c, Proposal__r.Proposal_Id__c, Proposal__r.Yearly_Scheme__c, Proposal__r.RecordType.DeveloperName, Proposal__r.Proposal_Status__c, Type__c, PI_Role__c, Team_Participation_Status__c, Team_Eligibility_Confirmed_At__c, Email_Sent__c, Team_Invitation_Token_Hash__c, Team_Invitation_Expires_At__c FROM Applicant_Proposal_Association__c WHERE Id=:recordId';
        Id recordId=req.apaId;
        rows=Database.query(query+(locked?' FOR UPDATE':''));
        if(rows.size()!=1) throw new InvitationException('This invitation is no longer available.');
        Applicant_Proposal_Association__c row=rows[0];
        if(!CollaborativeRoles.isMember(row.PI_Role__c) || row.Type__c!='Applicant' || row.Contact__c==null || !MCGTeamPIInvitationHandler.SUPPORTED_RECORD_TYPES.contains(row.Proposal__r.RecordType.DeveloperName) || row.Proposal__r.Proposal_Status__c!='Draft' || row.Team_Invitation_Expires_At__c==null || row.Team_Invitation_Expires_At__c<=System.now() || row.Team_Invitation_Token_Hash__c!=CollaborativeTeamParticipation.digest(req.token,row)) throw new InvitationException('This invitation is invalid, expired or no longer active. Ask the Team Lead PI to review the invitation.');
        return row;
    }
    private static Response response(Applicant_Proposal_Association__c row) {
        Response out=new Response();out.success=true;out.apaId=row.Id;out.proposalId=row.Proposal__c;out.contactId=row.Contact__c;out.yearlySchemeId=row.Proposal__r.Yearly_Scheme__c;out.proposalReference=row.Proposal__r.Proposal_Id__c;out.email=row.Contact__r.Email;
        out.participationStatus=CollaborativeTeamParticipation.state(row);
        String type=row.Proposal__r.RecordType.DeveloperName;
        out.scheme=type=='Multi_institutional_Collaborative_Grants_MCG'?'mcg':type=='Catalytic_Collaborative_Grants_CCG'?'ccg':'cdg';
        return out;
    }
    @HttpGet global static Response load() {
        try { Request req=new Request();req.apaId=RestContext.request.params.get('apaId');req.token=RestContext.request.params.get('token');return response(verified(req,false)); }
        catch(Exception error) {return failure(error);}
    }
    @HttpPost global static Response respond() {
        try {
            Request req=(Request)JSON.deserialize(RestContext.request.requestBody.toString(),Request.class);
            if(req.action!='decline') throw new InvitationException('Confirm that you are not interested to decline this invitation.');
            Applicant_Proposal_Association__c row=verified(req,true);
            String current=CollaborativeTeamParticipation.state(row);
            if(current=='Accepted') throw new InvitationException('You have already accepted. Contact the Team Lead PI to withdraw.');
            if(current!='Not Interested') {
                update new Applicant_Proposal_Association__c(Id=row.Id,Team_Participation_Status__c='Not Interested',Team_Participation_Responded_At__c=System.now());
                row.Team_Participation_Status__c='Not Interested';
            }
            return response(row);
        } catch(Exception error) {return failure(error);}
    }
    private static Response failure(Exception error) {RestContext.response.statusCode=400;Response out=new Response();out.message=error.getMessage();return out;}
}