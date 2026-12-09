@IsTest
private class CollabReviewerMappingProposalAPITest {
    private static Reviewer_Mapping__c createMapping(String recordType) {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = year.Id,
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordType).getRecordTypeId(),
            Project_Title__c = 'Collab project title',
            Proposed_Research_highlighting_Elements__c = 'Research summary text',
            Summary_of_Non_Specialist_Audience__c = 'Non specialist text'
        );
        insert proposal;
        Reviewer__c reviewer = new Reviewer__c(
            First_Name__c = 'Collab', Last_Name__c = 'Reviewer', Title__c = 'Dr.',
            Email_Address__c = 'collab.reviewer@example.invalid', Is_Active__c = true
        );
        insert reviewer;
        Reviewer_Mapping__c mapping = new Reviewer_Mapping__c(
            Proposal__c = proposal.Id, Reviewer__c = reviewer.Id, Status__c = 'Assigned', Application_Stages__c = 'Full'
        );
        insert mapping;
        return mapping;
    }

    private static CollabReviewerMappingProposalAPI.ResponseWrapper call(String paramName, String paramValue) {
        RestRequest req = new RestRequest();
        req.requestUri = '/services/apexrest/collaborativeReviewerMappingProposal';
        req.httpMethod = 'GET';
        if (paramName != null) {
            req.params.put(paramName, paramValue);
        }
        RestContext.request = req;
        RestContext.response = new RestResponse();
        return CollabReviewerMappingProposalAPI.getProposalByReviewerMapping();
    }

    @IsTest static void returnsProjectSummaryFieldsForEveryCollaborativeScheme() {
        for (String recordType : new List<String>{
            'Multi_institutional_Collaborative_Grants_MCG', 'Catalytic_Collaborative_Grants_CCG', 'Career_Development_Grants_CDG'
        }) {
            Reviewer_Mapping__c mapping = createMapping(recordType);
            CollabReviewerMappingProposalAPI.ResponseWrapper response = call('reviewerMappingId', mapping.Id);
            System.assertEquals(true, response.success, recordType);
            System.assertEquals(mapping.Id, response.reviewerMappingId);
            System.assertEquals('Collab project title', response.proposal.projectTitle, recordType);
            System.assertEquals('Research summary text', response.proposal.researchSummary, recordType);
            System.assertEquals('Non specialist text', response.proposal.nonSpecialistSummary, recordType);
        }
    }

    @IsTest static void returnsApplicantAndParticipantsForMappingAndApaLookups() {
        Reviewer_Mapping__c mapping = createMapping('Multi_institutional_Collaborative_Grants_MCG');
        Id proposalId = [SELECT Proposal__c FROM Reviewer_Mapping__c WHERE Id = :mapping.Id].Proposal__c;
        Account host = new Account(Name = 'Collab Summary Host');
        insert host;
        Contact applicant = new Contact(LastName = 'CollabApplicant', AccountId = host.Id, Salutation = 'Dr.');
        Contact sponsor = new Contact(LastName = 'CollabSponsor', AccountId = host.Id);
        insert new List<Contact>{ applicant, sponsor };
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposalId, Contact__c = applicant.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'
        );
        insert apa;
        insert new Proposal_Participant_Association__c(
            Proposal__c = proposalId, Participant__c = sponsor.Id, Roles__c = 'Sponsor', Notify_through_Email__c = false
        );

        CollabReviewerMappingProposalAPI.ResponseWrapper byMapping = call('reviewerMappingId', mapping.Id);
        System.assertEquals('Dr. CollabApplicant', byMapping.applicantContact.name);
        System.assertEquals('Collab Summary Host', byMapping.applicantContact.accountName);
        System.assertEquals(1, byMapping.proposalParticipants.size());
        System.assertEquals('Sponsor', byMapping.proposalParticipants[0].role);

        CollabReviewerMappingProposalAPI.ResponseWrapper byApa = call('apaId', apa.Id);
        System.assertEquals(true, byApa.success);
        System.assertEquals('Research summary text', byApa.proposal.researchSummary);
        System.assertEquals('Non specialist text', byApa.proposal.nonSpecialistSummary);
        System.assertEquals('Dr. CollabApplicant', byApa.applicantContact.name);
    }

    @IsTest static void rejectsMissingOrUnknownIds() {
        System.assertEquals(false, call(null, null).success);

        Reviewer_Mapping__c mapping = createMapping('Catalytic_Collaborative_Grants_CCG');
        Id deletedMappingId = mapping.Id;
        delete mapping;
        System.assertEquals(false, call('reviewerMappingId', deletedMappingId).success);
        System.assertEquals(false, call('apaId', '001000000000000AAA').success);
    }
}