/*
 * Emails the applicant about a payment (Payments__c, one instalment payment each).
 *
 *   Disbursement approval - Approval_Status__c becomes 'Reviewed by Finance Manager'
 *                           template Disbursement_Approval_Notification
 *   Fund disbursement     - Status__c becomes 'Success'
 *                           template Fund_Disbursement_Notification
 *
 * Recipients: the proposal's Applicant_Proposal_Association__c rows where Is_Coordinator__c = true or
 * PI_Role__c = 'Team Lead PI' (one email per email address). The proposal is reached through
 * Payments__c.Yearly_Installment__c -> Proposal__c, and the scheme name is that proposal's scheme.
 *
 * Called from PaymentsEmailTrigger (after insert, after update): an email goes only when the value is
 * newly set, so saving the payment again does not send it twice.
 */
public without sharing class PaymentEmailNotifier {

    @TestVisible private static final String APPROVED_VALUE = 'Reviewed by Finance Manager';
    @TestVisible private static final String PAID_VALUE = 'Success';
    @TestVisible private static final String APPROVAL_TEMPLATE = 'Disbursement_Approval_Notification';
    @TestVisible private static final String DISBURSED_TEMPLATE = 'Fund_Disbursement_Notification';
    private static final String TIME_ZONE = 'Asia/Kolkata';
    // Up to two recipients per payment, one SES callout each: stays inside the callout and query limits.
    private static final Integer CHUNK_SIZE = 40;

    public class Notice {
        Id paymentId;
        String template;
        Notice(Id paymentId, String template) {
            this.paymentId = paymentId;
            this.template = template;
        }
    }

    public static void handle(List<Payments__c> newRecords, Map<Id, Payments__c> oldMap) {
        List<Notice> notices = new List<Notice>();
        for (Payments__c payment : newRecords) {
            Payments__c previous = oldMap == null ? null : oldMap.get(payment.Id);
            if (payment.Approval_Status__c == APPROVED_VALUE
                && (previous == null || previous.Approval_Status__c != APPROVED_VALUE)) {
                notices.add(new Notice(payment.Id, APPROVAL_TEMPLATE));
            }
            if (payment.Status__c == PAID_VALUE && (previous == null || previous.Status__c != PAID_VALUE)) {
                notices.add(new Notice(payment.Id, DISBURSED_TEMPLATE));
            }
        }
        if (!notices.isEmpty() && Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new Job(notices));
        }
    }

    public class Job implements Queueable, Database.AllowsCallouts {
        private List<Notice> pending;

        public Job(List<Notice> notices) {
            this.pending = notices;
        }

        public void execute(QueueableContext context) {
            List<Notice> thisRun = new List<Notice>();
            List<Notice> later = new List<Notice>();
            for (Notice notice : pending) {
                if (thisRun.size() < CHUNK_SIZE) {
                    thisRun.add(notice);
                } else {
                    later.add(notice);
                }
            }
            send(thisRun);
            if (!later.isEmpty()) {
                System.enqueueJob(new Job(later));
            }
        }
    }

    private static void send(List<Notice> notices) {
        Set<Id> paymentIds = new Set<Id>();
        for (Notice notice : notices) {
            paymentIds.add(notice.paymentId);
        }
        Map<Id, Payments__c> payments = new Map<Id, Payments__c>([
            SELECT Id, Name, Amount__c, Status__c, Approval_Status__c, Payment_Date__c, Payment_Mode__c, UTR_Number__c,
                   Yearly_Installment__r.Name, Yearly_Installment__r.Name__c,
                   Yearly_Installment__r.Yearly_Installment_Start_Date__c, Yearly_Installment__r.Yearly_Installment_End_Date__c,
                   Yearly_Installment__r.Proposal__c, Yearly_Installment__r.Proposal__r.Proposal_Id__c,
                   Yearly_Installment__r.Proposal__r.Project_Title__c,
                   Yearly_Installment__r.Proposal__r.RecordType.Name,
                   Yearly_Installment__r.Proposal__r.Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Payments__c
            WHERE Id IN :paymentIds
        ]);

        Set<Id> proposalIds = new Set<Id>();
        for (Payments__c payment : payments.values()) {
            if (payment.Yearly_Installment__r != null && payment.Yearly_Installment__r.Proposal__c != null) {
                proposalIds.add(payment.Yearly_Installment__r.Proposal__c);
            }
        }

        // Proposal -> recipient email -> contact (the coordinator and / or the Team Lead PI).
        Map<Id, Map<String, Contact>> recipients = new Map<Id, Map<String, Contact>>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__r.Title__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds AND (Is_Coordinator__c = true OR PI_Role__c = 'Team Lead PI') AND Contact__c != null
            ORDER BY CreatedDate
        ]) {
            if (String.isBlank(apa.Contact__r.Email)) {
                continue;
            }
            if (!recipients.containsKey(apa.Proposal__c)) {
                recipients.put(apa.Proposal__c, new Map<String, Contact>());
            }
            String key = apa.Contact__r.Email.trim().toLowerCase();
            if (!recipients.get(apa.Proposal__c).containsKey(key)) {
                recipients.get(apa.Proposal__c).put(key, apa.Contact__r);
            }
        }

        for (Notice notice : notices) {
            Payments__c payment = payments.get(notice.paymentId);
            if (payment == null || payment.Yearly_Installment__r == null) {
                continue;
            }
            // The value may have been changed back before this job ran.
            Boolean stillTrue = notice.template == APPROVAL_TEMPLATE
                ? payment.Approval_Status__c == APPROVED_VALUE
                : payment.Status__c == PAID_VALUE;
            Map<String, Contact> people = recipients.get(payment.Yearly_Installment__r.Proposal__c);
            if (!stillTrue || people == null) {
                System.debug('Payment email skipped for ' + payment.Id + ': status changed, or no coordinator / Team Lead PI with an email.');
                continue;
            }
            Map<String, String> values = paymentValues(payment);
            for (Contact person : people.values()) {
                try {
                    Map<String, String> personal = values.clone();
                    personal.put('Recipient_Name', fullName(person));
                    HttpResponse response = SESService.sendEmail(person.Email, notice.template, personal);
                    if (response == null || response.getStatusCode() < 200 || response.getStatusCode() >= 300) {
                        System.debug(LoggingLevel.ERROR, 'Payment email not accepted for ' + payment.Id + ': '
                            + (response == null ? 'no response' : String.valueOf(response.getStatusCode())));
                    }
                } catch (Exception ex) {
                    System.debug(LoggingLevel.ERROR, 'Payment email failed for ' + payment.Id + ': ' + ex.getMessage());
                }
            }
        }
    }

    // Salutation (Contact.Title__c) + First name + Last name.
    private static String fullName(Contact person) {
        String title = (String.isBlank(person.Title__c) || person.Title__c.startsWith('Other')) ? null : person.Title__c;
        List<String> parts = new List<String>();
        for (String part : new List<String>{title, person.FirstName, person.LastName}) {
            if (String.isNotBlank(part)) {
                parts.add(part);
            }
        }
        return String.join(parts, ' ');
    }

    private static Map<String, String> paymentValues(Payments__c payment) {
        Yearly_Installments__c year = payment.Yearly_Installment__r;
        Proposal__c proposal = year.Proposal__r;
        String scheme;
        if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
            scheme = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
        }
        if (String.isBlank(scheme) && proposal.RecordType != null) {
            scheme = proposal.RecordType.Name;
        }
        Date startDate = year.Yearly_Installment_Start_Date__c;
        Date endDate = year.Yearly_Installment_End_Date__c;
        String period = (startDate == null || endDate == null) ? '-' : formatDate(startDate) + ' to ' + formatDate(endDate);
        return new Map<String, String>{
            'ProposalId' => orDash(proposal.Proposal_Id__c),
            'SchemeName' => orDash(scheme),
            'ProjectTitle' => orDash(proposal.Project_Title__c),
            'PaymentReference' => orDash(payment.Name),
            'InstallmentName' => orDash(String.isBlank(year.Name__c) ? year.Name : year.Name__c),
            'InstallmentPeriod' => period,
            'Amount' => formatAmount(payment.Amount__c),
            'PaymentDate' => payment.Payment_Date__c == null ? '-' : payment.Payment_Date__c.format('dd MMMM yyyy', TIME_ZONE),
            'PaymentMode' => orDash(payment.Payment_Mode__c),
            'UTRNumber' => orDash(payment.UTR_Number__c)
        };
    }

    private static String formatDate(Date value) {
        return Datetime.newInstance(value, Time.newInstance(12, 0, 0, 0)).format('dd MMMM yyyy');
    }

    // "INR 125,000.00": Decimal.format() drops trailing zeros, so the two decimals are completed here.
    @TestVisible
    private static String formatAmount(Decimal amount) {
        if (amount == null) {
            return '-';
        }
        String text = amount.setScale(2).format();
        Integer point = text.lastIndexOf('.');
        if (point < 0) {
            text += '.00';
        } else if (text.length() - point == 2) {
            text += '0';
        }
        return 'INR ' + text;
    }

    private static String orDash(String value) {
        return String.isBlank(value) ? '-' : value;
    }
}