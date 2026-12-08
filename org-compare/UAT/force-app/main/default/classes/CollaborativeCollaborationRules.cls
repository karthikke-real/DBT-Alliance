public without sharing class CollaborativeCollaborationRules {
    public static final Set<String> SCHEMES = new Set<String>{'Multi_institutional_Collaborative_Grants_MCG','Catalytic_Collaborative_Grants_CCG','Career_Development_Grants_CDG'};
    public static final Set<String> DOCUMENT_STATUSES = new Set<String>{'Submitted/Uploaded','Submitted','ReSubmitted'};
    private static Boolean refreshing = false;
    public class State { public Boolean complete = true; public List<String> issues = new List<String>(); }
    public static Boolean validDocument(User_Documents__c doc) {
        return doc.Stages__c == 'Full' && DOCUMENT_STATUSES.contains(doc.Upload_Status__c) && String.isNotBlank(doc.Document_Link__c) && doc.Document_Link__c.startsWith('https://');
    }
    public static Map<Id,State> evaluate(Set<Id> proposalIds) {
        Map<Id,State> result = new Map<Id,State>();
        if (proposalIds.isEmpty()) return result;
        for (Proposal__c p : [SELECT Id,Scientific_Medical_Academic_colleagues__c FROM Proposal__c WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :SCHEMES]) {
            State state = new State(); result.put(p.Id,state);
            if (p.Scientific_Medical_Academic_colleagues__c == true) state.issues.add('Add at least one Collaborator or select No for Collaboration.');
        }
        if(result.isEmpty())return result;
        Set<Id> supported = result.keySet();
        Map<Id,Additional_Partcipant__c> members = new Map<Id,Additional_Partcipant__c>([SELECT Id,Proposal__c,First_Name__c,Last_Name__c,DocumentUploaded__c FROM Additional_Partcipant__c WHERE Proposal__c IN :supported AND Roles__c = 'Collaborator']);
        Set<Id> participantIds = members.keySet(); Set<Id> documented = new Set<Id>();
        for (User_Documents__c doc : [SELECT Additional_Partcipant__c,Stages__c,Upload_Status__c,Document_Link__c FROM User_Documents__c WHERE Additional_Partcipant__c IN :participantIds AND Stages__c = 'Full']) {
            if (validDocument(doc)) documented.add(doc.Additional_Partcipant__c);
        }
        Set<Id> hasMembers = new Set<Id>();
        for (Additional_Partcipant__c member : members.values()) {
            State state = result.get(member.Proposal__c); hasMembers.add(member.Proposal__c);
            if (member.DocumentUploaded__c != true || !documented.contains(member.Id)) state.issues.add('Collaborator '+String.valueOf(member.First_Name__c == null ? '' : member.First_Name__c)+' '+String.valueOf(member.Last_Name__c == null ? '' : member.Last_Name__c)+' must submit the collaborator form and Full-stage support document.');
        }
        for (Id id : result.keySet()) {
            State state = result.get(id);
            if (hasMembers.contains(id) && !state.issues.isEmpty() && state.issues[0].startsWith('Add at least')) state.issues.remove(0);
            state.complete = state.issues.isEmpty();
        }
        return result;
    }
    public static void refresh(Set<Id> proposalIds) {
        if (refreshing || proposalIds.isEmpty()) return;
        refreshing = true;
        try {
            Map<Id,State> states = evaluate(proposalIds); Set<Id> supported=states.keySet();
            List<Scheme_Section__c> updates = new List<Scheme_Section__c>();
            for (Scheme_Section__c section : [SELECT Id,Section_Name__c,Data_Filled_Successfully__c,Applicant_Proposal_Association__r.Proposal__c FROM Scheme_Section__c WHERE Applicant_Proposal_Association__r.Proposal__c IN :supported AND Application_Stages__c = 'Full']) {
                if (section.Section_Name__c != null && section.Section_Name__c.replaceAll('[^a-zA-Z0-9]','').toLowerCase() == 'collaboration') {
                    Boolean complete=states.get(section.Applicant_Proposal_Association__r.Proposal__c).complete;
                    if (section.Data_Filled_Successfully__c != complete) updates.add(new Scheme_Section__c(Id=section.Id,Data_Filled_Successfully__c=complete));
                }
            }
            if (!updates.isEmpty()) update updates;
        } finally { refreshing = false; }
    }
}