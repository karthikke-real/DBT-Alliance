@IsTest
private class ReviewerController_Test {

    @TestSetup
    static void setupEmailTemplate() {
        if ([SELECT COUNT() FROM EmailTemplate WHERE DeveloperName = 'New_Proposal_Assignment_commitee'] == 0) {
            insert new EmailTemplate(
                Name = 'Reviewer Controller Test Assignment',
                DeveloperName = 'New_Proposal_Assignment_commitee',
                FolderId = UserInfo.getUserId(),
                TemplateType = 'custom',
                Subject = 'Proposal assigned',
                Body = 'Hello {!Committee_Member__c.First_Name__c}. {!Reviewer_Assignment_Notice__c} {!Reviewer_Portal_URL__c}',
                HtmlValue = '<p>Hello {!Committee_Member__c.First_Name__c}</p>{!Reviewer_Assignment_Notice__c}<a href="{!Reviewer_Portal_URL__c}">Open</a>',
                IsActive = true
            );
        }
        // Grouped (one email per member, all their proposals) template used by sendCommitteeEmails.
        if ([SELECT COUNT() FROM EmailTemplate WHERE DeveloperName = 'Committee_Multi_Proposal_Assignment'] == 0) {
            insert new EmailTemplate(
                Name = 'Committee Multi Proposal Assignment Test',
                DeveloperName = 'Committee_Multi_Proposal_Assignment',
                FolderId = UserInfo.getUserId(),
                TemplateType = 'custom',
                Subject = 'Proposal(s) assigned',
                Body = 'Dear {!Committee_Member_Name__c}. {!Reviewer_Assignment_Notice__c} {!Committee_Assignment_Intro__c} {!Committee_Proposal_Rows__c} {!Reviewer_Portal_URL__c}',
                HtmlValue = '<p>Dear {!Committee_Member_Name__c}</p>{!Reviewer_Assignment_Notice__c}<p>{!Committee_Assignment_Intro__c}</p><table>{!Committee_Proposal_Rows__c}</table><a href="{!Reviewer_Portal_URL__c}">Open</a>',
                IsActive = true
            );
        }
    }

    private static Reviewer__c createReviewer(String firstName, String lastName, String typeValue) {
        Reviewer__c reviewer = new Reviewer__c(
            First_Name__c = firstName,
            Last_Name__c = lastName,
            Email_Address__c = firstName.toLowerCase() + '.' + lastName.toLowerCase() + '@example.invalid',
            Reviewer_Type__c = typeValue,
            Is_Active__c = true
        );
        insert reviewer;
        return reviewer;
    }

    private static Proposal__c createProposal(String stage, String keywords) {
        Proposal__c proposal = new Proposal__c(
            Project_Title__c = 'Test Proposal',
            Application_Stages__c = stage,
            Keywords__c = keywords
        );
        insert proposal;
        return proposal;
    }

    private static void createMapping(Id proposalId, Id reviewerId, String stage) {
        insert new Reviewer_Mapping__c(
            Proposal__c = proposalId,
            Reviewer__c = reviewerId,
            Status__c = 'Pending',
            Application_Stages__c = stage
        );
    }

    private static Committee_Member__c createCommitteeMember(
        Yearly_Schemes__c yearlyScheme,
        String firstName,
        String lastName,
        String email,
        String firebaseUid
    ) {
        Committee_Master__c master = new Committee_Master__c(
            First_Name__c = firstName,
            Last_Name__c = lastName,
            Title__c = 'Dr.',
            Email__c = email,
            Firebase_UID__c = firebaseUid
        );
        insert master;

        Committee_Member__c member = new Committee_Member__c(
            Committee_Master__c = master.Id,
            Yearly_Schemes__c = yearlyScheme.Id,
            Type__c = 'DCM'
        );
        insert member;
        return member;
    }

    private static Proposal__c createEmailProposal(Yearly_Schemes__c yearlyScheme) {
        Proposal__c proposal = new Proposal__c(
            Project_Title__c = 'Email test proposal',
            Yearly_Scheme__c = yearlyScheme.Id
        );
        insert proposal;
        return proposal;
    }

    @IsTest
    static void getReviewerContactsFiltersByStageAndMappedState() {
        Proposal__c proposal = createProposal('Prelims', null);
        Reviewer__c mapped = createReviewer('Asha', 'Mapped', 'Ex-Grantee');
        Reviewer__c available = createReviewer('Bala', 'Available', 'Ex-Grantee');
        createReviewer('Peer', 'Only', 'Peer');
        createMapping(proposal.Id, mapped.Id, 'Prelims');

        Test.startTest();
        List<ReviewerController.ReviewerResult> results =
            ReviewerController.getReviewerContacts(proposal.Id);
        Test.stopTest();

        System.assertEquals(2, results.size());
        System.assertEquals(available.Id, results[0].Id, 'Unmapped reviewers sort first.');
        System.assertEquals(false, results[0].isAlreadyMapped);
        System.assertEquals(mapped.Id, results[1].Id);
        System.assertEquals(true, results[1].isAlreadyMapped);
        System.assertEquals('Asha Mapped', results[1].Name);
    }

