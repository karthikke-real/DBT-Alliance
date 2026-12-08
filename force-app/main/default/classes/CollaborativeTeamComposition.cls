public without sharing class CollaborativeTeamComposition {
    private static final Set<String> SCHEMES = new Set<String>{'Catalytic_Collaborative_Grants_CCG','Multi_institutional_Collaborative_Grants_MCG','Career_Development_Grants_CDG'};
    private class Rules {
        Integer minimum; Integer maximum; Integer minInstitutions; Integer maxInstitutions; Integer perInstitution; Boolean india; String error;
    }
    private static Integer limitValue(Decimal value, Integer fallback) {
        if(value == null) return fallback;
        if(value < 1 || value != value.setScale(0) || value > 2147483647) throw new CompositionException('Team composition limits must be positive whole numbers.');
        return value.intValue();
    }
    private class CompositionException extends Exception {}
    private static Rules settings(Proposal__c proposal) {
        Rules result = new Rules();
        try {
            Boolean mcg = proposal.RecordType.DeveloperName == 'Multi_institutional_Collaborative_Grants_MCG';
            Yearly_Schemes__c year = proposal.Yearly_Scheme__r;
            result.minimum = limitValue(year.Minimum_Team_Size__c, mcg ? 3 : 2);
            result.maximum = limitValue(year.Maximum_Team_Size__c, mcg ? 5 : 3);
            result.minInstitutions = limitValue(year.Minimum_Institutions__c, mcg ? 3 : null);
            result.maxInstitutions = limitValue(year.Maximum_Instituitions__c, null);
            result.perInstitution = limitValue(year.Maximum_PIs_Per_Instituition__c, mcg ? 2 : null);
            result.india = year.Lead_PI_Must_Be_In_India__c == true;
            if(result.minimum > result.maximum || (result.minInstitutions != null && result.minInstitutions > result.maximum) || (result.minInstitutions != null && result.maxInstitutions != null && result.minInstitutions > result.maxInstitutions) || (result.maxInstitutions != null && result.perInstitution != null && result.minimum > Decimal.valueOf(String.valueOf(result.maxInstitutions)) * result.perInstitution)) result.error = 'Team composition limits conflict. Ask the grants team to review the Yearly Scheme settings.';
        } catch(Exception failure) { result.error = 'Invalid Yearly Scheme team composition settings. ' + failure.getMessage(); }
        return result;
    }
    private static Map<Id,Proposal__c> proposals(Set<Id> ids, Boolean lockRecords) {
        String query = 'SELECT Id, RecordType.DeveloperName, Yearly_Scheme__c, Yearly_Scheme__r.Minimum_Team_Size__c, Yearly_Scheme__r.Maximum_Team_Size__c, Yearly_Scheme__r.Minimum_Institutions__c, Yearly_Scheme__r.Maximum_Instituitions__c, Yearly_Scheme__r.Maximum_PIs_Per_Instituition__c, Yearly_Scheme__r.Lead_PI_Must_Be_In_India__c FROM Proposal__c WHERE Id IN :ids';
        if(lockRecords) query += ' FOR UPDATE';
        return new Map<Id,Proposal__c>((List<Proposal__c>)Database.query(query));
    }
    private static Boolean pi(Applicant_Proposal_Association__c row) {
        return row.Type__c == 'Applicant' && CollaborativeRoles.isInvestigator(row.PI_Role__c);
    }
    private static String evaluate(Rules rule, List<Applicant_Proposal_Association__c> team, Map<Id,Contact> contacts, Boolean complete) {
        if(rule.error != null) return rule.error;
        if(team.size() > rule.maximum) return 'A team can contain no more than ' + rule.maximum + ' investigators, including the lead PI.';
        if(complete && team.size() < rule.minimum) return 'The team must contain at least ' + rule.minimum + ' investigators, including the lead PI.';
        Map<Id,Integer> institutions = new Map<Id,Integer>(); Integer leads = 0;
        for(Applicant_Proposal_Association__c member : team) {
            Contact person = contacts.get(member.Contact__c);
            if(person == null || person.AccountId == null) {
                if(complete) return 'Every investigator must have an institution in their Profile.';
                continue; // Incomplete profiles are permitted while assembling a draft team.
            }
            Integer count = institutions.containsKey(person.AccountId) ? institutions.get(person.AccountId) + 1 : 1;
            institutions.put(person.AccountId,count);
            if(rule.perInstitution != null && count > rule.perInstitution) return 'No more than ' + rule.perInstitution + ' investigators may belong to the same institution.';
            if(member.PI_Role__c == 'Team Lead PI') {
                leads++;
                if(rule.india && (person.Account.BillingCountry == null || person.Account.BillingCountry.trim().toLowerCase() != 'india')) return 'The lead PI must be based in India.';
            }
        }
        if(rule.maxInstitutions != null && institutions.size() > rule.maxInstitutions) return 'The team may include no more than ' + rule.maxInstitutions + ' institutions.';
        if(complete && rule.minInstitutions != null && institutions.size() < rule.minInstitutions) return 'The team must include at least ' + rule.minInstitutions + ' institutions.';
        if(complete && leads != 1) return 'Exactly one lead PI must be assigned before submission.';
        return null;
    }
    public static void validateMembership(List<Applicant_Proposal_Association__c> incoming, Map<Id,Applicant_Proposal_Association__c> oldMap) {
        List<Applicant_Proposal_Association__c> changed = new List<Applicant_Proposal_Association__c>(); Set<Id> ids = new Set<Id>(); Set<Id> replaced = new Set<Id>();
        for(Applicant_Proposal_Association__c row : incoming) {
            Applicant_Proposal_Association__c old = oldMap == null ? null : oldMap.get(row.Id);
            if(old != null && old.Proposal__c == row.Proposal__c && old.Contact__c == row.Contact__c && old.Type__c == row.Type__c && old.PI_Role__c == row.PI_Role__c) continue;
            changed.add(row); if(row.Proposal__c != null) ids.add(row.Proposal__c);
            if(old != null && old.Proposal__c != null) ids.add(old.Proposal__c);
            if(row.Id != null) replaced.add(row.Id);
        }
        if(ids.isEmpty()) return;
        Map<Id,Proposal__c> parents = proposals(ids,true);
        Map<Id,List<Applicant_Proposal_Association__c>> teams = new Map<Id,List<Applicant_Proposal_Association__c>>();
        for(Proposal__c parent : parents.values()) if(parent.RecordType != null && SCHEMES.contains(parent.RecordType.DeveloperName) && parent.Yearly_Scheme__c != null) teams.put(parent.Id,new List<Applicant_Proposal_Association__c>());
        if(teams.isEmpty()) return;
        Set<Id> relevant = teams.keySet(); Set<Id> contacts = new Set<Id>();
        for(Applicant_Proposal_Association__c row : [SELECT Id,Proposal__c,Contact__c,Type__c,PI_Role__c FROM Applicant_Proposal_Association__c WHERE Proposal__c IN :relevant AND Type__c='Applicant' AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES]) if(!replaced.contains(row.Id)) { teams.get(row.Proposal__c).add(row); contacts.add(row.Contact__c); }
        for(Applicant_Proposal_Association__c row : changed) if(teams.containsKey(row.Proposal__c) && pi(row)) { teams.get(row.Proposal__c).add(row); contacts.add(row.Contact__c); }
        Map<Id,Contact> people = new Map<Id,Contact>([SELECT Id,AccountId,Account.BillingCountry FROM Contact WHERE Id IN :contacts]);
        Map<Id,String> issues = new Map<Id,String>();
        for(Id proposalId : relevant) issues.put(proposalId,evaluate(settings(parents.get(proposalId)),teams.get(proposalId),people,false));
        for(Applicant_Proposal_Association__c row : changed) {
            // Removing a PI or moving them away must remain possible to repair an invalid team.
            if(pi(row) && issues.get(row.Proposal__c) != null) row.addError(issues.get(row.Proposal__c));
        }
    }
    public static Map<Id,String> submissionIssues(Set<Id> ids) {
        Map<Id,String> issues = new Map<Id,String>(); Map<Id,Proposal__c> parents = proposals(ids,false);
        Map<Id,List<Applicant_Proposal_Association__c>> teams = new Map<Id,List<Applicant_Proposal_Association__c>>();
        for(Proposal__c parent : parents.values()) if(parent.RecordType != null && SCHEMES.contains(parent.RecordType.DeveloperName)) {
            if(parent.Yearly_Scheme__c == null) issues.put(parent.Id,'Select a Yearly Scheme before submitting.');
            else teams.put(parent.Id,new List<Applicant_Proposal_Association__c>());
        }
        Set<Id> relevant = teams.keySet(); Set<Id> contacts = new Set<Id>();
        if(relevant.isEmpty()) return issues;
        for(Applicant_Proposal_Association__c row : [SELECT Id,Proposal__c,Contact__c,Type__c,PI_Role__c FROM Applicant_Proposal_Association__c WHERE Proposal__c IN :relevant AND Type__c='Applicant' AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES]) { teams.get(row.Proposal__c).add(row); contacts.add(row.Contact__c); }
        Map<Id,Contact> people = new Map<Id,Contact>([SELECT Id,AccountId,Account.BillingCountry FROM Contact WHERE Id IN :contacts]);
        for(Id proposalId : relevant) { String issue = evaluate(settings(parents.get(proposalId)),teams.get(proposalId),people,true); if(issue != null) issues.put(proposalId,issue); }
        return issues;
    }
}