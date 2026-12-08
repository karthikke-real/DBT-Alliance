/*
 * Sends the two Outcome Review emails through SES. Kept separate from EmailNotificationQueueable
 * so the Outcome Review work doesn't touch that very large class.
 *
 *   OUTCOME_REVIEW_APPLICANT : recordIds = Proposal__c Ids. 6-months-ahead notice to the applicant.
 *   OUTCOME_REVIEW_REVIEWER  : recordIds = Reviewer_Mapping__c Ids. Sent when Outcome_Review_Status__c
 *                              on the mapping becomes 'Initiate'.
 *
 * SES template developer names are the two constants below - they must exist in SES.
 */
public without sharing class OutcomeReviewEmailQueueable implements Queueable, Database.AllowsCallouts {

    public static final String JOB_APPLICANT = 'OUTCOME_REVIEW_APPLICANT';
    public static final String JOB_REVIEWER = 'OUTCOME_REVIEW_REVIEWER';

    public static final String TEMPLATE_APPLICANT = 'Outcome_Review_Applicant_Notice';
    public static final String TEMPLATE_REVIEWER = 'Outcome_Review_Reviewer_Invitation';

    private String jobType;
    private List<Id> recordIds;

    public OutcomeReviewEmailQueueable(String jobType, List<Id> recordIds) {
        this.jobType = jobType;
        this.recordIds = recordIds;
    }

    public void execute(QueueableContext context) {
        if (recordIds == null || recordIds.isEmpty()) {
            return;
        }
        if (jobType == JOB_APPLICANT) {
            sendApplicantNotices();
        } else if (jobType == JOB_REVIEWER) {
            sendReviewerInvitations();
        }
    }

    private void sendApplicantNotices() {
        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c, Project_Title__c, Outcome_Review_Date__c, Yearly_Scheme__r.Scheme__c
            FROM Proposal__c
            WHERE Id IN :recordIds
        ]);

        Set<Id> seenProposals = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__r.Email, Contact__r.Title__c, Contact__r.Salutation,
                   Contact__r.FirstName, Contact__r.LastName
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposals.keySet()
            AND Contact__c != null
            AND Contact__r.Email != null
            ORDER BY CreatedDate ASC
        ]) {
            // One applicant (the first association) per proposal, same as the other applicant emails.
            if (!seenProposals.add(apa.Proposal__c)) {
                continue;
            }
            Proposal__c proposal = proposals.get(apa.Proposal__c);
            Contact con = apa.Contact__r;

            Map<String, String> mergeValues = new Map<String, String>{
                'ApplicantName' => buildName(con),
                'FirstName' => nz(con.FirstName),
                'LastName' => nz(con.LastName),
                'Email' => con.Email,
                'ProposalId' => nz(proposal.Proposal_Id__c),
                'ProjectTitle' => nz(proposal.Project_Title__c),
                'SchemeName' => proposal.Yearly_Scheme__r == null ? '' : nz(proposal.Yearly_Scheme__r.Scheme__c),
                'OutcomeReviewDate' => proposal.Outcome_Review_Date__c == null ? '' : String.valueOf(proposal.Outcome_Review_Date__c),
                'PortalURL' => portalUrl()
            };
            send(con.Email, TEMPLATE_APPLICANT, mergeValues, apa.Proposal__c);
        }
    }

    private void sendReviewerInvitations() {
        for (Reviewer_Mapping__c mapping : [
            SELECT Id, Proposal__c, Reviewer__c, Reviewer__r.Email_Address__c, Reviewer__r.Title__c,
                   Reviewer__r.First_Name__c, Reviewer__r.Last_Name__c,
                   Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c, Proposal__r.Outcome_Review_Date__c,
                   Scheme_Name__c
            FROM Reviewer_Mapping__c
            WHERE Id IN :recordIds
        ]) {
            if (mapping.Reviewer__r == null || String.isBlank(mapping.Reviewer__r.Email_Address__c)) {
                continue;
            }
            Map<String, String> mergeValues = new Map<String, String>{
                'Reviewer_FirstName' => nz(mapping.Reviewer__r.First_Name__c),
                'Reviewer_LastName' => nz(mapping.Reviewer__r.Last_Name__c),
                'Email' => mapping.Reviewer__r.Email_Address__c,
                'ProposalId' => nz(mapping.Proposal__r.Proposal_Id__c),
                'ProjectTitle' => nz(mapping.Proposal__r.Project_Title__c),
                'SchemeName' => nz(mapping.Scheme_Name__c),
                'OutcomeReviewDate' => mapping.Proposal__r.Outcome_Review_Date__c == null ? '' : String.valueOf(mapping.Proposal__r.Outcome_Review_Date__c),
                'ReviewerMappingId' => String.valueOf(mapping.Id),
                'ReviewerId' => String.valueOf(mapping.Reviewer__c),
                'ProposalIdRecord' => String.valueOf(mapping.Proposal__c),
                'PortalURL' => portalUrl()
            };
            send(mapping.Reviewer__r.Email_Address__c, TEMPLATE_REVIEWER, mergeValues, mapping.Id);
        }
    }

    // SESService.sendEmail throws when the Email Template record is missing, and that exception can't be
    // caught inside a queueable, so check first and skip the send instead of failing the job.
    private static Map<String, Boolean> templateExists = new Map<String, Boolean>();

    private static Boolean hasTemplate(String developerName) {
        if (!templateExists.containsKey(developerName)) {
            templateExists.put(developerName, ![SELECT Id FROM EmailTemplate WHERE DeveloperName = :developerName LIMIT 1].isEmpty());
        }
        return templateExists.get(developerName);
    }

    private static void send(String toEmail, String template, Map<String, String> mergeValues, Id recordId) {
        if (!hasTemplate(template)) {
            System.debug('Outcome review email skipped - Email Template "' + template + '" does not exist. Record: ' + recordId);
            return;
        }
        try {
            HttpResponse response = SESService.sendEmail(toEmail, template, mergeValues);
            if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                System.debug(
                    'Outcome review email failed. Record: ' + recordId + ', Template: ' + template +
                    ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                    ', Body: ' + (response == null ? '' : response.getBody())
                );
            }
        } catch (Exception ex) {
            System.debug('Outcome review email exception. Record: ' + recordId + ', Template: ' + template + ', Error: ' + ex.getMessage());
        }
    }

    // Portal login page, built the same way EmailNotificationQueueable builds it from URL_s__mdt.React_Site_Link.
    private static String portalUrl() {
        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String base = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c)) ? reactSiteLink.URL_Value__c : '';
        if (String.isNotBlank(base) && !base.endsWith('/')) {
            base += '/';
        }
        return base + 'login';
    }

    private static String buildName(Contact con) {
        List<String> parts = new List<String>();
        if (String.isNotBlank(con.Title__c)) {
            parts.add(con.Title__c);
        } else if (String.isNotBlank(con.Salutation)) {
            parts.add(con.Salutation);
        }
        if (String.isNotBlank(con.FirstName)) {
            parts.add(con.FirstName);
        }
        if (String.isNotBlank(con.LastName)) {
            parts.add(con.LastName);
        }
        return String.join(parts, ' ');
    }

    private static String nz(String value) {
        return value == null ? '' : value;
    }
}