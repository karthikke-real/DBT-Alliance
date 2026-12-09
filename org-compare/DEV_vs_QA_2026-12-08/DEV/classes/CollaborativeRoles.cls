// Investigator roles on Applicant_Proposal_Association__c.PI_Role__c for Collaborative Grants.
// MCG stores non-lead investigators as 'Team PI'; CCG and CDG store them as 'Co-Investigator'.
// Both mean the same thing everywhere (invitations, eligibility, team rules, sponsors, forms).
public inherited sharing class CollaborativeRoles {
    public static final String LEAD = 'Team Lead PI';
    public static final String TEAM_PI = 'Team PI';
    public static final String CO_INVESTIGATOR = 'Co-Investigator';
    public static final Set<String> MEMBER_ROLES = new Set<String>{TEAM_PI, CO_INVESTIGATOR};
    public static final Set<String> INVESTIGATOR_ROLES = new Set<String>{LEAD, TEAM_PI, CO_INVESTIGATOR};

    // A non-lead investigator (Team PI or Co-Investigator).
    public static Boolean isMember(String role) {
        return role != null && MEMBER_ROLES.contains(role);
    }

    // The lead or any non-lead investigator.
    public static Boolean isInvestigator(String role) {
        return role != null && INVESTIGATOR_ROLES.contains(role);
    }

    // Treats Co-Investigator as Team PI so role-specific settings (e.g. eligibility questions) apply to both.
    public static String normalize(String role) {
        return isMember(role) ? TEAM_PI : role;
    }
}