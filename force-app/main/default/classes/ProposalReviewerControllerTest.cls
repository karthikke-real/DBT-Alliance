@IsTest
private class ProposalReviewerControllerTest {

    @TestSetup
    static void setupData() {
        Account acc1 = new Account(Name = 'Applicant Org');
        Account acc2 = new Account(Name = 'Reviewer Org');
        insert new List<Account>{ acc1, acc2 };

        Contact con1 = new Contact(
            LastName = 'Applicant Contact',
            AccountId = acc1.Id
        );
        Contact conNoAcc = new Contact(
            LastName = 'Solo Applicant'
        );
        insert new List<Contact>{ con1, conNoAcc };

        Scheme__c scheme = new Scheme__c();
        insert scheme;

        Scheme_Items__c schemeItem = new Scheme_Items__c(
            Name = 'Scheme Bio',
            Scheme__c = scheme.Id
        );
        insert schemeItem;

        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert yearlyScheme;

        Proposal__c propPrelim = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Prelim Proposal',
            Proposal_Status__c = 'Prelim Review',
            Keywords__c = 'genetics, oncology'
        );
        Proposal__c propPeer = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Peer Proposal',
            Proposal_Status__c = 'Peer Review',
            Keywords__c = null
        );
        Proposal__c propNoScheme = new Proposal__c(
            Project_Title__c = 'No Scheme Proposal',
            Proposal_Status__c = 'Prelim Review'
        );
        Proposal__c propDecision = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Decision Proposal',
            Proposal_Status__c = 'Peer Review',
            Application_Stages__c = 'Prelims'
        );
        Proposal__c propDraft = new Proposal__c(
            Yearly_Scheme__c = yearlyScheme.Id,
            Project_Title__c = 'Draft Proposal',
            Proposal_Status__c = 'Draft'
        );
        insert new List<Proposal__c>{ propPrelim, propPeer, propNoScheme, propDecision, propDraft };

        Applicant_Proposal_Association__c apaPrelim = new Applicant_Proposal_Association__c(
            Proposal__c = propPrelim.Id,
            Contact__c = con1.Id,
            Is_Coordinator__c = true
        );
        Applicant_Proposal_Association__c apaPeer = new Applicant_Proposal_Association__c(
            Proposal__c = propPeer.Id,
            Contact__c = con1.Id,
            Is_Coordinator__c = true
        );
        Applicant_Proposal_Association__c apaNoScheme = new Applicant_Proposal_Association__c(
            Proposal__c = propNoScheme.Id,
            Contact__c = conNoAcc.Id,
            Is_Coordinator__c = true
        );
        insert new List<Applicant_Proposal_Association__c>{ apaPrelim, apaPeer, apaNoScheme };

        Reviewer__c revEx1 = new Reviewer__c(
            First_Name__c = 'Alice',
            Last_Name__c = 'Smith',
            Email_Address__c = 'alice.smith@test.com',
            Reviewer_Type__c = 'Ex-Grantee',
            Organisation__c = acc1.Id
        );
        Reviewer__c revEx2 = new Reviewer__c(
            First_Name__c = 'Bob',
            Last_Name__c = 'Jones',
            Email_Address__c = 'bob.jones@test.com',
            Reviewer_Type__c = 'Ex-Grantee',
            Organisation__c = acc2.Id
        );
        Reviewer__c revExAvailMatch = new Reviewer__c(
            First_Name__c = 'Gary',
            Last_Name__c = 'Oak',
            Email_Address__c = 'gary.oak@test.com',
            Reviewer_Type__c = 'Ex-Grantee',
            Organisation__c = acc2.Id
        );
        Reviewer__c revExAvailNoMatch = new Reviewer__c(
            First_Name__c = 'Hank',
            Last_Name__c = 'Pym',
            Email_Address__c = 'hank.pym@test.com',
            Reviewer_Type__c = 'Ex-Grantee',
            Organisation__c = acc2.Id
        );
        Reviewer__c revPeer1 = new Reviewer__c(
            First_Name__c = 'Charlie',
            Last_Name__c = 'Brown',
            Email_Address__c = 'charlie.brown@test.com',
            Reviewer_Type__c = 'Peer',
            Organisation__c = acc2.Id
        );
        Reviewer__c revPeer2 = new Reviewer__c(
            First_Name__c = 'David',
            Last_Name__c = 'Miller',
            Email_Address__c = 'david.miller@test.com',
            Reviewer_Type__c = 'Peer',
            Organisation__c = acc2.Id
        );
        Reviewer__c revPeerFirstOnly = new Reviewer__c(
            First_Name__c = 'Eva',
            Last_Name__c = null,
            Email_Address__c = 'eva@test.com',
            Reviewer_Type__c = 'Peer'
        );
        Reviewer__c revForDecision = new Reviewer__c(
            First_Name__c = 'Decision',
            Last_Name__c = 'Tester',
            Email_Address__c = null,
            Reviewer_Type__c = 'Peer',
            Organisation__c = acc2.Id
        );
        insert new List<Reviewer__c>{
            revEx1, revEx2, revExAvailMatch, revExAvailNoMatch,
            revPeer1, revPeer2, revPeerFirstOnly, revForDecision
        };

        Keywords__c kw1 = new Keywords__c(
            Reviewer__c = revEx1.Id,
            Keyword_Name__c = 'genetics'
        );
        Keywords__c kw2 = new Keywords__c(
            Reviewer__c = revEx2.Id,
            Keyword_Name__c = 'astrophysics'
        );
        Keywords__c kw3 = new Keywords__c(
            Reviewer__c = revExAvailMatch.Id,
            Keyword_Name__c = 'oncology'
        );
        Keywords__c kw4 = new Keywords__c(
            Reviewer__c = revExAvailNoMatch.Id,
            Keyword_Name__c = 'quantum'
        );
        Keywords__c kwBlank = new Keywords__c(
            Reviewer__c = revExAvailNoMatch.Id,
            Keyword_Name__c = ' '
        );
        insert new List<Keywords__c>{ kw1, kw2, kw3, kw4, kwBlank };

        Reviewer_Mapping__c rm1 = new Reviewer_Mapping__c(
            Proposal__c = propPrelim.Id,
            Reviewer__c = revEx1.Id,
            Grant_Member_Status__c = 'Approved',
            Status__c = 'Assigned'
        );
        Reviewer_Mapping__c rm2 = new Reviewer_Mapping__c(
            Proposal__c = propPrelim.Id,
            Reviewer__c = revEx2.Id,
            Grant_Member_Status__c = 'Conflict',
            Conflict_Reason__c = 'Prior collaboration',
            Status__c = 'Pending'
        );
        Reviewer_Mapping__c rmPeer = new Reviewer_Mapping__c(
            Proposal__c = propPeer.Id,
            Reviewer__c = revPeer1.Id,
            Grant_Member_Status__c = 'Pending',
            Status__c = 'Pending'
        );
        Reviewer_Mapping__c rmMismatch = new Reviewer_Mapping__c(
            Proposal__c = propPeer.Id,
            Reviewer__c = revEx1.Id
        );
        Reviewer_Mapping__c rmDecision = new Reviewer_Mapping__c(
            Proposal__c = propDecision.Id,
            Reviewer__c = revForDecision.Id,
            Grant_Member_Status__c = 'Approved',
            Status__c = 'Assigned'
        );
        insert new List<Reviewer_Mapping__c>{ rm1, rm2, rmPeer, rmMismatch, rmDecision };
    }

    @IsTest
    static void testGetSchemeNameOptions() {
        Test.startTest();
        List<String> options = ProposalReviewerController.getSchemeNameOptions();
        Test.stopTest();

        Assert.isNotNull(options);
        Assert.isTrue(options.contains('Scheme Bio'), 'Expected Scheme Bio in options');
    }

    @IsTest
    static void testGetProposals_FiltersAndPagination() {
        Proposal__c propPrelim = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Prelim Proposal' LIMIT 1];

        Test.startTest();
        // 1. PRELIM filter
        ProposalReviewerController.ProposalPage pagePrelim =
            ProposalReviewerController.getProposals(null, null, 'PRELIM', null);
        Assert.isNotNull(pagePrelim.records);
        Assert.isTrue(pagePrelim.records.size() >= 2);

        ProposalReviewerController.ProposalRow rowPrelim = null;
        ProposalReviewerController.ProposalRow rowNoScheme = null;
        for (ProposalReviewerController.ProposalRow pr : pagePrelim.records) {
            if (pr.proposalId == propPrelim.Id) {
                rowPrelim = pr;
            } else if (pr.schemeName == '') {
                rowNoScheme = pr;
            }
        }
        Assert.isNotNull(rowPrelim);
        Assert.areEqual('Prelim Review', rowPrelim.proposalStatus);
        Assert.areEqual('Applicant Org', rowPrelim.applicantOrganization);
        Assert.areEqual('Scheme Bio', rowPrelim.schemeName);
        Assert.areEqual(2, rowPrelim.reviewerDetails.size());

        if (rowNoScheme != null) {
            Assert.areEqual('', rowNoScheme.applicantOrganization);
            Assert.areEqual('', rowNoScheme.schemeName);
        }

        // Check organization conflict detection
        Boolean hasOrgConflictFound = false;
        for (ProposalReviewerController.ReviewerDetail rd : rowPrelim.reviewerDetails) {
            if (rd.hasOrganizationConflict) {
                hasOrgConflictFound = true;
            }
        }
        Assert.isTrue(hasOrgConflictFound, 'Expected organization conflict flag true for Alice Smith');

        // 2. PEER filter
        ProposalReviewerController.ProposalPage pagePeer =
            ProposalReviewerController.getProposals(null, null, 'PEER', null);
        Assert.isNotNull(pagePeer.records);
        Assert.isTrue(pagePeer.records.size() >= 2);

        // 3. Scheme name filter
        ProposalReviewerController.ProposalPage pageScheme =
            ProposalReviewerController.getProposals(null, null, null, 'Scheme Bio');
        Assert.isTrue(pageScheme.records.size() >= 2);

        // 4. Direction PREV and Next cursor
        ProposalReviewerController.ProposalPage pagePrev =
            ProposalReviewerController.getProposals(propPrelim.Id, 'PREV', 'ALL', null);
        Assert.isNotNull(pagePrev);

        // 5. Non-existent filter -> empty page
        ProposalReviewerController.ProposalPage pageEmpty =
            ProposalReviewerController.getProposals(null, null, null, 'NonExistentScheme');
        Assert.areEqual(0, pageEmpty.records.size());
        Assert.areEqual(0, pageEmpty.totalRecords);
        Test.stopTest();
    }

    @IsTest
    static void testGetReviewerAssignmentsForProposal_Success() {
        Proposal__c propPrelim = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Prelim Proposal' LIMIT 1];
        Proposal__c propNoScheme = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'No Scheme Proposal' LIMIT 1];

        Test.startTest();
        ProposalReviewerController.ProposalRow row =
            ProposalReviewerController.getReviewerAssignmentsForProposal(propPrelim.Id);
        ProposalReviewerController.ProposalRow rowNoScheme =
            ProposalReviewerController.getReviewerAssignmentsForProposal(propNoScheme.Id);
        Test.stopTest();

        Assert.isNotNull(row);
        Assert.areEqual(propPrelim.Id, row.proposalId);
        Assert.areEqual('Prelim Review', row.proposalStatus);
        Assert.areEqual(2, row.reviewerDetails.size());

        Boolean hasApproved = false;
        Boolean hasConflict = false;
        for (ProposalReviewerController.ReviewerDetail rd : row.reviewerDetails) {
            if (rd.decision == 'Approved') {
                hasApproved = true;
            }
            if (rd.decision == 'Conflict') {
                hasConflict = true;
                Assert.areEqual('Prior collaboration', rd.conflictReason);
            }
        }
        Assert.isTrue(hasApproved, 'Expected Approved decision');
        Assert.isTrue(hasConflict, 'Expected Conflict decision');

        Assert.isNotNull(rowNoScheme);
        Assert.areEqual('', rowNoScheme.applicantOrganization);
        Assert.areEqual('', rowNoScheme.schemeName);
    }

    @IsTest
    static void testGetReviewerAssignmentsForProposal_Validations() {
        Test.startTest();
        Boolean threwNull = false;
        try {
            ProposalReviewerController.getReviewerAssignmentsForProposal(null);
        } catch (AuraHandledException e) {
            threwNull = true;
        }
        Assert.isTrue(threwNull, 'Expected exception for null proposalId');

        Id fakeId = Proposal__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
        Boolean threwNotFound = false;
        try {
            ProposalReviewerController.getReviewerAssignmentsForProposal(fakeId);
        } catch (AuraHandledException e) {
            threwNotFound = true;
        }
        Assert.isTrue(threwNotFound, 'Expected exception for non-existent proposalId');
        Test.stopTest();
    }

    @IsTest
    static void testGetAvailableReviewers_KeywordsAndSearch() {
        Proposal__c propPrelim = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Prelim Proposal' LIMIT 1];
        Proposal__c propPeer = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Peer Proposal' LIMIT 1];
        Proposal__c propDraft = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Draft Proposal' LIMIT 1];

        Test.startTest();
        // 1. Keyword matching on Prelim: Gary Oak matches 'oncology', Hank Pym does not match
        ProposalReviewerController.ReviewerPage pageKeywords =
            ProposalReviewerController.getAvailableReviewers(propPrelim.Id, null, null, null, 'FIRST');
        Assert.areEqual(1, pageKeywords.records.size());
        Assert.areEqual('Gary Oak', pageKeywords.records[0].name);

        // 2. Search overrides keyword matching -> Hank Pym is found
        ProposalReviewerController.ReviewerPage pageSearch =
            ProposalReviewerController.getAvailableReviewers(propPrelim.Id, 'Hank', null, null, 'FIRST');
        Assert.areEqual(1, pageSearch.records.size());
        Assert.areEqual('Hank Pym', pageSearch.records[0].name);

        // 3. Email search
        ProposalReviewerController.ReviewerPage pageEmail =
            ProposalReviewerController.getAvailableReviewers(propPrelim.Id, null, 'hank.pym', null, 'FIRST');
        Assert.areEqual(1, pageEmail.records.size());

        // 4. Peer proposal (no keywords) -> shows all unmapped Peer reviewers with message
        ProposalReviewerController.ReviewerPage pageNoKw =
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, null, 'FIRST');
        Assert.isTrue(pageNoKw.records.size() >= 2);
        Assert.isNotNull(pageNoKw.message);

        // 5. Pagination directions: NEXT, PREV, LAST, and cursor not found
        String firstId = pageNoKw.firstCursor;
        ProposalReviewerController.ReviewerPage pageNext =
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, firstId, 'NEXT');
        Assert.isNotNull(pageNext);

        ProposalReviewerController.ReviewerPage pagePrev =
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, firstId, 'PREV');
        Assert.isNotNull(pagePrev);

        ProposalReviewerController.ReviewerPage pageLast =
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, null, 'LAST');
        Assert.isNotNull(pageLast);

        Id fakeCursor = Reviewer__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
        ProposalReviewerController.ReviewerPage pageNextNotFound =
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, fakeCursor, 'NEXT');
        Assert.isNotNull(pageNextNotFound);

        ProposalReviewerController.ReviewerPage pagePrevNotFound =
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, fakeCursor, 'PREV');
        Assert.isNotNull(pagePrevNotFound);

        ProposalReviewerController.ReviewerPage pageBlankCursor =
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, '', 'NEXT');
        Assert.isNotNull(pageBlankCursor);

        // 6. Invalid direction
        Boolean threwDir = false;
        try {
            ProposalReviewerController.getAvailableReviewers(propPeer.Id, null, null, null, 'INVALID');
        } catch (AuraHandledException e) {
            threwDir = true;
        }
        Assert.isTrue(threwDir, 'Expected exception for invalid direction');

        // 7. Invalid proposal status (Draft)
        Boolean threwDraft = false;
        try {
            ProposalReviewerController.getAvailableReviewers(propDraft.Id, null, null, null, 'FIRST');
        } catch (AuraHandledException e) {
            threwDraft = true;
        }
        Assert.isTrue(threwDraft, 'Expected exception for Draft proposal status');

        // 8. Null proposalId
        Boolean threwNull = false;
        try {
            ProposalReviewerController.getAvailableReviewers(null, null, null, null, 'FIRST');
        } catch (AuraHandledException e) {
            threwNull = true;
        }
        Assert.isTrue(threwNull, 'Expected exception for null proposalId');
        Test.stopTest();
    }

    @IsTest
    static void testAddReviewersToProposal_SuccessAndValidations() {
        Proposal__c propPrelim = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Prelim Proposal' LIMIT 1];
        Proposal__c propPeer = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Peer Proposal' LIMIT 1];
        Proposal__c propDraft = [SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Draft Proposal' LIMIT 1];
        Reviewer__c revPeer1 = [SELECT Id FROM Reviewer__c WHERE First_Name__c = 'Charlie' LIMIT 1];
        Reviewer__c revPeer2 = [SELECT Id FROM Reviewer__c WHERE First_Name__c = 'David' LIMIT 1];
        Reviewer__c revExAvailMatch = [SELECT Id FROM Reviewer__c WHERE First_Name__c = 'Gary' LIMIT 1];
        Reviewer__c revExAvailNoMatch = [SELECT Id FROM Reviewer__c WHERE First_Name__c = 'Hank' LIMIT 1];

        Test.startTest();
        // 1. Success: add revPeer2 to propPeer, and revExAvailMatch to propPrelim
        ProposalReviewerController.addReviewersToProposal(
            propPeer.Id,
            new List<Id>{ revPeer1.Id, revPeer2.Id }
        );
        List<Reviewer_Mapping__c> mappings = [
            SELECT Id
            FROM Reviewer_Mapping__c
            WHERE Proposal__c = :propPeer.Id AND Reviewer__c = :revPeer2.Id
        ];
        Assert.areEqual(1, mappings.size(), 'Expected new mapping inserted for David Miller');

        ProposalReviewerController.addReviewersToProposal(
            propPrelim.Id,
            new List<Id>{ revExAvailMatch.Id }
        );
        List<Reviewer_Mapping__c> mappingsPrelim = [
            SELECT Id
            FROM Reviewer_Mapping__c
            WHERE Proposal__c = :propPrelim.Id AND Reviewer__c = :revExAvailMatch.Id
        ];
        Assert.areEqual(1, mappingsPrelim.size(), 'Expected new mapping inserted for Gary Oak');

        // 2. All selected reviewers already mapped
        Boolean threwAllMapped = false;
        try {
            ProposalReviewerController.addReviewersToProposal(
                propPeer.Id,
                new List<Id>{ revPeer1.Id, revPeer2.Id }
            );
        } catch (AuraHandledException e) {
            threwAllMapped = true;
        }
        Assert.isTrue(threwAllMapped, 'Expected exception when all reviewers already mapped');

        // 3. Reviewer type mismatch (Ex-Grantee on Peer Review proposal)
        Boolean threwTypeMismatch = false;
        try {
            ProposalReviewerController.addReviewersToProposal(
                propPeer.Id,
                new List<Id>{ revExAvailNoMatch.Id }
            );
        } catch (AuraHandledException e) {
            threwTypeMismatch = true;
        }
        Assert.isTrue(threwTypeMismatch, 'Expected exception for reviewer type mismatch');

        // 4. Null proposalId
        Boolean threwNullProp = false;
        try {
            ProposalReviewerController.addReviewersToProposal(null, new List<Id>{ revPeer2.Id });
        } catch (AuraHandledException e) {
            threwNullProp = true;
        }
        Assert.isTrue(threwNullProp);

        // 5. Empty reviewer list
        Boolean threwEmpty = false;
        try {
            ProposalReviewerController.addReviewersToProposal(propPeer.Id, new List<Id>());
        } catch (AuraHandledException e) {
            threwEmpty = true;
        }
        Assert.isTrue(threwEmpty);

        // 6. Invalid proposal status (Draft)
        Boolean threwDraft = false;
        try {
            ProposalReviewerController.addReviewersToProposal(propDraft.Id, new List<Id>{ revPeer2.Id });
        } catch (AuraHandledException e) {
            threwDraft = true;
        }
        Assert.isTrue(threwDraft);

        // 7. Reviewers not found
        Id fakeRevId = Reviewer__c.sObjectType.getDescribe().getKeyPrefix() + '000000000001AAA';
        Boolean threwNotFound = false;
        try {
            ProposalReviewerController.addReviewersToProposal(propPeer.Id, new List<Id>{ fakeRevId });
        } catch (AuraHandledException e) {
            threwNotFound = true;
        }
        Assert.isTrue(threwNotFound);
        Test.stopTest();
    }

    @IsTest
    static void testUpdateReviewerDecision_AllDecisions() {
        Proposal__c propDecision = [
            SELECT Id FROM Proposal__c WHERE Project_Title__c = 'Decision Proposal' LIMIT 1
        ];
        Reviewer_Mapping__c rm = [
            SELECT Id, Status__c, Grant_Member_Status__c, Conflict_Reason__c
            FROM Reviewer_Mapping__c
            WHERE Proposal__c = :propDecision.Id
            LIMIT 1
        ];

        Test.startTest();
        // 1. Conflict with reason
        ProposalReviewerController.updateReviewerDecision(rm.Id, 'Conflict', 'Valid Conflict Reason');
        Reviewer_Mapping__c updatedConflict = [
            SELECT Grant_Member_Status__c, Status__c, Conflict_Reason__c
            FROM Reviewer_Mapping__c
            WHERE Id = :rm.Id
        ];
        Assert.areEqual('Conflict', updatedConflict.Grant_Member_Status__c);
        Assert.areEqual('Pending', updatedConflict.Status__c);
        Assert.areEqual('Valid Conflict Reason', updatedConflict.Conflict_Reason__c);

        // 2. Pending
        ProposalReviewerController.updateReviewerDecision(rm.Id, 'Pending', null);
        Reviewer_Mapping__c updatedPending = [
            SELECT Grant_Member_Status__c, Status__c, Conflict_Reason__c
            FROM Reviewer_Mapping__c
            WHERE Id = :rm.Id
        ];
        Assert.areEqual('Pending', updatedPending.Grant_Member_Status__c);
        Assert.isNull(updatedPending.Conflict_Reason__c);

        // 3. Approved
        ProposalReviewerController.updateReviewerDecision(rm.Id, 'Approved', null);
        Reviewer_Mapping__c updatedApproved = [
            SELECT Grant_Member_Status__c, Status__c
            FROM Reviewer_Mapping__c
            WHERE Id = :rm.Id
        ];
        Assert.areEqual('Approved', updatedApproved.Grant_Member_Status__c);
        Assert.areEqual('Assigned', updatedApproved.Status__c);

        // 4. When already Submitted, status is NOT overwritten
        rm.Status__c = 'Submitted';
        update rm;

        ProposalReviewerController.updateReviewerDecision(rm.Id, 'Approved', null);
        Reviewer_Mapping__c submApproved = [SELECT Status__c FROM Reviewer_Mapping__c WHERE Id = :rm.Id];
        Assert.areEqual('Submitted', submApproved.Status__c);

        ProposalReviewerController.updateReviewerDecision(rm.Id, 'Conflict', 'Conflict When Submitted');
        Reviewer_Mapping__c submConflict = [SELECT Status__c FROM Reviewer_Mapping__c WHERE Id = :rm.Id];
        Assert.areEqual('Submitted', submConflict.Status__c);

        ProposalReviewerController.updateReviewerDecision(rm.Id, 'Pending', null);
        Reviewer_Mapping__c submPending = [SELECT Status__c FROM Reviewer_Mapping__c WHERE Id = :rm.Id];
        Assert.areEqual('Submitted', submPending.Status__c);
        Test.stopTest();
    }

    @IsTest
    static void testUpdateReviewerDecision_Validations() {
        Reviewer_Mapping__c rm = [SELECT Id FROM Reviewer_Mapping__c LIMIT 1];

        Test.startTest();
        // 1. Null ID
        Boolean threwNull = false;
        try {
            ProposalReviewerController.updateReviewerDecision(null, 'Approved', null);
        } catch (AuraHandledException e) {
            threwNull = true;
        }
        Assert.isTrue(threwNull);

        // 2. Invalid decision
        Boolean threwInvalidDec = false;
        try {
            ProposalReviewerController.updateReviewerDecision(rm.Id, 'InvalidDecision', null);
        } catch (AuraHandledException e) {
            threwInvalidDec = true;
        }
        Assert.isTrue(threwInvalidDec);

        // 3. Conflict without reason
        Boolean threwNoReason = false;
        try {
            ProposalReviewerController.updateReviewerDecision(rm.Id, 'Conflict', '   ');
        } catch (AuraHandledException e) {
            threwNoReason = true;
        }
        Assert.isTrue(threwNoReason);

        // 4. Conflict with reason exceeding 255 chars
        String longReason = 'A'.repeat(256);
        Boolean threwLongReason = false;
        try {
            ProposalReviewerController.updateReviewerDecision(rm.Id, 'Conflict', longReason);
        } catch (AuraHandledException e) {
            threwLongReason = true;
        }
        Assert.isTrue(threwLongReason);
        Test.stopTest();
    }

    @IsTest
    static void testInnerClassesDirectInstantiation() {
        ProposalReviewerController.ReviewerDetail rd =
            new ProposalReviewerController.ReviewerDetail(
                null, 'Reviewer', 'Org', 'Approved', 'Reason', false
            );
        rd.status = 'Assigned';
        rd.reviewerResponse = 'Accepted';
        Assert.areEqual('Reviewer', rd.reviewerName);

        ProposalReviewerController.ProposalRow pr =
            new ProposalReviewerController.ProposalRow(
                null, 'APP-01', 'Applicant', 'Org', 'Scheme', 'Prelim Review',
                new List<ProposalReviewerController.ReviewerDetail>{ rd }
            );
        Assert.areEqual('APP-01', pr.applicationId);

        ProposalReviewerController.ProposalPage pp =
            new ProposalReviewerController.ProposalPage(
                new List<ProposalReviewerController.ProposalRow>{ pr },
                1, 1, false, false, '1', '1'
            );
        Assert.areEqual(1, pp.totalRecords);

        ProposalReviewerController.ReviewerRow rr =
            new ProposalReviewerController.ReviewerRow(
                null, 'Name', 'email@test.com', 'Peer', 'Org'
            );
        Assert.areEqual('Name', rr.name);

        ProposalReviewerController.ReviewerPage rp =
            new ProposalReviewerController.ReviewerPage(
                new List<ProposalReviewerController.ReviewerRow>{ rr },
                1, 1, false, false, '1', '1'
            );
        Assert.areEqual(1, rp.totalRecords);
    }
}