// Sends the "sponsor document submitted" email to the Team PI(s) / Team Lead PI.
// Queued by CollaborativeSponsorDocumentNotifier (one email per recipient, same recipients as the
// in-app notification). SES callouts need a queueable; sent through SESService like the other
// collaborative emails (MCGTeamPIInvitationJob etc.).
public with sharing class CollabSponsorDocumentEmailJob implements Queueable, Database.AllowsCallouts {

    public static final String TEMPLATE_DEVELOPER_NAME = 'MCG_Sponsor_Document_Submitted';
    private static final Integer MAX_CALLOUTS_PER_JOB = 90;

    public class EmailData {
        public String toAddress;
        public Map<String, String> mergeValues;
    }

    private List<EmailData> emails;

    public CollabSponsorDocumentEmailJob(List<EmailData> emails) {
        this.emails = emails;
    }

    // Portal login link as ready-made markup for the {{PortalLink_HTML}} placeholder (empty when the
    // portal URL is not configured, so the email simply has no button).
    public static String buildPortalLinkHtml() {
        URL_s__mdt portal = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = portal == null || String.isBlank(portal.URL_Value__c) ? '' : portal.URL_Value__c.trim();
        if (String.isBlank(baseUrl) || !baseUrl.startsWith('https://')) {
            return '';
        }
        if (!baseUrl.endsWith('/')) {
            baseUrl += '/';
        }
        return '<p><a href="' + (baseUrl + 'login').escapeHtml4()
            + '" style="display:inline-block;background:#9f1c3d;color:#fff;padding:12px 20px;text-decoration:none;border-radius:6px">'
            + 'Open the portal</a></p>';
    }

    public void execute(QueueableContext context) {
        if (emails == null || emails.isEmpty()) {
            return;
        }
        List<EmailData> remaining = new List<EmailData>();
        Integer sent = 0;
        for (EmailData data : emails) {
            if (data == null || String.isBlank(data.toAddress)) {
                continue;
            }
            if (sent >= MAX_CALLOUTS_PER_JOB) {
                remaining.add(data);
                continue;
            }
            sent++;
            try {
                HttpResponse response = SESService.sendEmail(data.toAddress, TEMPLATE_DEVELOPER_NAME, data.mergeValues);
                if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                    System.debug('Sponsor document email was not accepted for ' + data.toAddress + ': ' +
                        (response == null ? 'null response' : String.valueOf(response.getStatusCode())));
                }
            } catch (Exception ex) {
                System.debug('Sponsor document email failed for ' + data.toAddress + ' | Line: ' + ex.getLineNumber() + ' | ' + ex.getMessage());
            }
        }
        if (!remaining.isEmpty() && !Test.isRunningTest()) {
            System.enqueueJob(new CollabSponsorDocumentEmailJob(remaining));
        }
    }
}