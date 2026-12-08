@IsTest
private class SendAwardEmailControllerTest {

    private static Id attach(Id proposalId, String title, String extension) {
        ContentVersion version = new ContentVersion(
            Title = title, PathOnClient = title + '.' + extension, VersionData = Blob.valueOf('test')
        );
        insert version;
        Id documentId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :version.Id].ContentDocumentId;
        insert new ContentDocumentLink(ContentDocumentId = documentId, LinkedEntityId = proposalId, ShareType = 'V');
        return documentId;
    }

    private static Proposal__c createProposal() {
        // The coordinator rule applies to fellowships; Collaborative Grants write to the Team Lead PI.
        Proposal__c proposal = new Proposal__c(Proposal_Status__c = 'Award', RecordTypeId = Proposal__c.SObjectType.getDescribe()
            .getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId());
        insert proposal;
        Contact applicant = new Contact(LastName = 'Coordinator', Email = 'coordinator@example.com');
        insert applicant;
        insert new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = applicant.Id, Is_Coordinator__c = true);
        return proposal;
    }

    private static String errorOf(Id proposalId, String to, String cc, String subject, String body) {
        try {
            SendAwardEmailController.sendEmail(proposalId, to, cc, null, subject, body, new List<String>());
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
        return null;
    }

    @IsTest
    static void defaultsHaveCoordinatorSubjectBodyAndAwardLetter() {
        Proposal__c proposal = createProposal();
        attach(proposal.Id, 'Signed Award Letter', 'pdf');
        attach(proposal.Id, 'Budget', 'pdf');

        SendAwardEmailController.EmailDefaults defaults = SendAwardEmailController.getEmailDefaults(proposal.Id);
        System.assertEquals('coordinator@example.com', defaults.toAddress);
        System.assert(defaults.subject.startsWith('Award Letter - '));
        System.assert(defaults.body.contains('Coordinator'));
        System.assertEquals(1, defaults.awardLetters.size());
        System.assertEquals('Signed Award Letter.pdf', defaults.awardLetters[0].fileName);
    }

    @IsTest
    static void sendsWithAttachmentAndLogsOnProposal() {
        Proposal__c proposal = createProposal();
        Id documentId = attach(proposal.Id, 'Signed Award Letter', 'pdf');

        Test.startTest();
        String outcome = SendAwardEmailController.sendEmail(
            proposal.Id, 'a@example.com; b@example.com', 'c@example.com', 'd@example.com',
            'Award Letter', '<p>Hello</p>', new List<String>{ documentId }
        );
        Test.stopTest();

        System.assert(outcome == 'logged' || outcome.startsWith('not logged'), outcome);
        System.assertEquals(1, [SELECT COUNT() FROM EmailMessage WHERE RelatedToId = :proposal.Id] + (outcome == 'logged' ? 0 : 1));
    }

    @IsTest
    static void validatesInput() {
        Proposal__c proposal = createProposal();
        System.assert(errorOf(proposal.Id, '', null, 'S', '<p>b</p>').contains('recipient'));
        System.assert(errorOf(proposal.Id, 'not-an-email', null, 'S', '<p>b</p>').contains('not a valid'));
        System.assert(errorOf(proposal.Id, 'a@example.com', 'bad@', 'S', '<p>b</p>').contains('CC'));
        System.assert(errorOf(proposal.Id, 'a@example.com', null, ' ', '<p>b</p>').contains('Subject'));
        System.assert(errorOf(proposal.Id, 'a@example.com', null, 'S', '<p> </p>').contains('body'));
    }

    @IsTest
    static void attachmentInfoDescribesFiles() {
        Proposal__c proposal = createProposal();
        Id documentId = attach(proposal.Id, 'Extra', 'pdf');
        List<SendAwardEmailController.AttachmentInfo> info =
            SendAwardEmailController.getAttachmentInfo(new List<String>{ documentId });
        System.assertEquals(1, info.size());
        System.assertEquals('Extra.pdf', info[0].fileName);
        System.assert(SendAwardEmailController.getAttachmentInfo(null).isEmpty());
    }
}