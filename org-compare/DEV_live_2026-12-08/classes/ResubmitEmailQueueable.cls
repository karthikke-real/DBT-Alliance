// Sends the single "documents to be re-submitted" email to the applicant (SES callout, hence a queueable).
// Queued by InterviewDocumentsController.notifyApplicant.
public class ResubmitEmailQueueable implements Queueable, Database.AllowsCallouts {

    public static final String TEMPLATE_DEVELOPER_NAME = 'Documents_Resubmit_Request';

    public class EmailData {
        public String toAddress;
        public Map<String, String> mergeValues;
    }

    private List<EmailData> emails;

    public ResubmitEmailQueueable(List<EmailData> emails) {
        this.emails = emails;
    }

    public void execute(QueueableContext context) {
        if (emails == null) {
            return;
        }
        for (EmailData data : emails) {
            if (data == null || String.isBlank(data.toAddress)) {
                continue;
            }
            try {
                HttpResponse response = SESService.sendEmail(data.toAddress, TEMPLATE_DEVELOPER_NAME, data.mergeValues);
                if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                    System.debug('Re-submit email was not accepted for ' + data.toAddress + ': ' +
                        (response == null ? 'null response' : response.getStatusCode() + ' ' + response.getBody()));
                }
            } catch (Exception ex) {
                System.debug('Re-submit email failed for ' + data.toAddress + ' | Line: ' + ex.getLineNumber() + ' | ' + ex.getMessage());
            }
        }
    }
}