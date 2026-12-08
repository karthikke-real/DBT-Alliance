@IsTest
private class PaymentEmailNotifierTest {

    private class Sent {
        String to; String subject; String html;
    }

    private class SesMock implements HttpCalloutMock {
        List<Sent> sent = new List<Sent>();
        public HttpResponse respond(HttpRequest request) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(request.getBody());
            Map<String, Object> simple = (Map<String, Object>) ((Map<String, Object>) body.get('Content')).get('Simple');
            Sent email = new Sent();
            email.to = String.valueOf(((List<Object>) ((Map<String, Object>) body.get('Destination')).get('ToAddresses'))[0]);
            email.subject = String.valueOf(((Map<String, Object>) simple.get('Subject')).get('Data'));
            email.html = String.valueOf(((Map<String, Object>) ((Map<String, Object>) simple.get('Body')).get('Html')).get('Data'));
            sent.add(email);
            HttpResponse response = new HttpResponse();
            response.setStatusCode(200);
            response.setBody('{"MessageId":"mock-only"}');
            return response;
        }
    }

    private static void ensureTemplate(String developerName, String subject) {
        if ([SELECT count() FROM EmailTemplate WHERE DeveloperName = :developerName] == 0) {
            insert new EmailTemplate(
                Name = 'Payment test fixture ' + developerName, DeveloperName = developerName,
                FolderId = UserInfo.getUserId(), TemplateType = 'custom', IsActive = true, Subject = subject,
                HtmlValue = '<p>{{Recipient_Name}} | {{SchemeName}} | {{ProposalId}} | {{PaymentReference}} | {{Amount}} | {{InstallmentPeriod}} | {{PaymentDate}} | {{PaymentMode}} | {{UTRNumber}} | {{ProjectTitle}} | {{InstallmentName}}</p>',
                Body = 'Test'
            );
        }
    }

    private static void ensureTemplates() {
        ensureTemplate('Disbursement_Approval_Notification', 'Disbursement approved for your grant {{ProposalId}}');
        ensureTemplate('Fund_Disbursement_Notification', 'Funds disbursed for your grant {{ProposalId}}');
    }

    private static final String SCHEME_RECORD_TYPE = 'Early_Career_Fellowship_Basic_ECF';

    // A proposal with a coordinator, a Team Lead PI and one ordinary Team PI, plus an active yearly instalment.
    private static Yearly_Installments__c createGrant(Boolean oneContactForBoth) {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(SCHEME_RECORD_TYPE).getRecordTypeId(),
            Project_Title__c = 'Payment test grant'
        );
        insert proposal;
        Contact coordinator = new Contact(Title__c = 'Dr', FirstName = 'Cora', LastName = 'Coordinator', Email = 'coordinator@example.invalid');
        Contact lead = new Contact(Title__c = 'Prof.', FirstName = 'Leo', LastName = 'Lead', Email = 'lead@example.invalid');
        Contact other = new Contact(FirstName = 'Tim', LastName = 'Teammate', Email = 'teammate@example.invalid');
        insert new List<Contact>{coordinator, lead, other};
        List<Applicant_Proposal_Association__c> team = new List<Applicant_Proposal_Association__c>();
        if (oneContactForBoth) {
            team.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team Lead PI', Is_Coordinator__c = true, Notify_through_Email__c = false));
        } else {
            team.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = coordinator.Id, Type__c = 'Applicant',
                Is_Coordinator__c = true, Notify_through_Email__c = false));
            team.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team Lead PI', Notify_through_Email__c = false));
        }
        team.add(new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = other.Id, Type__c = 'Applicant',
            PI_Role__c = 'Team PI', Notify_through_Email__c = false));
        insert team;
        Yearly_Installments__c year = new Yearly_Installments__c(
            Proposal__c = proposal.Id, Year_Number__c = 1, Amount_Approved__c = 100000, Active_Status__c = true,
            Yearly_Installment_Start_Date__c = Date.newInstance(2026, 4, 1), Yearly_Installment_End_Date__c = Date.newInstance(2027, 3, 31)
        );
        insert year;
        return year;
    }

    private static Payments__c newPayment(Id yearId, String status, String approval) {
        return new Payments__c(Yearly_Installment__c = yearId, Amount__c = 125000, Status__c = status, Approval_Status__c = approval,
            Payment_Date__c = Datetime.newInstanceGmt(2026, 11, 20, 6, 0, 0), Payment_Mode__c = 'NEFT/RTGS', UTR_Number__c = 'UTR-TEST-1');
    }

    private static SesMock startMock() {
        SesMock mock = new SesMock();
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }

    private static Set<String> recipients(SesMock mock) {
        Set<String> result = new Set<String>();
        for (Sent email : mock.sent) {
            result.add(email.to);
        }
        return result;
    }

    @IsTest static void financeManagerApprovalEmailsTheCoordinatorAndTheTeamLeadPI() {
        ensureTemplates();
        Payments__c payment = newPayment(createGrant(false).Id, 'Pending', 'Reviewed by Financial Officer');
        insert payment;
        SesMock mock = startMock();
        Test.startTest();
        update new Payments__c(Id = payment.Id, Approval_Status__c = 'Reviewed by Finance Manager');
        Test.stopTest();

        System.assertEquals(2, mock.sent.size());
        System.assertEquals(new Set<String>{'coordinator@example.invalid', 'lead@example.invalid'}, recipients(mock),
            'The ordinary Team PI is not emailed.');
        String schemeName = [SELECT RecordType.Name FROM Proposal__c LIMIT 1].RecordType.Name;
        for (Sent email : mock.sent) {
            System.assert(email.subject.startsWith('Disbursement approved'), email.subject);
            System.assert(email.html.contains(schemeName), 'The scheme name follows the proposal.');
            // Digit grouping follows the user's locale, so compare with the same formatter.
            System.assert(email.html.contains(PaymentEmailNotifier.formatAmount(125000)), 'The amount is in the email.');
            System.assert(email.html.contains('01 April 2026 to 31 March 2027'), email.html);
            System.assert(!email.html.contains('{{'), 'No placeholder may be left unmerged.');
        }
    }

    @IsTest static void amountsAlwaysShowTwoDecimals() {
        System.assert(PaymentEmailNotifier.formatAmount(125000).startsWith('INR '));
        System.assert(PaymentEmailNotifier.formatAmount(125000).endsWith('.00'), PaymentEmailNotifier.formatAmount(125000));
        System.assert(PaymentEmailNotifier.formatAmount(125000.5).endsWith('.50'), PaymentEmailNotifier.formatAmount(125000.5));
        System.assert(PaymentEmailNotifier.formatAmount(125000.25).endsWith('.25'), PaymentEmailNotifier.formatAmount(125000.25));
        System.assertEquals('-', PaymentEmailNotifier.formatAmount(null));
    }

    @IsTest static void aSuccessfulPaymentSendsTheFundDisbursementEmail() {
        ensureTemplates();
        Payments__c payment = newPayment(createGrant(true).Id, 'Pending', null);
        insert payment;
        SesMock mock = startMock();
        Test.startTest();
        update new Payments__c(Id = payment.Id, Status__c = 'Success');
        Test.stopTest();

        System.assertEquals(1, mock.sent.size(), 'One person who is both coordinator and Team Lead PI gets one email.');
        System.assert(mock.sent[0].subject.startsWith('Funds disbursed'), mock.sent[0].subject);
        System.assert(mock.sent[0].html.contains('Prof. Leo Lead'), 'Salutation, First name, Last name.');
        System.assert(mock.sent[0].html.contains('UTR-TEST-1'));
        System.assert(mock.sent[0].html.contains('20 November 2026'));
    }

    @IsTest static void aPaymentCreatedAsSuccessAlsoSendsIt() {
        ensureTemplates();
        Id yearId = createGrant(true).Id;
        SesMock mock = startMock();
        Test.startTest();
        insert newPayment(yearId, 'Success', null);
        Test.stopTest();
        System.assertEquals(1, mock.sent.size());
        System.assert(mock.sent[0].subject.startsWith('Funds disbursed'));
    }

    @IsTest static void otherValuesSendNothing() {
        ensureTemplates();
        Payments__c payment = newPayment(createGrant(false).Id, 'Pending', 'Draft');
        insert payment;
        SesMock mock = startMock();
        Test.startTest();
        update new Payments__c(Id = payment.Id, Approval_Status__c = 'Reviewed by Financial Officer', Status__c = 'In Progress');
        Test.stopTest();
        System.assertEquals(0, mock.sent.size());
    }

    @IsTest static void savingAnAlreadyPaidPaymentAgainSendsNothing() {
        ensureTemplates();
        Id yearId = createGrant(true).Id;
        startMock();
        Payments__c payment = newPayment(yearId, 'Pending', null);
        insert payment;
        Test.startTest();
        update new Payments__c(Id = payment.Id, Status__c = 'Success');
        Test.stopTest();
        Integer jobsBefore = Limits.getQueueableJobs();
        update new Payments__c(Id = payment.Id, UTR_Number__c = 'UTR-CHANGED');
        System.assertEquals(jobsBefore, Limits.getQueueableJobs(), 'No new email job for an unchanged status.');
    }
}