@IsTest
private class CollaborativeSponsorDocumentNotifierTest {
    // Captures every SES request the queued email job sends.
    private class SesMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            requestBodies.add(req.getBody());
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{}');
            return res;
        }
    }

    private static List<String> requestBodies = new List<String>();

    private static Proposal__c createProposal(Id yearId, String recordType) {
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = yearId,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Proposal_Status__c = 'Draft',
            Application_Stages__c = 'Full'
        );
        insert proposal;
        return proposal;
    }

    private static Proposal_Participant_Association__c createSponsor(Id proposalId, Id contactId) {
        Proposal_Participant_Association__c sponsor = new Proposal_Participant_Association__c(
            Proposal__c = proposalId, Participant__c = contactId, Roles__c = 'Sponsor', Notify_through_Email__c = false
        );
        insert sponsor;
        return sponsor;
    }

    private static void submit(Proposal_Participant_Association__c sponsor, String url) {
        sponsor.Document_Status_for_Full__c = 'Submitted';
        sponsor.Document_Uploaded_for_Full__c = true;
        sponsor.Document_URL_for_Full__c = url;
        update sponsor;
    }

    @IsTest static void notifiesSameInstitutionTeamPIAndTeamLeadPI() {
        Account instA = new Account(Name = 'Notifier Inst A');
        Account instB = new Account(Name = 'Notifier Inst B');
        insert new List<Account>{ instA, instB };
        Contact lead = new Contact(LastName = 'NLead', FirstName = 'Team', Email = 'nlead@example.com', AccountId = instA.Id);
        Contact piSame = new Contact(LastName = 'NPiSame', FirstName = 'Same', Email = 'npisame@example.com', AccountId = instB.Id);
        Contact piOther = new Contact(LastName = 'NPiOther', FirstName = 'Other', Email = 'npiother@example.com', AccountId = instA.Id);
        Contact sponsorContact = new Contact(LastName = 'NSponsor', AccountId = instB.Id);
        insert new List<Contact>{ lead, piSame, piOther, sponsorContact };
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = createProposal(year.Id, 'Catalytic_Collaborative_Grants_CCG');
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = piSame.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI'),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = piOther.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI')
        };
        Proposal_Participant_Association__c sponsor = createSponsor(proposal.Id, sponsorContact.Id);

        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        submit(sponsor, 'https://example.invalid/endorsement.pdf');
        Test.stopTest();

        // One email per notified recipient (Team Lead PI + the same-institution Team PI), none for the other Team PI.
        System.assertEquals(2, requestBodies.size(), 'One SES email per recipient expected.');
        for (String body : requestBodies) {
            System.assert(body.contains('NSponsor'), 'Email must name the sponsor.');
            System.assert(!body.contains('{{'), 'No merge field may be left unreplaced.');
        }
        String allBodies = String.join(requestBodies, ' ');
        System.assert(allBodies.contains('nlead@example.com'));
        System.assert(allBodies.contains('npisame@example.com'));
        System.assert(!allBodies.contains('npiother@example.com'));

        List<Notification__c> notifications = [
            SELECT Contact__c, Title__c, Description__c, Expiry_Date__c
            FROM Notification__c
            WHERE Title__c = 'Sponsor Document Submitted'
        ];
        System.assertEquals(2, notifications.size());
        Set<Id> recipients = new Set<Id>();
        for (Notification__c n : notifications) {
            recipients.add(n.Contact__c);
            System.assertEquals(Date.today().addDays(30), n.Expiry_Date__c);
            System.assert(n.Description__c.contains('NSponsor'), n.Description__c);
        }
        System.assert(recipients.contains(lead.Id));
        System.assert(recipients.contains(piSame.Id));
        System.assert(!recipients.contains(piOther.Id));
    }

    @IsTest static void doesNotNotifyWithoutDocumentUrl() {
        Account inst = new Account(Name = 'Notifier Inst C');
        insert inst;
        Contact lead = new Contact(LastName = 'NLead2', AccountId = inst.Id);
        Contact sponsorContact = new Contact(LastName = 'NSponsor2', AccountId = inst.Id);
        insert new List<Contact>{ lead, sponsorContact };
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = createProposal(year.Id, 'Catalytic_Collaborative_Grants_CCG');
        insert new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI');
        Proposal_Participant_Association__c sponsor = createSponsor(proposal.Id, sponsorContact.Id);

        Test.setMock(HttpCalloutMock.class, new SesMock());
        Test.startTest();
        submit(sponsor, null);
        Test.stopTest();

        System.assertEquals(0, [SELECT count() FROM Notification__c WHERE Title__c = 'Sponsor Document Submitted']);
        System.assertEquals(0, requestBodies.size(), 'No email without a document URL.');
    }
}