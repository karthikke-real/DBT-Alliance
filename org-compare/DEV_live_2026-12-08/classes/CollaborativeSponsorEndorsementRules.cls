// Shared routing and recipient authorization context. Only collaborative Sponsor PPAs.
public without sharing class CollaborativeSponsorEndorsementRules {
    public class Context {
        public Proposal_Participant_Association__c sponsor;
        public Boolean valid=false;
        public Boolean direct=false;
        public String applicantName;
        public Id leadInstitutionId;
        public String issue='The sponsor or current Research Team could not be verified.';
    }
    public static Map<Id,Context> contexts(Set<Id> ids) {
        Map<Id,Context> result=new Map<Id,Context>();Set<Id> proposals=new Set<Id>();
        for(Proposal_Participant_Association__c row:[SELECT Id,Proposal__c,Participant__c,Roles__c,Notify_through_Email__c,Re_Notify_Count__c,Invitation_Link__c,Document_Status_for_Full__c,Document_Uploaded_for_Full__c,Document_URL_for_Full__c,Participant__r.AccountId,Participant__r.Account.Name,Participant__r.Email,Participant__r.FirstName,Participant__r.LastName,Proposal__r.Proposal_Id__c,Proposal__r.Proposal_Status__c,Proposal__r.Application_Stages__c,Proposal__r.RecordType.DeveloperName FROM Proposal_Participant_Association__c WHERE Id IN :ids AND Roles__c='Sponsor']) {
            if(!CollaborativeSponsorRules.SCHEMES.contains(row.Proposal__r.RecordType.DeveloperName)||row.Proposal__r.Application_Stages__c!='Full')continue;
            Context context=new Context();context.sponsor=row;result.put(row.Id,context);proposals.add(row.Proposal__c);
        }
        Map<Id,List<Applicant_Proposal_Association__c>> leads=new Map<Id,List<Applicant_Proposal_Association__c>>();
        Map<Id,Set<Id>> institutions=new Map<Id,Set<Id>>();
        for(Id id:proposals){leads.put(id,new List<Applicant_Proposal_Association__c>());institutions.put(id,new Set<Id>());}
        if(!proposals.isEmpty())for(Applicant_Proposal_Association__c pi:[SELECT Proposal__c,PI_Role__c,Contact__r.AccountId,Contact__r.Name FROM Applicant_Proposal_Association__c WHERE Proposal__c IN :proposals AND Type__c='Applicant' AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES]) {
            if(pi.PI_Role__c=='Team Lead PI')leads.get(pi.Proposal__c).add(pi);
            if(pi.Contact__r.AccountId!=null)institutions.get(pi.Proposal__c).add(pi.Contact__r.AccountId);
        }
        for(Context context:result.values()) {
            Proposal_Participant_Association__c row=context.sponsor;List<Applicant_Proposal_Association__c> lead=leads.get(row.Proposal__c);
            Id account=row.Participant__r.AccountId;
            if(lead.size()!=1 || lead[0].Contact__r.AccountId==null || account==null || !institutions.get(row.Proposal__c).contains(account))continue;
            context.valid=true;context.direct=account!=lead[0].Contact__r.AccountId;context.applicantName=lead[0].Contact__r.Name;context.leadInstitutionId=lead[0].Contact__r.AccountId;context.issue=null;
        }
        return result;
    }
    public static String fingerprint(Context context) {
        Proposal_Participant_Association__c row=context.sponsor;
        String email=row.Participant__r.Email==null?'':row.Participant__r.Email.trim().toLowerCase();
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',Blob.valueOf(String.valueOf(row.Participant__c)+'|'+email+'|'+row.Participant__r.AccountId+'|'+context.leadInstitutionId)));
    }
    public static Set<Id> reopenedProposals(Set<Id> proposalIds) {
        Set<Id> reopened=new Set<Id>();
        for(Scheme_Section__c section:[SELECT Section_Name__c,Applicant_Proposal_Association__r.Proposal__c FROM Scheme_Section__c WHERE Applicant_Proposal_Association__r.Proposal__c IN :proposalIds AND Applicant_Proposal_Association__r.PI_Role__c='Team Lead PI' AND Application_Stages__c='Full' AND Reopen_Status__c='Reopen']) {
            String name=section.Section_Name__c==null?'':section.Section_Name__c.replaceAll('[^a-zA-Z0-9]','').toLowerCase();
            if(name=='otherroles'||name=='additionalrole')reopened.add(section.Applicant_Proposal_Association__r.Proposal__c);
        }
        return reopened;
    }
    public static Boolean reopened(Id proposalId) {return reopenedProposals(new Set<Id>{proposalId}).contains(proposalId);}
    public static Boolean submitted(Proposal_Participant_Association__c row) {
        return row.Document_Uploaded_for_Full__c==true && String.isNotBlank(row.Document_URL_for_Full__c) && new Set<String>{'Submitted','ReSubmitted'}.contains(row.Document_Status_for_Full__c);
    }
}