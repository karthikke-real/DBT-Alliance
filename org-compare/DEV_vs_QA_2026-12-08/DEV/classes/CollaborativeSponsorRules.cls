public without sharing class CollaborativeSponsorRules {
    public static final Set<String> SCHEMES = new Set<String>{'Multi_institutional_Collaborative_Grants_MCG','Catalytic_Collaborative_Grants_CCG','Career_Development_Grants_CDG'};
    private static Boolean refreshing = false;
    public class State {
        public Boolean complete = false;
        public Id leadId;
        public List<String> issues = new List<String>();
    }
    public static Map<Id,State> evaluate(Set<Id> proposalIds) {
        Map<Id,State> states = new Map<Id,State>();
        if (proposalIds.isEmpty()) return states;
        Map<Id,Boolean> mcg = new Map<Id,Boolean>();
        for (Proposal__c p : [SELECT Id, RecordType.DeveloperName FROM Proposal__c WHERE Id IN :proposalIds AND RecordType.DeveloperName IN :SCHEMES]) {
            states.put(p.Id,new State()); mcg.put(p.Id,p.RecordType.DeveloperName == 'Multi_institutional_Collaborative_Grants_MCG');
        }
        if (states.isEmpty()) return states;
        Set<Id> ids = states.keySet();
        Map<Id,List<Applicant_Proposal_Association__c>> teams = new Map<Id,List<Applicant_Proposal_Association__c>>();
        Map<Id,Set<Id>> institutions = new Map<Id,Set<Id>>();
        for (Id id : ids) { teams.put(id,new List<Applicant_Proposal_Association__c>()); institutions.put(id,new Set<Id>()); }
        for (Applicant_Proposal_Association__c pi : [SELECT Id, Proposal__c, Contact__c, Contact__r.AccountId, PI_Role__c FROM Applicant_Proposal_Association__c WHERE Proposal__c IN :ids AND Type__c = 'Applicant']) {
            teams.get(pi.Proposal__c).add(pi);
            State state = states.get(pi.Proposal__c);
            if (pi.Contact__c == null || pi.Contact__r.AccountId == null) state.issues.add('Every PI must have an institution.');
            else institutions.get(pi.Proposal__c).add(pi.Contact__r.AccountId);
            if (pi.PI_Role__c == 'Team Lead PI') {
                if (state.leadId != null) state.issues.add('Resolve duplicate Team Lead PIs.');
                state.leadId = pi.Id;
            }
        }
        Map<Id,Map<Id,List<Proposal_Participant_Association__c>>> sponsors = new Map<Id,Map<Id,List<Proposal_Participant_Association__c>>>();
        for (Id id : ids) sponsors.put(id,new Map<Id,List<Proposal_Participant_Association__c>>());
        for (Proposal_Participant_Association__c row : [SELECT Id, Proposal__c, Participant__c, Participant__r.AccountId, Document_Uploaded_for_Full__c, Document_URL_for_Full__c, Document_Status_for_Full__c FROM Proposal_Participant_Association__c WHERE Proposal__c IN :ids AND Roles__c = 'Sponsor']) {
            Id institution = row.Participant__c == null ? null : row.Participant__r.AccountId;
            if (!institutions.get(row.Proposal__c).contains(institution)) states.get(row.Proposal__c).issues.add('A sponsor institution is not in the Research Team.');
            if (!sponsors.get(row.Proposal__c).containsKey(institution)) sponsors.get(row.Proposal__c).put(institution,new List<Proposal_Participant_Association__c>());
            sponsors.get(row.Proposal__c).get(institution).add(row);
        }
        Map<Id,List<Additional_Partcipant__c>> alternates = new Map<Id,List<Additional_Partcipant__c>>();
        for (Additional_Partcipant__c alt : [SELECT Applicant_Proposal_Association__c, Contact__c, Contact__r.AccountId, Contact__r.Email, Has_Three_Years_Experience__c FROM Additional_Partcipant__c WHERE Proposal__c IN :ids AND Roles__c = 'Alternate PI']) {
            Id piId = alt.Applicant_Proposal_Association__c;
            if (!alternates.containsKey(piId)) alternates.put(piId,new List<Additional_Partcipant__c>());
            alternates.get(piId).add(alt);
        }
        for (Id id : ids) {
            State state = states.get(id);
            if (teams.get(id).isEmpty() || state.leadId == null) state.issues.add('Configure the Research Team and Team Lead PI.');
            for (Id institution : institutions.get(id)) {
                List<Proposal_Participant_Association__c> rows = sponsors.get(id).get(institution);
                if (rows == null || rows.size() != 1) state.issues.add('Every PI institution needs exactly one sponsor.');
                else if (rows[0].Document_Uploaded_for_Full__c != true || String.isBlank(rows[0].Document_URL_for_Full__c) || !new Set<String>{'Submitted','ReSubmitted'}.contains(rows[0].Document_Status_for_Full__c)) state.issues.add('All sponsors must upload their Full-stage host endorsement documents.');
            }
            // A PI needs an Alternate only when no other PI on the team is from the same institution.
            Map<Id,Integer> pisPerInstitution = new Map<Id,Integer>();
            for (Applicant_Proposal_Association__c pi : teams.get(id)) {
                Id institution = pi.Contact__r == null ? null : pi.Contact__r.AccountId;
                if (institution != null) pisPerInstitution.put(institution, (pisPerInstitution.containsKey(institution) ? pisPerInstitution.get(institution) : 0) + 1);
            }
            if (mcg.get(id)) for (Applicant_Proposal_Association__c pi : teams.get(id)) {
                Id piInstitution = pi.Contact__r == null ? null : pi.Contact__r.AccountId;
                if (piInstitution != null && pisPerInstitution.get(piInstitution) > 1) continue;
                List<Additional_Partcipant__c> rows = alternates.get(pi.Id);
                if (rows == null || rows.size() != 1 || rows[0].Contact__c == null || rows[0].Contact__c == pi.Contact__c || rows[0].Contact__r.AccountId != pi.Contact__r.AccountId || rows[0].Has_Three_Years_Experience__c != true || String.isBlank(rows[0].Contact__r.Email)) state.issues.add('Complete the Alternate assignment for every PI.');
            }
            state.complete = state.issues.isEmpty();
        }
        return states;
    }
    public static void refresh(Set<Id> proposalIds) {
        if (refreshing || proposalIds.isEmpty()) return;
        refreshing = true;
        try {
            Map<Id,State> states = evaluate(proposalIds);
            Set<Id> leads = new Set<Id>();
            Map<Id,Boolean> completed = new Map<Id,Boolean>();
            for (State state : states.values()) if (state.leadId != null) { leads.add(state.leadId); completed.put(state.leadId,state.complete); }
            List<Scheme_Section__c> changes = new List<Scheme_Section__c>();
            for (Scheme_Section__c section : [SELECT Id, Applicant_Proposal_Association__c, Section_Name__c, Data_Filled_Successfully__c FROM Scheme_Section__c WHERE Applicant_Proposal_Association__c IN :leads AND Application_Stages__c = 'Full']) {
                String name = section.Section_Name__c == null ? '' : section.Section_Name__c.replaceAll('[^a-zA-Z0-9]','').toLowerCase();
                if ((name == 'otherroles' || name == 'additionalrole') && section.Data_Filled_Successfully__c != completed.get(section.Applicant_Proposal_Association__c)) changes.add(new Scheme_Section__c(Id=section.Id,Data_Filled_Successfully__c=completed.get(section.Applicant_Proposal_Association__c)));
            }
            if (!changes.isEmpty()) update changes;
        } finally { refreshing = false; }
    }
}