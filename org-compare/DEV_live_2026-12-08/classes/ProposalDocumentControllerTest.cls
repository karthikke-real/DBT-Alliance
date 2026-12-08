@IsTest
private class ProposalDocumentControllerTest {

    @TestSetup
    static void setupData() {
        Scheme__c scheme = new Scheme__c();
        insert scheme;

        Scheme_Items__c schemeItem = new Scheme_Items__c(
            Scheme__c = scheme.Id
        );
        insert schemeItem;

        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert yearlyScheme;

        List<Proposal__c> proposals = new List<Proposal__c>{
            new Proposal__c(
                Proposal_Status__c = 'Interview',
                Interview_Status__c = 'Pre-Interview',
                Yearly_Scheme__c = yearlyScheme.Id,
                Project_Title__c = 'Proposal One'
            ),
            new Proposal__c(
                Proposal_Status__c = 'Interview',
                Interview_Status__c = 'Pre-Interview',
                Yearly_Scheme__c = yearlyScheme.Id,
                Project_Title__c = 'Proposal Two'
            ),
            new Proposal__c(
                Proposal_Status__c = 'Interview',
                Interview_Status__c = 'Pre-Interview',
                Yearly_Scheme__c = yearlyScheme.Id,
                Project_Title__c = 'Proposal Three'
            ),
            new Proposal__c(
                Proposal_Status__c = 'Interview',
                Interview_Status__c = 'Pre-Interview',
                Project_Title__c = 'Proposal Four Empty'
            )
        };
        insert proposals;

        Contact coordinator = new Contact(
            FirstName = 'Coord',
            LastName = 'Applicant',
            Email = 'coord@example.com'
        );
        insert coordinator;

        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposals[0].Id,
            Contact__c = coordinator.Id,
            Is_Coordinator__c = true
        );
        insert apa;

        Account hostAccount = new Account(
            Name = 'Host Research Center'
        );
        insert hostAccount;

        Applicant_Host_Association__c aha = new Applicant_Host_Association__c(
            Proposal__c = proposals[0].Id,
            Host__c = hostAccount.Id
        );
        insert aha;

        User_Documents__c proposalDoc = new User_Documents__c(
            Proposal__c = proposals[0].Id,
            User_Document_Name__c = 'Proposal Document',
            URL__c = 'https://example.com/doc-prop',
            Upload_Status__c = 'Pending'
        );
        User_Documents__c apaDoc = new User_Documents__c(
            Applicant_Proposal_Association__c = apa.Id,
            User_Document_Name__c = 'APA Document',
            URL__c = 'https://example.com/doc-apa',
            Upload_Status__c = 'Pending'
        );
        insert new List<User_Documents__c>{ proposalDoc, apaDoc };

        Publications__c pub = new Publications__c(
            Applicant_Proposal_Association__c = apa.Id,
            Title__c = 'Sample Publication',
            URL__c = 'https://example.com/pub',
            Status__c = 'Pending'
        );
        insert pub;

        Patents__c pat = new Patents__c(
            Applicant_Proposal_Association__c = apa.Id,
            Title__c = 'Sample Patent',
            URL__c = 'https://example.com/patent',
            Upload_Status__c = 'Pending'
        );
        insert pat;

        Other_Grants__c grant = new Other_Grants__c(
            Applicant_Proposal_Association__c = apa.Id,
            URL__c = 'https://example.com/grant',
            Status__c = 'Pending'
        );
        insert grant;