    @IsTest
    static void getReviewerContactsExcludesUnmatchedKeywords() {
        Proposal__c proposal = createProposal('Full', 'climate, clean energy');
        createReviewer('No', 'KeywordMatch', 'Peer');

        Test.startTest();
        List<ReviewerController.ReviewerResult> results =
            ReviewerController.getReviewerContacts(proposal.Id);
        Test.stopTest();

        System.assertEquals(0, results.size());
    }

    @IsTest
    static void getReviewerContactsMatchesReviewerKeywords() {
        Proposal__c proposal = createProposal('Full', 'Climate Action, clean energy');
        Reviewer__c reviewer = createReviewer('Climate', 'Reviewer', 'Peer');
        Reviewer__c secondReviewer = createReviewer('Energy', 'Reviewer', 'Peer');
        insert new List<Keywords__c>{
            new Keywords__c(Reviewer__c = reviewer.Id, Keyword_Name__c = 'climate'),
            new Keywords__c(Reviewer__c = reviewer.Id, Keyword_Name__c = 'energy'),
            new Keywords__c(Reviewer__c = reviewer.Id, Keyword_Name__c = ' '),
            new Keywords__c(Reviewer__c = secondReviewer.Id, Keyword_Name__c = 'climate')
        };

        List<ReviewerController.ReviewerResult> results =
            ReviewerController.getReviewerContacts(proposal.Id);

        System.assertEquals(2, results.size());
        System.assertEquals(2, results[0].matchCount);
        System.assertEquals('climate, energy', results[0].matchedKeywords);
        System.assertEquals('', results[0].qualifyingDegree);
        System.assertEquals(1, results[1].matchCount);
    }

    @IsTest
    static void reviewerResultComparatorCoversScoreAndNameOrder() {
        ReviewerController.ReviewerResult highScore = new ReviewerController.ReviewerResult();
        highScore.Name = 'Z Reviewer';
        highScore.matchCount = 2;
        highScore.isAlreadyMapped = false;
        ReviewerController.ReviewerResult lowScore = new ReviewerController.ReviewerResult();
        lowScore.Name = 'A Reviewer';
        lowScore.matchCount = 1;
        lowScore.isAlreadyMapped = false;
        ReviewerController.ReviewerResult mapped = new ReviewerController.ReviewerResult();
        mapped.Name = 'Mapped Reviewer';
        mapped.matchCount = 2;
        mapped.isAlreadyMapped = true;
        ReviewerController.ReviewerResult sameScore = new ReviewerController.ReviewerResult();
        sameScore.Name = 'B Reviewer';
        sameScore.matchCount = 1;
        sameScore.isAlreadyMapped = false;

        System.assertEquals(-1, highScore.compareTo(lowScore));
        System.assertEquals(1, lowScore.compareTo(highScore));
        System.assertEquals(-1, lowScore.compareTo(sameScore));
        System.assertEquals(-1, highScore.compareTo(mapped));
    }

    @IsTest
    static void proposalStageAndReviewerCountHandleMissingAndSupportedStages() {
        System.assertEquals(null, ReviewerController.getProposalApplicationStage(null));
        System.assertEquals(0, ReviewerController.getExistingReviewerCount(null));
        System.assertEquals(0, ReviewerController.getReviewerContacts(null).size());

        Proposal__c prelimProposal = createProposal('Prelims', null);
        Reviewer__c prelimReviewer = createReviewer('Ex', 'Grantee', 'Ex-Grantee');
        createMapping(prelimProposal.Id, prelimReviewer.Id, 'Prelims');
        System.assertEquals('Prelims', ReviewerController.getProposalApplicationStage(prelimProposal.Id));
        System.assertEquals(1, ReviewerController.getExistingReviewerCount(prelimProposal.Id));

        Proposal__c fullProposal = createProposal('Full', null);
        Reviewer__c peerReviewer = createReviewer('Full', 'Reviewer', 'Peer');
        createMapping(fullProposal.Id, peerReviewer.Id, 'Full');
        System.assertEquals(1, ReviewerController.getExistingReviewerCount(fullProposal.Id));

        Proposal__c unsupportedProposal = createProposal(null, null);
        System.assertEquals(0, ReviewerController.getExistingReviewerCount(unsupportedProposal.Id));
        Proposal__c deletedProposal = createProposal(null, null);
        Id deletedProposalId = deletedProposal.Id;
        delete deletedProposal;
        System.assertEquals(null, ReviewerController.getProposalApplicationStage(deletedProposalId));
        System.assertEquals(0, ReviewerController.getExistingReviewerCount(deletedProposalId));
    }

