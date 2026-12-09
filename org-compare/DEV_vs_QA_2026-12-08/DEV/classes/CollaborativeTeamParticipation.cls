public class CollaborativeTeamParticipation {
    public static Set<Id> pendingProposals(Set<Id> proposalIds) {
        Set<Id> blocked=new Set<Id>();
        if(proposalIds==null || proposalIds.isEmpty()) return blocked;
        for(Applicant_Proposal_Association__c row:[SELECT Proposal__c,Team_Participation_Status__c,Team_Eligibility_Confirmed_At__c,Email_Sent__c FROM Applicant_Proposal_Association__c WHERE Proposal__c IN :proposalIds AND Proposal__r.RecordType.DeveloperName IN :MCGTeamPIInvitationHandler.SUPPORTED_RECORD_TYPES AND Type__c='Applicant' AND PI_Role__c IN :CollaborativeRoles.MEMBER_ROLES]) {
            if(state(row)!='Accepted' || row.Team_Eligibility_Confirmed_At__c==null) blocked.add(row.Proposal__c);
        }
        return blocked;
    }
    public static String state(Applicant_Proposal_Association__c row) {
        if (!String.isBlank(row.Team_Participation_Status__c)) return row.Team_Participation_Status__c;
        if (row.Team_Eligibility_Confirmed_At__c != null) return 'Accepted';
        return row.Email_Sent__c == true ? 'Notified' : 'Not Invited';
    }
    public static Boolean canInvite(Applicant_Proposal_Association__c row) {
        return new Set<String>{'Not Invited','Notified'}.contains(state(row));
    }
    public static String digest(String token, Applicant_Proposal_Association__c row) {
        String email = row.Contact__r.Email == null ? '' : row.Contact__r.Email.trim().toLowerCase();
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(token + ':' + row.Id + ':' + row.Proposal__c + ':' + row.Contact__c + ':' + email)));
    }
}