        Account_Document__c accountDoc = new Account_Document__c(
            Account__c = hostAccount.Id,
            Document_Name__c = 'Host Organization Document',
            Document_Link__c = 'https://example.com/host-doc',
            Document_status__c = 'Pending'
        );
        insert accountDoc;
    }

    @IsTest
    static void testGetProposalPage_FirstPageAndPagination() {
        Test.startTest();
        // Page size 2 out of 4 records -> hasNext should be true
        ProposalDocumentController.ProposalPageResponse page1 =
            ProposalDocumentController.getProposalPage(2, null, null, null);
        Test.stopTest();

        Assert.isNotNull(page1, 'Expected page1 to be non-null');
        Assert.areEqual(2, page1.proposals.size(), 'Expected 2 proposals on first page');
        Assert.isTrue(page1.hasNext, 'Expected hasNext to be true');
        Assert.isNotNull(page1.lastCreatedDate, 'Expected lastCreatedDate to be set');
        Assert.isNotNull(page1.lastProposalId, 'Expected lastProposalId to be set');

        // Fetch page 2 using cursor from page 1
        ProposalDocumentController.ProposalPageResponse page2 =
            ProposalDocumentController.getProposalPage(2, page1.lastCreatedDate, page1.lastProposalId, '');

        Assert.isNotNull(page2, 'Expected page2 to be non-null');
        Assert.isTrue(!page2.proposals.isEmpty(), 'Expected proposals on second page');
    }

    @IsTest
    static void testGetProposalPage_SearchKeyFilter() {
        Proposal__c prop = [
            SELECT Id, Proposal_Id__c, Project_Title__c
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal One'
            LIMIT 1
        ];

        Test.startTest();
        ProposalDocumentController.ProposalPageResponse response =
            ProposalDocumentController.getProposalPage(10, null, null, prop.Proposal_Id__c);
        Test.stopTest();

        Assert.isNotNull(response, 'Expected response to be non-null');
        Assert.areEqual(1, response.proposals.size(), 'Expected exactly 1 matching proposal');
        Assert.areEqual(prop.Proposal_Id__c, response.proposals[0].proposalIdentifier);
        Assert.areEqual('Coord Applicant', response.proposals[0].applicantName);
    }

    @IsTest
    static void testGetProposalPage_NormalizePageSizes() {
        Test.startTest();
        // Zero / negative page size normalizes to default (10)
        ProposalDocumentController.ProposalPageResponse resZero =
            ProposalDocumentController.getProposalPage(0, null, null, null);
        ProposalDocumentController.ProposalPageResponse resNegative =
            ProposalDocumentController.getProposalPage(-5, null, null, null);
        // Exceeding max page size normalizes to max (10)
        ProposalDocumentController.ProposalPageResponse resLarge =
            ProposalDocumentController.getProposalPage(100, null, null, null);
        Test.stopTest();

        Assert.isNotNull(resZero, 'Expected valid response for 0 page size');
        Assert.isNotNull(resNegative, 'Expected valid response for negative page size');
        Assert.isNotNull(resLarge, 'Expected valid response for large page size');
    }

    @IsTest
    static void testGetDocumentsForProposal_Success() {
        Proposal__c prop = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal One'
            LIMIT 1
        ];

        Test.startTest();
        List<ProposalDocumentController.DocumentRow> documents =
            ProposalDocumentController.getDocumentsForProposal(prop.Id);
        Test.stopTest();

        Assert.isNotNull(documents, 'Expected documents list to be non-null');
        Assert.areEqual(6, documents.size(), 'Expected 6 documents across all types');

        Set<String> formTypes = new Set<String>();
        for (ProposalDocumentController.DocumentRow doc : documents) {
            formTypes.add(doc.formType);
        }

        Assert.isTrue(formTypes.contains('Proposal'), 'Expected Proposal user document');
        Assert.isTrue(formTypes.contains('APA'), 'Expected APA user document');
        Assert.isTrue(formTypes.contains('Publication'), 'Expected Publication document');
        Assert.isTrue(formTypes.contains('Patent'), 'Expected Patent document');
        Assert.isTrue(formTypes.contains('Other Grant'), 'Expected Other Grant document');
        Assert.isTrue(formTypes.contains('Host - Host Research Center'), 'Expected Host Account document');
    }

    @IsTest
    static void testGetDocumentsForProposal_NullIdThrows() {
        Test.startTest();
        try {
            ProposalDocumentController.getDocumentsForProposal(null);
            Assert.fail('Expected AuraHandledException for null proposalId');
        } catch (AuraHandledException ex) {
            Assert.isNotNull(ex, 'Expected exception to be thrown');
        }
        Test.stopTest();
    }

    @IsTest
    static void testGetDocumentsForProposal_EmptyDocuments() {
        Proposal__c propEmpty = [
            SELECT Id
            FROM Proposal__c
            WHERE Project_Title__c = 'Proposal Four Empty'
            LIMIT 1
        ];

        Test.startTest();
        List<ProposalDocumentController.DocumentRow> documents =
            ProposalDocumentController.getDocumentsForProposal(propEmpty.Id);
        Test.stopTest();

        Assert.isNotNull(documents, 'Expected documents list to be non-null');
        Assert.areEqual(0, documents.size(), 'Expected 0 documents for empty proposal');
    }

    @IsTest
    static void testUpdateDocumentStatus_AllObjectTypesSuccess() {
        User_Documents__c userDoc = [SELECT Id FROM User_Documents__c LIMIT 1];
        Publications__c pub = [SELECT Id FROM Publications__c LIMIT 1];
        Patents__c pat = [SELECT Id FROM Patents__c LIMIT 1];
        Other_Grants__c grant = [SELECT Id FROM Other_Grants__c LIMIT 1];
        Account_Document__c accDoc = [SELECT Id FROM Account_Document__c LIMIT 1];

        Test.startTest();
        ProposalDocumentController.updateDocumentStatus(userDoc.Id, 'User_Documents__c', 'Approved');
        ProposalDocumentController.updateDocumentStatus(pub.Id, 'Publications__c', 'Approved');
        ProposalDocumentController.updateDocumentStatus(pat.Id, 'Patents__c', 'Re-submit');
        ProposalDocumentController.updateDocumentStatus(grant.Id, 'Other_Grants__c', 'Approved');
        ProposalDocumentController.updateDocumentStatus(accDoc.Id, 'Account_Document__c', 'Approved');
        Test.stopTest();

        User_Documents__c updatedUserDoc = [SELECT Upload_Status__c FROM User_Documents__c WHERE Id = :userDoc.Id];
        Assert.areEqual('Approved', updatedUserDoc.Upload_Status__c);

        Publications__c updatedPub = [SELECT Status__c FROM Publications__c WHERE Id = :pub.Id];
        Assert.areEqual('Approved', updatedPub.Status__c);

        Patents__c updatedPat = [SELECT Upload_Status__c FROM Patents__c WHERE Id = :pat.Id];
        Assert.areEqual('Re-Submit', updatedPat.Upload_Status__c);

        Other_Grants__c updatedGrant = [SELECT Status__c FROM Other_Grants__c WHERE Id = :grant.Id];
        Assert.areEqual('Approved', updatedGrant.Status__c);

        Account_Document__c updatedAccDoc = [SELECT Document_status__c FROM Account_Document__c WHERE Id = :accDoc.Id];
        Assert.areEqual('Approved', updatedAccDoc.Document_status__c);
    }

    @IsTest
    static void testUpdateDocumentStatus_ValidationExceptions() {
        User_Documents__c userDoc = [SELECT Id FROM User_Documents__c LIMIT 1];

        Test.startTest();
        // 1. Null documentId
        try {
            ProposalDocumentController.updateDocumentStatus(null, 'User_Documents__c', 'Approved');
            Assert.fail('Expected exception for null documentId');
        } catch (AuraHandledException ex) {
            Assert.isNotNull(ex, 'Expected exception');
        }

        // 2. Blank status
        try {
            ProposalDocumentController.updateDocumentStatus(userDoc.Id, 'User_Documents__c', '');
            Assert.fail('Expected exception for blank status');
        } catch (AuraHandledException ex) {
            Assert.isNotNull(ex, 'Expected exception');
        }

        // 3. Invalid status value
        try {
            ProposalDocumentController.updateDocumentStatus(userDoc.Id, 'User_Documents__c', 'InvalidStatus');
            Assert.fail('Expected exception for invalid status');
        } catch (AuraHandledException ex) {
            Assert.isNotNull(ex, 'Expected exception');
        }

        // 4. Unsupported objectApiName
        try {
            ProposalDocumentController.updateDocumentStatus(userDoc.Id, 'Contact', 'Approved');
            Assert.fail('Expected exception for unsupported object');
        } catch (AuraHandledException ex) {
            Assert.isNotNull(ex, 'Expected exception');
        }
        Test.stopTest();
    }
}