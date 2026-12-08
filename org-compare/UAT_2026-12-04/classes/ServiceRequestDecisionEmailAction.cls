// Sends the Accepted / Rejected decision email (via SES) to the applicant of a Service Request.
// Called from the AfterCreate:ServiceRequest flow; the SES callout runs in a queueable.
public without sharing class ServiceRequestDecisionEmailAction {

    public static final String TEMPLATE_DEVELOPER_NAME = 'Service_Request_Decision';

    public class Request {
        @InvocableVariable(required=true)
        public Id serviceRequestId;
    }

    @InvocableMethod(
        label='Send Service Request Decision Email'
        description='Sends the Accepted / Rejected email to the applicant of the Service Request through AWS SES.'
    )
    public static void sendDecision(List<Request> requests) {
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
            System.enqueueJob(new DecisionQueueable(serviceRequestIds));
        }
    }

    public without sharing class DecisionQueueable implements Queueable, Database.AllowsCallouts {

        private List<Id> serviceRequestIds;

        public DecisionQueueable(List<Id> serviceRequestIds) {
            this.serviceRequestIds = serviceRequestIds;
        }

        public void execute(QueueableContext context) {
            for (Service_Request__c sr : [
                SELECT Id, Name, Request_Type__c, Status__c, LastModifiedDate, Rejection_Reason__c, Need_Clarification__c,
                       Applicant__r.Salutation, Applicant__r.Title__c, Applicant__r.FirstName,
                       Applicant__r.LastName, Applicant__r.Email,
                       Active_Grant__r.Proposal_Id__c
                FROM Service_Request__c
                WHERE Id IN :serviceRequestIds
            ]) {
                String decision;
                String decisionMessage;
                String reasonRowHtml = '';
                if (sr.Status__c == 'Accept') {
                    decision = 'Accepted';
                    decisionMessage = 'Your Service Request has been accepted. '
                        + 'Please log in to the portal to view further details.';
                } else if (sr.Status__c == 'Reject') {
                    decision = 'Rejected';
                    decisionMessage = 'Thank you for submitting your Service Request. After careful review, '
                        + 'we regret to inform you that we are unable to approve it at this time. '
                        + 'Please log in to the portal to view further details, or contact us if you have any questions.';
                    reasonRowHtml = buildReasonRow('Reason', sr.Rejection_Reason__c);
                } else if (sr.Status__c == 'Return') {
                    decision = 'Returned for Clarification';
                    decisionMessage = 'Your Service Request has been returned because we need some clarification '
                        + 'before we can proceed. Please log in to the portal, review the details below and resubmit '
                        + 'your request with the clarification.';
                    reasonRowHtml = buildReasonRow('Clarification Needed', sr.Need_Clarification__c);
                } else {
                    continue;
                }

                String toEmail = sr.Applicant__r.Email;
                if (String.isBlank(toEmail)) {
                    System.debug('Service request decision email skipped (no applicant email): ' + sr.Id);
                    continue;
                }

                Map<String, String> mergeValues = new Map<String, String>{
                    'Applicant_Name'     => ServiceRequestAcknowledgementAction.buildApplicantName(sr.Applicant__r),
                    'Service_Request_Id' => sr.Name,
                    'Request_Type'       => sr.Request_Type__c,
                    'ProposalId'         => sr.Active_Grant__r.Proposal_Id__c,
                    'Decision'           => decision,
                    'Decision_Message'   => decisionMessage,
                    'Reason_HTML'        => reasonRowHtml,
                    'Decision_Date'      => sr.LastModifiedDate.format('dd MMM yyyy')
                };

                try {
                    HttpResponse response = SESService.sendEmail(toEmail, TEMPLATE_DEVELOPER_NAME, mergeValues);
                    if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                        System.debug('Service request decision email was not accepted for ' + sr.Id + ': ' +
                            (response == null ? 'null response' : response.getStatusCode() + ' ' + response.getBody()));
                    }
                } catch (Exception ex) {
                    System.debug('Service request decision email failed for ' + sr.Id +
                        ' | Line: ' + ex.getLineNumber() + ' | ' + ex.getMessage());
                }
            }
        }

        // Extra table row for the rejection reason / clarification needed; _HTML keys are not escaped by SESService, so escape here.
        private String buildReasonRow(String label, String reason) {
            if (String.isBlank(reason)) {
                return '';
            }
            return '<tr>'
                + '<td style="padding:12px 16px;color:#666666;font-weight:bold;border-bottom:1px solid #e5e5e5;">' + label.escapeHtml4() + '</td>'
                + '<td style="padding:12px 16px;color:#333333;border-bottom:1px solid #e5e5e5;">'
                + reason.escapeHtml4().replace('\n', '<br/>') + '</td>'
                + '</tr>';
        }
    }
}