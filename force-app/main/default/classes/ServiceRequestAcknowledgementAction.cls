// Sends the acknowledgement email (via SES) to the applicant when a Service Request is created.
// Called from the AfterCreate:ServiceRequest flow; the SES callout runs in a queueable.
public without sharing class ServiceRequestAcknowledgementAction {

    public static final String TEMPLATE_DEVELOPER_NAME = 'Service_Request_Acknowledgement';

    public class Request {
        @InvocableVariable(required=true)
        public Id serviceRequestId;
    }

    @InvocableMethod(
        label='Send Service Request Acknowledgement Email'
        description='Sends the acknowledgement email to the applicant of the Service Request through AWS SES.'
    )
    public static void sendAcknowledgement(List<Request> requests) {
        if (requests == null || requests.isEmpty()) {
            return;
        }

        List<Id> serviceRequestIds = new List<Id>();
        for (Request req : requests) {
            if (req != null && req.serviceRequestId != null) {
                serviceRequestIds.add(req.serviceRequestId);
            }
        }

        if (!serviceRequestIds.isEmpty()) {
            System.enqueueJob(new AcknowledgementQueueable(serviceRequestIds));
        }
    }

    public without sharing class AcknowledgementQueueable implements Queueable, Database.AllowsCallouts {

        private List<Id> serviceRequestIds;

        public AcknowledgementQueueable(List<Id> serviceRequestIds) {
            this.serviceRequestIds = serviceRequestIds;
        }

        public void execute(QueueableContext context) {
            for (Service_Request__c sr : [
                SELECT Id, Name, Request_Type__c, CreatedDate,
                       Applicant__r.Salutation, Applicant__r.Title__c, Applicant__r.FirstName,
                       Applicant__r.LastName, Applicant__r.Email,
                       Active_Grant__r.Proposal_Id__c
                FROM Service_Request__c
                WHERE Id IN :serviceRequestIds
            ]) {
                String toEmail = sr.Applicant__r.Email;
                if (String.isBlank(toEmail)) {
                    System.debug('Service request acknowledgement skipped (no applicant email): ' + sr.Id);
                    continue;
                }

                Map<String, String> mergeValues = new Map<String, String>{
                    'Applicant_Name'     => buildApplicantName(sr.Applicant__r),
                    'Service_Request_Id' => sr.Name,
                    'Request_Type'       => sr.Request_Type__c,
                    'ProposalId'         => sr.Active_Grant__r.Proposal_Id__c,
                    'Submitted_Date'     => sr.CreatedDate.format('dd MMM yyyy')
                };

                try {
                    HttpResponse response = SESService.sendEmail(toEmail, TEMPLATE_DEVELOPER_NAME, mergeValues);
                    if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                        System.debug('Service request acknowledgement was not accepted for ' + sr.Id + ': ' +
                            (response == null ? 'null response' : response.getStatusCode() + ' ' + response.getBody()));
                    }
                } catch (Exception ex) {
                    System.debug('Service request acknowledgement failed for ' + sr.Id +
                        ' | Line: ' + ex.getLineNumber() + ' | ' + ex.getMessage());
                }
            }
        }
    }

    // e.g. "Mr. Saurabh G"; shared with ServiceRequestDecisionEmailAction.
    public static String buildApplicantName(Contact con) {
        List<String> nameParts = new List<String>();
        String titleValue = String.isNotBlank(con.Salutation) ? con.Salutation : con.Title__c;
        if (String.isNotBlank(titleValue)) {
            nameParts.add(titleValue.endsWith('.') ? titleValue : titleValue + '.');
        }
        if (String.isNotBlank(con.FirstName)) {
            nameParts.add(con.FirstName);
        }
        if (String.isNotBlank(con.LastName)) {
            nameParts.add(con.LastName);
        }
        return String.join(nameParts, ' ');
    }
}