    @IsTest
    static void createReviewerMappingsValidatesAndSkipsDuplicates() {
        Proposal__c proposal = createProposal(null, null);
        Reviewer__c reviewer = createReviewer('Test', 'ReviewerMapping', 'Peer');
        Integer exceptions = 0;

        try {
            ReviewerController.createReviewerMappings(null, new List<Id>{ reviewer.Id });
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            ReviewerController.createReviewerMappings(proposal.Id, null);
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        try {
            ReviewerController.createReviewerMappings(proposal.Id, new List<Id>());
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        Proposal__c deletedProposal = createProposal(null, null);
        Id deletedProposalId = deletedProposal.Id;
        delete deletedProposal;
        try {
            ReviewerController.createReviewerMappings(deletedProposalId, new List<Id>{ reviewer.Id });
        } catch (AuraHandledException ex) {
            exceptions++;
        }
        System.assertEquals(4, exceptions);

        ReviewerController.createReviewerMappings(proposal.Id, new List<Id>{ reviewer.Id });
        ReviewerController.createReviewerMappings(proposal.Id, new List<Id>{ reviewer.Id });
        System.assertEquals(
            1,
            [SELECT COUNT() FROM Reviewer_Mapping__c WHERE Proposal__c = :proposal.Id]
        );
    }

    @IsTest
    static void createReviewerMappingsEnforcesStageTypeAndMinimums() {
        Proposal__c prelimProposal = createProposal('Prelims', null);
        Reviewer__c peer = createReviewer('Wrong', 'Type', 'Peer');
        Boolean mismatchThrown = false;
        try {
            ReviewerController.createReviewerMappings(prelimProposal.Id, new List<Id>{ peer.Id });
        } catch (AuraHandledException ex) {
            mismatchThrown = true;
        }
        System.assertEquals(true, mismatchThrown);

        Reviewer__c oneExGrantee = createReviewer('One', 'Reviewer', 'Ex-Grantee');
        Boolean minimumThrown = false;
        try {
            ReviewerController.createReviewerMappings(prelimProposal.Id, new List<Id>{ oneExGrantee.Id });
        } catch (AuraHandledException ex) {
            minimumThrown = true;
        }
        System.assertEquals(true, minimumThrown);

        Proposal__c fullProposal = createProposal('Full', null);
        Reviewer__c wrongExGrantee = createReviewer('Wrong', 'FullType', 'Ex-Grantee');
        Boolean fullMismatchThrown = false;
        try {
            ReviewerController.createReviewerMappings(fullProposal.Id, new List<Id>{ wrongExGrantee.Id });
        } catch (AuraHandledException ex) {
            fullMismatchThrown = true;
        }
        System.assertEquals(true, fullMismatchThrown);

        Reviewer__c onePeer = createReviewer('One', 'Peer', 'Peer');
        Boolean fullMinimumThrown = false;
        try {
            ReviewerController.createReviewerMappings(fullProposal.Id, new List<Id>{ onePeer.Id });
        } catch (AuraHandledException ex) {
            fullMinimumThrown = true;
        }
        System.assertEquals(true, fullMinimumThrown);

        Reviewer__c firstPrelim = createReviewer('Valid', 'PrelimOne', 'Ex-Grantee');
        Reviewer__c secondPrelim = createReviewer('Valid', 'PrelimTwo', 'Ex-Grantee');
        ReviewerController.createReviewerMappings(
            prelimProposal.Id,
            new List<Id>{ firstPrelim.Id, secondPrelim.Id }
        );
        System.assertEquals(
            2,
            [SELECT COUNT() FROM Reviewer_Mapping__c WHERE Proposal__c = :prelimProposal.Id]
        );

        Reviewer__c firstPeer = createReviewer('Valid', 'PeerOne', 'Peer');
        Reviewer__c secondPeer = createReviewer('Valid', 'PeerTwo', 'Peer');
        Reviewer__c thirdPeer = createReviewer('Valid', 'PeerThree', 'Peer');
        ReviewerController.createReviewerMappings(
            fullProposal.Id,
            new List<Id>{ firstPeer.Id, secondPeer.Id, thirdPeer.Id }
        );
        System.assertEquals(
            3,
            [SELECT COUNT() FROM Reviewer_Mapping__c WHERE Proposal__c = :fullProposal.Id]
        );

        List<Reviewer__c> existingPrelimReviewers = new List<Reviewer__c>{
            createReviewer('Existing', 'PrelimOne', 'Ex-Grantee'),
            createReviewer('Existing', 'PrelimTwo', 'Ex-Grantee')
        };
        Proposal__c existingPrelimProposal = createProposal('Prelims', null);
        for (Reviewer__c existingReviewer : existingPrelimReviewers) {
            createMapping(existingPrelimProposal.Id, existingReviewer.Id, 'Prelims');
        }
        ReviewerController.createReviewerMappings(
            existingPrelimProposal.Id,
            new List<Id>{ existingPrelimReviewers[0].Id }
        );
        System.assertEquals(
            2,
            [SELECT COUNT() FROM Reviewer_Mapping__c WHERE Proposal__c = :existingPrelimProposal.Id]
        );

        List<Reviewer__c> existingPeerReviewers = new List<Reviewer__c>{
            createReviewer('Existing', 'PeerOne', 'Peer'),
            createReviewer('Existing', 'PeerTwo', 'Peer'),
            createReviewer('Existing', 'PeerThree', 'Peer')
        };
        Proposal__c existingFullProposal = createProposal('Full', null);
        for (Reviewer__c existingReviewer : existingPeerReviewers) {
            createMapping(existingFullProposal.Id, existingReviewer.Id, 'Full');
        }
        ReviewerController.createReviewerMappings(
            existingFullProposal.Id,
            new List<Id>{ existingPeerReviewers[0].Id }
        );
        System.assertEquals(
            3,
            [SELECT COUNT() FROM Reviewer_Mapping__c WHERE Proposal__c = :existingFullProposal.Id]
        );

    }

    @IsTest
    static void sendCommitteeAssignmentEmailsIgnoresNoTransition() {
        ReviewerController.sendCommitteeAssignmentEmails(null, null);
        ReviewerController.sendCommitteeAssignmentEmails(new List<Proposal__c>(), null);
    }

    @IsTest
    static void sendCommitteeEmailsHandlesEmptyAndSelectedMembers() {
        ReviewerController.sendCommitteeEmails(new Set<Id>(), null);

        Scheme__c scheme = new Scheme__c();
        insert scheme;
        Scheme_Items__c schemeItem = new Scheme_Items__c(Scheme__c = scheme.Id);
        insert schemeItem;
        Yearly_Schemes__c yearlyScheme = new Yearly_Schemes__c(
            Scheme_Items__c = schemeItem.Id,
            Is_Active__c = true
        );
        insert yearlyScheme;

        Committee_Member__c unregistered = createCommitteeMember(
            yearlyScheme, 'New', 'Member', 'new.member@example.com', null
        );
        Committee_Member__c registered = createCommitteeMember(
            yearlyScheme, 'Linked', 'Member', 'linked.member@example.com', 'firebase-uid'
        );
        Committee_Master__c blankMaster = new Committee_Master__c();
        insert blankMaster;
        Committee_Member__c fallbackMember = new Committee_Member__c(
            Committee_Master__c = blankMaster.Id,
            Yearly_Schemes__c = yearlyScheme.Id,
            Type__c = 'DCM'
        );
        insert fallbackMember;
        Proposal__c proposal = createEmailProposal(yearlyScheme);
        Proposal_Committee__c unregisteredAssignment = new Proposal_Committee__c(
            Proposal__c = proposal.Id,
            Committee_Member__c = unregistered.Id,
            Type__c = 'DCM',
            Committee_Reviewer__c = true
        );
        Proposal_Committee__c registeredAssignment = new Proposal_Committee__c(
            Proposal__c = proposal.Id,
            Committee_Member__c = registered.Id,
            Type__c = 'DCM',
            Committee_Reviewer__c = false
        );
        Proposal_Committee__c fallbackAssignment = new Proposal_Committee__c(
            Proposal__c = proposal.Id,
            Committee_Member__c = fallbackMember.Id,
            Type__c = 'DCM',
            Committee_Reviewer__c = false
        );
        insert new List<Proposal_Committee__c>{ unregisteredAssignment, registeredAssignment, fallbackAssignment };

        Proposal__c oldProposal = proposal.clone(true, true, false, false);
        oldProposal.Proposal_Status__c = 'Prelim Review';
        proposal.Proposal_Status__c = 'Committee Review';
        ReviewerController.sendCommitteeAssignmentEmails(new List<Proposal__c>{ proposal }, null);
        ReviewerController.sendCommitteeEmails(new Set<Id>{ proposal.Id }, new Set<Id>());

        Integer emailInvocations;
        Test.startTest();
        ReviewerController.sendCommitteeAssignmentEmails(
            new List<Proposal__c>{ proposal },
            new Map<Id, Proposal__c>{ proposal.Id => oldProposal }
        );
        ReviewerController.sendCommitteeEmails(
            new Set<Id>{ proposal.Id },
            new Set<Id>{ registeredAssignment.Id }
        );
        emailInvocations = Limits.getEmailInvocations();
        Test.stopTest();

        System.assertEquals(2, emailInvocations);
    }
}