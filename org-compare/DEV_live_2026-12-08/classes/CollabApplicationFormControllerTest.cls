@IsTest
private class CollabApplicationFormControllerTest {

    private static Proposal__c createProposal(String recordTypeDeveloperName) {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = scheme.Id,
            Application_Stages__c = 'Full',
            Project_Title__c = 'Collaborative project',
            Proposed_Research_highlighting_Elements__c = '<p>Research summary</p>',
            Summary_of_Non_Specialist_Audience__c = '<p>Plain summary</p>',
            Keywords__c = 'alpha, beta ,, gamma'
        );
        if (recordTypeDeveloperName != null) {
            proposal.RecordTypeId = Schema.SObjectType.Proposal__c
                .getRecordTypeInfosByDeveloperName()
                .get(recordTypeDeveloperName)
                .getRecordTypeId();
        }
        insert proposal;
        return proposal;
    }

    @IsTest
    static void returnsProjectSummaryForCollaborativeProposal() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');

        Test.startTest();
        CollaborativeApplicationFormController.ProjectSummaryWrapper result =
            CollaborativeApplicationFormController.getProjectSummary(proposal.Id);
        Test.stopTest();

        System.assertEquals('Collaborative project', result.projectTitle);
        System.assertEquals('<p>Research summary</p>', result.researchSummary);
        System.assertEquals('<p>Plain summary</p>', result.nonSpecialistSummary);
        System.assertEquals(new List<String>{ 'alpha', 'beta', 'gamma' }, result.keywords);
        System.assertEquals('Multi_institutional_Collaborative_Grants_MCG', result.recordTypeDeveloperName);
    }

    @IsTest
    static void rejectsNonCollaborativeProposal() {
        Proposal__c proposal = createProposal('Early_Career_Fellowship_Basic_ECF');
        try {
            CollaborativeApplicationFormController.getProjectSummary(proposal.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void requiresProposalId() {
        try {
            CollaborativeApplicationFormController.getProjectSummary(null);
            System.assert(false, 'Expected an exception for a blank proposal Id.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsResearchProposalWithCategorisedAttachments() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        proposal.Background_And_Rationale__c = '<p>Background</p>';
        proposal.Aims_and_Hypotheses__c = '<p>Aims</p>';
        proposal.Research_Plan__c = '<p>Plan</p>';
        proposal.Innovation__c = '<p>Innovation</p>';
        proposal.References__c = '<p>Refs</p>';
        proposal.AI_tools_used__c = '<p>AI</p>';
        update proposal;

        String base = 'https://bucket.s3.amazonaws.com/';
        insert new List<User_Documents__c>{
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'MCG Research: Schematic overview',
                Document_Link__c = base + 'mcg-research-schematic/0dc2e47a-5e26-453e-8fc7-fe26bbf34eb3_scheme.png'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'proof.pdf',
                Document_Link__c = base + 'mcg-research-proof/x_proof.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'figs.pdf',
                Document_Link__c = base + 'mcg-research-figures/x_figs.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'MCG Final: Equipment quotation',
                Document_Link__c = base + 'mcg-final-equipment/x_quote.pdf')
        };

        CollaborativeApplicationFormController.ResearchProposalWrapper result =
            CollaborativeApplicationFormController.getResearchProposal(proposal.Id);

        System.assertEquals('<p>Background</p>', result.background);
        System.assertEquals('<p>AI</p>', result.aiToolsUsed);
        System.assertEquals(1, result.schematic.size());
        System.assertEquals('scheme.png', result.schematic[0].name);
        System.assertEquals(1, result.proofOfConcept.size());
        System.assertEquals('proof.pdf', result.proofOfConcept[0].name);
        System.assertEquals(1, result.figures.size());
    }

    @IsTest
    static void researchProposalRejectsNonCollaborativeProposal() {
        Proposal__c proposal = createProposal('Early_Career_Fellowship_Basic_ECF');
        try {
            CollaborativeApplicationFormController.getResearchProposal(proposal.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsTeamAndInvestigatorCvs() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        Account institute = new Account(Name = 'Test Institute');
        insert institute;
        Contact leadContact = new Contact(FirstName = 'Lead', LastName = 'Pi', Email = 'lead.pi@example.invalid', AccountId = institute.Id);
        Contact otherContact = new Contact(FirstName = 'Other', LastName = 'Pi', Email = 'other.pi@example.invalid', AccountId = institute.Id);
        insert new List<Contact>{ leadContact, otherContact };

        Applicant_Proposal_Association__c leadApa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = leadContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
            CV_Completed__c = true, Declaration_Status__c = 'Complete', Research_Experience__c = '<p>Experience</p>'
        );
        Applicant_Proposal_Association__c otherApa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = otherContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI'
        );
        insert new List<Applicant_Proposal_Association__c>{ leadApa, otherApa };

        // Lead has an application-level work row; the other PI only has a reusable Contact-level one.
        insert new List<Employment_Details__c>{
            new Employment_Details__c(Applicant_Proposal_Association__c = leadApa.Id, Contact__c = leadContact.Id, Position__c = 'Professor', Organisation__c = 'Test Institute'),
            new Employment_Details__c(Contact__c = otherContact.Id, Position__c = 'Fellow', Organisation__c = 'Other Institute')
        };
        insert new Publications__c(Applicant_Proposal_Association__c = leadApa.Id, Contact__c = leadContact.Id, Title__c = 'A paper');
        insert new Patents__c(Applicant_Proposal_Association__c = leadApa.Id, Contact__c = leadContact.Id, Title__c = 'A patent');
        insert new Existing_Grants__c(Applicant_Proposal_Association__c = leadApa.Id, Contact__c = leadContact.Id, Title__c = 'A grant', Total_Award_Amount__c = 100);

        List<CollaborativeApplicationFormController.TeamMemberWrapper> profiles =
            CollaborativeApplicationFormController.getInvestigatorProfiles(proposal.Id);
        System.assertEquals(2, profiles.size());
        System.assertEquals('lead', profiles[0].role);
        System.assertEquals('Complete', profiles[0].declarationStatus);
        System.assertEquals('pi', profiles[1].role);
        System.assertEquals('Pending', profiles[1].declarationStatus);
        System.assertEquals('Test Institute', profiles[0].institution);
        System.assertEquals('Complete', profiles[0].cvStatus);
        System.assertEquals(1, profiles[0].work.size());
        System.assertEquals('Professor', profiles[0].work[0].position);
        System.assertEquals(1, profiles[0].publications.size());
        System.assertEquals(1, profiles[0].patents.size());
        System.assertEquals(1, profiles[0].grants.size());
        System.assertEquals('Not Started', profiles[1].cvStatus);
        System.assertEquals(1, profiles[1].work.size(), 'Contact-level rows are the fallback.');
        System.assertEquals('Fellow', profiles[1].work[0].position);
    }

    @IsTest
    static void returnsReviewersDocumentsAndDeclarations() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        proposal.Want_Restricted_Reviewer__c = true;
        update proposal;
        insert new List<Suggested_Reviewer__c>{
            new Suggested_Reviewer__c(Proposal__c = proposal.Id, Type__c = 'Suggest', SL_No__c = 2, Full_Name__c = 'Second'),
            new Suggested_Reviewer__c(Proposal__c = proposal.Id, Type__c = 'Suggest', SL_No__c = 1, Full_Name__c = 'First', Email__c = 'first@example.invalid'),
            new Suggested_Reviewer__c(Proposal__c = proposal.Id, Type__c = 'Restrict', SL_No__c = 1, Full_Name__c = 'Blocked', Reason__c = 'Conflict')
        };

        CollaborativeApplicationFormController.ReviewersWrapper reviewers = CollaborativeApplicationFormController.getReviewers(proposal.Id);
        System.assertEquals(true, reviewers.wantsRestricted);
        System.assertEquals(2, reviewers.potential.size());
        System.assertEquals('First', reviewers.potential[0].name, 'Ordered by serial number.');
        System.assertEquals(1, reviewers.restricted.size());
        System.assertEquals('Conflict', reviewers.restricted[0].reason);

        String base = 'https://bucket.s3.amazonaws.com/';
        insert new List<User_Documents__c>{
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full', User_Document_Name__c = 'MCG Final: Equipment quotation',
                Document_Link__c = base + 'mcg-final-equipment/0dc2e47a-5e26-453e-8fc7-fe26bbf34eb3_quote.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full', User_Document_Name__c = 'other',
                Document_Link__c = base + 'mcg-final-consent/x_consent.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full', User_Document_Name__c = 'Unrelated',
                Document_Link__c = base + 'somewhere/x_other.pdf')
        };
        CollaborativeApplicationFormController.FinalDocumentsWrapper documents = CollaborativeApplicationFormController.getFinalDocuments(proposal.Id);
        System.assertEquals(1, documents.equipment.size());
        System.assertEquals('quote.pdf', documents.equipment[0].name);
        System.assertEquals(1, documents.consent.size(), 'Matched by folder when the name differs.');
        System.assertEquals(0, documents.salary.size());
        System.assertEquals(0, documents.collaborator.size());

        Contact piContact = new Contact(FirstName = 'Decl', LastName = 'Pi', Email = 'decl.pi@example.invalid');
        insert piContact;
        insert new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = piContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
            Risk_Identified__c = 'No', Conflicts_of_interest__c = 'Consultancies;Equity holdings', Declaration_Status__c = 'Complete',
            Declaration_Completed_At__c = Datetime.now(), Declaration_1__c = true, Declaration_3__c = true);
        List<CollaborativeApplicationFormController.DeclarationWrapper> declarations = CollaborativeApplicationFormController.getDeclarations(proposal.Id);
        System.assertEquals(1, declarations.size());
        System.assertEquals('lead', declarations[0].piRole);
        System.assertEquals('No', declarations[0].risk);
        // A multipicklist is returned in the picklist's own order, so compare as a set.
        System.assertEquals(2, declarations[0].interests.size());
        System.assert(new Set<String>(declarations[0].interests).contains('Consultancies'));
        System.assert(String.join(declarations[0].interests, '|').containsIgnoreCase('Equity'));
        System.assertEquals('Complete', declarations[0].status);
        System.assertEquals(5, declarations[0].terms.size());
        System.assertEquals(true, declarations[0].terms[0]);
        System.assertEquals(false, declarations[0].terms[2]);
        System.assertEquals(true, declarations[0].terms[4], 'Last item is Declaration_3__c.');

        Proposal__c fellowship = createProposal('Early_Career_Fellowship_Basic_ECF');
        try {
            CollaborativeApplicationFormController.getReviewers(fellowship.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsOtherRolesAndCollaboration() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        Account institute = new Account(Name = 'Roles Institute');
        insert institute;
        Contact piContact = new Contact(FirstName = 'Roles', LastName = 'Pi', Email = 'roles.pi@example.invalid', AccountId = institute.Id);
        Contact altContact = new Contact(FirstName = 'Roles', LastName = 'Alternate', Email = 'roles.alt@example.invalid', AccountId = institute.Id);
        Contact sponsorContact = new Contact(FirstName = 'Roles', LastName = 'Sponsor', Email = 'roles.sponsor@example.invalid', AccountId = institute.Id);
        insert new List<Contact>{ piContact, altContact, sponsorContact };
        Applicant_Proposal_Association__c piApa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = piContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI');
        insert piApa;
        insert new Proposal_Participant_Association__c(Proposal__c = proposal.Id, Participant__c = sponsorContact.Id, Roles__c = 'Sponsor',
            Document_URL_for_Full__c = 'https://example.com/sponsor.pdf');
        insert new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Alternate PI', Applicant_Proposal_Association__c = piApa.Id,
            Contact__c = altContact.Id, Has_Three_Years_Experience__c = true, Notify_through_Email__c = true,
            Email__c = 'roles.alt@example.invalid');

        CollaborativeApplicationFormController.OtherRolesWrapper roles = CollaborativeApplicationFormController.getOtherRoles(proposal.Id);
        System.assertEquals(1, roles.sponsors.size());
        System.assertEquals('Roles Sponsor', roles.sponsors[0].name);
        System.assertEquals('Roles Institute', roles.sponsors[0].institution);
        System.assertEquals(false, roles.sponsors[0].notifyRequested);
        System.assertEquals('https://example.com/sponsor.pdf', roles.sponsors[0].documentUrl);
        System.assertEquals(1, roles.alternates.size());
        System.assertEquals('lead', roles.alternates[0].piRole);
        System.assertEquals('Roles Alternate', roles.alternates[0].alternateName);
        System.assertEquals(true, roles.alternates[0].hasThreeYearsExperience);
        System.assertEquals(true, roles.alternates[0].notified);

        // Collaboration: the checkbox is ticked for Yes and unticked for No.
        System.assertEquals(false, CollaborativeApplicationFormController.getCollaboration(proposal.Id).collaborates);
        proposal.Scientific_Medical_Academic_colleagues__c = true;
        update proposal;
        System.assertEquals(true, CollaborativeApplicationFormController.getCollaboration(proposal.Id).collaborates);
        Additional_Partcipant__c collaborator = new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Collaborator', First_Name__c = 'Col', Last_Name__c = 'Laborator',
            Email__c = 'col@example.invalid', Extent_and_nature_of_collaboration__c = 'Extent', Will_the_collaboration_require_MTA__c = 'MTA yes');
        insert collaborator;
        insert new User_Documents__c(Additional_Partcipant__c = collaborator.Id, User_Document_Name__c = 'Collaboration letter',
            Document_Link__c = 'https://example.com/collaborator.pdf', Upload_Status__c = 'Submitted/Uploaded');
        CollaborativeApplicationFormController.CollaborationWrapper collaboration = CollaborativeApplicationFormController.getCollaboration(proposal.Id);
        System.assertEquals(1, collaboration.collaborators.size());
        System.assertEquals('Extent', collaboration.collaborators[0].extentOfCollaboration);
        System.assertEquals('MTA yes', collaboration.collaborators[0].mtaRequired);
        System.assertEquals('https://example.com/collaborator.pdf', collaboration.collaborators[0].documentUrl);

        proposal.Scientific_Medical_Academic_colleagues__c = false;
        update proposal;
        System.assertEquals(false, CollaborativeApplicationFormController.getCollaboration(proposal.Id).collaborates);

        Proposal__c fellowship = createProposal('Early_Career_Fellowship_Basic_ECF');
        try {
            CollaborativeApplicationFormController.getOtherRoles(fellowship.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        try {
            CollaborativeApplicationFormController.getCollaboration(fellowship.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsDataManagementDisseminationAndGovernance() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        proposal.Data_Management_Plan__c = '<p>Plan</p>';
        proposal.Intellectual_Property_Commercial__c = '<p>IP</p>';
        proposal.Policy_Practice_Engagement__c = '<p>Policy</p>';
        proposal.Conferences_Academic_Presentations__c = '<p>Conf</p>';
        proposal.Dissemination_Knowledge_Society__c = '<p>Society</p>';
        proposal.Programme_Coordination__c = '<p>Coord</p>';
        proposal.External_Advisory_Commitee__c = '<p>RAC</p>';
        proposal.Inclusivity_Resource_Sharing_Plan__c = '<p>Include</p>';
        update proposal;

        insert new List<Additional_Partcipant__c>{
            new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Programme Coordinator', First_Name__c = 'Cora',
                Last_Name__c = 'Dinator', Email__c = 'cora@example.invalid', Notify_through_Email__c = true),
            new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Research Advisory Committee', First_Name__c = 'Rac',
                Last_Name__c = 'One', Email__c = 'rac1@example.invalid'),
            new Additional_Partcipant__c(Proposal__c = proposal.Id, Roles__c = 'Research Advisory Committee', First_Name__c = 'Rac',
                Last_Name__c = 'Two', Email__c = 'rac2@example.invalid')
        };

        System.assertEquals('<p>Plan</p>', CollaborativeApplicationFormController.getDataManagementPlan(proposal.Id));

        CollaborativeApplicationFormController.DisseminationWrapper dissemination =
            CollaborativeApplicationFormController.getDisseminationPlans(proposal.Id);
        System.assertEquals('<p>IP</p>', dissemination.intellectualProperty);
        System.assertEquals('<p>Policy</p>', dissemination.policyEngagement);
        System.assertEquals('<p>Conf</p>', dissemination.conferences);
        System.assertEquals('<p>Society</p>', dissemination.knowledgeToSociety);

        CollaborativeApplicationFormController.GovernanceWrapper governance =
            CollaborativeApplicationFormController.getGovernance(proposal.Id);
        System.assertEquals('<p>Coord</p>', governance.coordinatorNarrative);
        System.assertEquals('<p>RAC</p>', governance.racNarrative);
        System.assertEquals('<p>Include</p>', governance.inclusivityNarrative);
        System.assertEquals(1, governance.coordinators.size());
        System.assertEquals('Cora', governance.coordinators[0].firstName);
        System.assertEquals(true, governance.coordinators[0].notified);
        System.assertEquals(2, governance.racMembers.size());
        System.assertEquals('Two', governance.racMembers[1].lastName);

        Proposal__c fellowship = createProposal('Early_Career_Fellowship_Basic_ECF');
        try {
            CollaborativeApplicationFormController.getDataManagementPlan(fellowship.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        try {
            CollaborativeApplicationFormController.getGovernance(fellowship.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsAnimalExperimentDetails() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        System.assertEquals(false, CollaborativeApplicationFormController.getAnimalExperiments(proposal.Id).hasRecord);

        Animals__c animal = new Animals__c(
            Proposal__c = proposal.Id,
            My_Proposal_Involves__c = 'The use of animals;The use of non-human stem cells',
            Species_used__c = 'Rodents;Other Animals',
            Other_Animal_Names_to_be_Used__c = 'Zebrafish',
            Proposal_Carried_out_on_animals__c = true,
            CCSEA_registration_number__c = '<p>CCSEA-123</p>'
        );
        insert animal;
        insert new Animal_Species__c(Animals__c = animal.Id, Animal_Species__c = 'Mouse', Animal_Strain__c = 'C57', Group__c = 'Control',
            Experiment_Title__c = 'Exp 1', No_of_Animals__c = 12);

        CollaborativeApplicationFormController.AnimalExperimentsWrapper result =
            CollaborativeApplicationFormController.getAnimalExperiments(proposal.Id);

        System.assertEquals(true, result.hasRecord);
        System.assertEquals('Yes', result.workToggle);
        System.assertEquals(true, result.involvesAnimals);
        System.assertEquals(false, result.involvesAnimalTissue);
        System.assertEquals(true, result.involvesStemCells);
        System.assertEquals('Yes', result.formalApproval);
        System.assertEquals(new List<String>{ 'Rodents', 'Other Animals' }, result.species);
        System.assertEquals('Zebrafish', result.otherAnimalNames);
        System.assertEquals('<p>CCSEA-123</p>', result.answers.get('CCSEA_registration_number__c'));
        System.assertEquals(1, result.rows.size());
        System.assertEquals('Mouse', result.rows[0].species);
        System.assertEquals('Control', result.rows[0].animalGroup);
        System.assertEquals(12, result.rows[0].count);

        try {
            CollaborativeApplicationFormController.getAnimalExperiments(createProposal('Early_Career_Fellowship_Basic_ECF').Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsBudgetForLeadInvestigator() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        System.assertEquals(null, CollaborativeApplicationFormController.getBudget(proposal.Id).leadAssociationId,
            'No team yet - nothing to read.');

        Account institute = new Account(Name = 'Budget Institute');
        insert institute;
        Contact leadContact = new Contact(FirstName = 'Budget', LastName = 'Lead', Email = 'budget.lead@example.invalid', AccountId = institute.Id);
        Contact otherContact = new Contact(FirstName = 'Budget', LastName = 'Other', Email = 'budget.other@example.invalid', AccountId = institute.Id);
        insert new List<Contact>{ otherContact, leadContact };
        Applicant_Proposal_Association__c otherApa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = otherContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI');
        Applicant_Proposal_Association__c leadApa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = leadContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
            Personal_Salary_Year1__c = 1000, Personal_Support_Justification__c = '<p>PI just</p>',
            Staff_and_Salary_Justification__c = '<p>Staff just</p>',
            Travel_to_Meetings_Cost__c = 5000, Travel_to_Meetings_Year__c = '2');
        insert new List<Applicant_Proposal_Association__c>{ otherApa, leadApa };

        Map<String, Schema.RecordTypeInfo> staffTypes = Schema.SObjectType.Staff_Budget__c.getRecordTypeInfosByDeveloperName();
        insert new List<Staff_Budget__c>{
            new Staff_Budget__c(Applicant_Proposal_Association__c = leadApa.Id, RecordTypeId = staffTypes.get('Staff').getRecordTypeId(),
                Job_Title__c = 'Technician', Year_1__c = 100),
            new Staff_Budget__c(Applicant_Proposal_Association__c = leadApa.Id, RecordTypeId = staffTypes.get('Materials_and_Consumables').getRecordTypeId(),
                Material_Name__c = 'Reagents', Year_2__c = 200),
            new Staff_Budget__c(Applicant_Proposal_Association__c = leadApa.Id, RecordTypeId = staffTypes.get('Access_Charges').getRecordTypeId(),
                Material_Name__c = 'Facility', Year_3__c = 300)
        };
        insert new Training_Budget__c(Applicant_Proposal_Association__c = leadApa.Id, Training_Type__c = 'Internship',
            Number_of_Participants__c = 4, Location_Host_Institution__c = 'Lab', Duration_in_Months__c = 6, Year_of_Grant__c = '1', Total_Cost__c = 400);
        insert new Equipment__c(Applicant_Proposal_Association__c = leadApa.Id, Equipment_Name__c = 'Centrifuge', Quantity__c = 2, Cost_per_Item__c = 50);
        insert new Miscellaneous__c(Applicant_Proposal_Association__c = leadApa.Id, Cost_Description__c = 'Misc', Year_1_Cost__c = 10);

        Animals__c animal = new Animals__c(Proposal__c = proposal.Id, Animal_Purchase_Cost_Justification__c = '<p>Buy</p>');
        insert animal;
        insert new Animal_Species__c(Animals__c = animal.Id, Animal_Species__c = 'Mouse', No_of_Animals__c = 10, Purchase_cost_per_animal__c = 5);
        insert new Animal_Associated_costs__c(Animals__c = animal.Id, Cost_Description__c = 'Cages', Year_1_Cost__c = 70);

        CollaborativeApplicationFormController.BudgetWrapper budget = CollaborativeApplicationFormController.getBudget(proposal.Id);

        System.assertEquals(leadApa.Id, budget.leadAssociationId);
        System.assertEquals(1, budget.piSalaries.size(), 'Only investigators with salary amounts are listed.');
        System.assertEquals(1000, budget.piSalaries[0].years[0]);
        System.assertEquals('<p>PI just</p>', budget.piJustification);
        System.assertEquals(1, budget.staff.size());
        System.assertEquals('Technician', budget.staff[0].label);
        System.assertEquals(100, budget.staff[0].years[0]);
        System.assertEquals('Reagents', budget.materials[0].label);
        System.assertEquals(200, budget.materials[0].years[1]);
        System.assertEquals('Facility', budget.accessCharges[0].label);
        System.assertEquals(1, budget.internships.size());
        System.assertEquals(0, budget.facultyTraining.size());
        System.assertEquals(1, budget.equipment.size());
        System.assertEquals(1, budget.miscellaneous.size());
        System.assertEquals('2', budget.travelYear);
        System.assertEquals(5000, budget.travelCost);
        System.assertEquals(1, budget.animalCosts.size());
        System.assertEquals(5, budget.animalCosts[0].purchaseCost);
        System.assertEquals(1, budget.animalAssociatedCosts.size());
        System.assertEquals('<p>Buy</p>', budget.animalPurchaseJustification);
        System.assertEquals(5, budget.flexibleYears.size());

        try {
            CollaborativeApplicationFormController.getBudget(createProposal('Early_Career_Fellowship_Basic_ECF').Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsProgrammeIntegrationWithLeadFirst() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        proposal.Collaboration__c = '<p>Collab</p>';
        proposal.Institutional_Support__c = '<p>Support</p>';
        proposal.Team_Structure_Management__c = '<p>Team</p>';
        proposal.Lead_PI_Experience__c = '<p>Lead</p>';
        proposal.Risks_Mitigation__c = '<p>Risks</p>';
        update proposal;

        Contact piContact = new Contact(FirstName = 'Team', LastName = 'Pi', Email = 'team.pi@example.invalid');
        Contact leadContact = new Contact(FirstName = 'Team', LastName = 'Lead', Email = 'team.lead@example.invalid');
        insert new List<Contact>{ piContact, leadContact };
        // The Team PI is created first, so lead-first ordering must come from the role.
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = piContact.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team PI', Role_in_the_Project__c = '<p>Does work</p>', Proposed_Hours_Week__c = 10),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = leadContact.Id, Type__c = 'Applicant',
                PI_Role__c = 'Team Lead PI', Link_to_Objectives__c = '<p>Aim 1</p>')
        };

        CollaborativeApplicationFormController.ProgrammeIntegrationWrapper result =
            CollaborativeApplicationFormController.getProgrammeIntegration(proposal.Id);

        System.assertEquals('<p>Collab</p>', result.collaboration);
        System.assertEquals('<p>Risks</p>', result.riskMitigation);
        System.assertEquals(2, result.investigators.size());
        System.assertEquals('Team Lead PI', result.investigators[0].typeLabel);
        System.assertEquals('<p>Aim 1</p>', result.investigators[0].objectives);
        System.assertEquals('Team PI', result.investigators[1].typeLabel);
        System.assertEquals(10, result.investigators[1].hours);

        try {
            CollaborativeApplicationFormController.getProgrammeIntegration(createProposal('Early_Career_Fellowship_Basic_ECF').Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void humanParticipantsDefaultsWhenNoDetailsSaved() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        System.assertEquals(true, CollaborativeApplicationFormController.getHumanParticipants(proposal.Id).hasHumanElement,
            'Unanswered counts as Yes, like the applicant portal.');

        proposal.Includes_Human_Participants_Stem_Cells__c = 'No';
        update proposal;
        CollaborativeApplicationFormController.HumanParticipantsWrapper result =
            CollaborativeApplicationFormController.getHumanParticipants(proposal.Id);
        System.assertEquals(false, result.hasHumanElement);
        System.assertEquals(false, result.hasDetails);
    }

    @IsTest
    static void returnsHumanParticipantDetailsAndLatestDocuments() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        proposal.Includes_Human_Participants_Stem_Cells__c = 'Yes';
        update proposal;

        Human__c human = new Human__c(
            Proposal__c = proposal.Id,
            My_Project_Involve__c = 'Human Participants;Biological Samples',
            Size_cal_including_statiscal_analysis__c = 'n = 100',
            Age_Minimum__c = 18,
            Age_Maximum__c = 65,
            Biological_samples_nature_of_experimnt__c = 'Blood draws',
            Project_will_any_hospital_clinical_facil__c = 'My research does not require hospital/clinic facility.',
            Require_Consent_from_study_population__c = true
        );
        insert human;

        String base = 'https://bucket.s3.amazonaws.com/human-documents/';
        insert new List<User_Documents__c>{
            new User_Documents__c(Human__c = human.Id, Stages__c = 'Full', User_Document_Name__c = 'Consent Attachment',
                Document_Link__c = base + '0dc2e47a-5e26-453e-8fc7-fe26bbf34eb3_consent.pdf'),
            new User_Documents__c(Human__c = human.Id, Stages__c = 'Full', User_Document_Name__c = 'Clinical Collaborator Letter',
                Document_Link__c = base + '0dc2e47a-5e26-453e-8fc7-fe26bbf34eb3_letter.pdf')
        };

        CollaborativeApplicationFormController.HumanParticipantsWrapper result =
            CollaborativeApplicationFormController.getHumanParticipants(proposal.Id);

        System.assertEquals(true, result.hasHumanElement);
        System.assertEquals(true, result.hasDetails);
        System.assertEquals(true, result.involvesHumanParticipants);
        System.assertEquals(true, result.involvesBiologicalSamples);
        System.assertEquals(false, result.involvesStemCells);
        System.assertEquals(false, result.involvesPersonalData);
        System.assertEquals('n = 100', result.sampleSize);
        System.assertEquals(18, result.ageMin);
        System.assertEquals(65, result.ageMax);
        System.assertEquals(true, result.requiresConsent);
        System.assertEquals('consent.pdf', result.consentDocument.name);
        System.assertEquals('letter.pdf', result.collaboratorLetter.name);

        try {
            CollaborativeApplicationFormController.getHumanParticipants(createProposal('Early_Career_Fellowship_Basic_ECF').Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsMilestonesInCreationOrder() {
        Proposal__c proposal = createProposal('Multi_institutional_Collaborative_Grants_MCG');
        insert new Project_Milestone__c(
            Proposal__c = proposal.Id,
            Milestone__c = 'Recruit staff',
            Deliverables_mapped_to_the_objective__c = '<p>Hired</p>',
            Start_Date__c = Date.newInstance(2027, 1, 1),
            End_Date__c = Date.newInstance(2027, 6, 30),
            Location_Expected_to_Deliver_Milestone__c = 'IIT Delhi'
        );

        List<CollaborativeApplicationFormController.MilestoneWrapper> result =
            CollaborativeApplicationFormController.getMilestones(proposal.Id);

        System.assertEquals(1, result.size());
        System.assertEquals('Recruit staff', result[0].milestone);
        System.assertEquals('<p>Hired</p>', result[0].deliverable);
        System.assertEquals(Date.newInstance(2027, 1, 1), result[0].startDate);
        System.assertEquals(Date.newInstance(2027, 6, 30), result[0].endDate);
        System.assertEquals('IIT Delhi', result[0].location);

        try {
            CollaborativeApplicationFormController.getMilestones(createProposal('Early_Career_Fellowship_Basic_ECF').Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void returnsCcgResearchProposalWithCcgAttachments() {
        Proposal__c proposal = createProposal('Catalytic_Collaborative_Grants_CCG');
        proposal.Background_And_Rationale__c = '<p>Background</p>';
        proposal.Aims_and_Hypotheses__c = '<p>Aims</p>';
        proposal.Research_Plan__c = '<p>Plan</p>';
        proposal.Study_elements_as_applicable__c = '<p>Study</p>';
        proposal.Impact__c = '<p>Outcomes</p>';
        proposal.Funding_Transition_Plan__c = '<p>Transition</p>';
        update proposal;

        String base = 'https://bucket.s3.amazonaws.com/';
        insert new List<User_Documents__c>{
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CCG Research: Schematic overview',
                Document_Link__c = base + 'ccg-research-schematic/0dc2e47a-5e26-453e-8fc7-fe26bbf34eb3_scheme.png'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                Document_Link__c = base + 'ccg-research-proof/x_proof.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                Document_Link__c = base + 'ccg-research-figures/x_figs.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                Document_Link__c = base + 'mcg-research-figures/x_other.pdf')
        };

        CollaborativeApplicationFormController.CcgResearchProposalWrapper result =
            CollaborativeApplicationFormController.getCcgResearchProposal(proposal.Id);
        System.assertEquals('<p>Study</p>', result.studyElements);
        System.assertEquals('<p>Outcomes</p>', result.expectedOutcomes);
        System.assertEquals('<p>Transition</p>', result.fundingTransition);
        System.assertEquals(1, result.schematic.size());
        System.assertEquals('scheme.png', result.schematic[0].name);
        System.assertEquals(1, result.proofOfConcept.size());
        System.assertEquals(1, result.figures.size());
    }

    @IsTest
    static void returnsEngagementOutputAndRiskMitigation() {
        Proposal__c proposal = createProposal('Catalytic_Collaborative_Grants_CCG');
        proposal.Collaboration__c = '<p>Structure</p>';
        proposal.Team_Structure_Management__c = '<p>Coordination</p>';
        proposal.Co_Investigator_Expertise__c = '<p>Expertise</p>';
        proposal.Collaborative_Resource_Sharing__c = '<p>Resources</p>';
        proposal.Investigator_Time_Commitment__c = '<p>Time</p>';
        proposal.Projection_of_publications__c = '<p>Pubs</p>';
        proposal.Conferences_Academic_Presentations__c = '<p>Conf</p>';
        proposal.Policy_Practice_Engagement__c = '<p>Policy</p>';
        proposal.Intellectual_Property_Commercial__c = '<p>Impact</p>';
        proposal.Dissemination_Knowledge_Society__c = '<p>Society</p>';
        proposal.Risks_Mitigation__c = '<p>Risk</p>';
        update proposal;

        CollaborativeApplicationFormController.CollaborativeEngagementWrapper engagement =
            CollaborativeApplicationFormController.getCollaborativeEngagement(proposal.Id);
        System.assertEquals('<p>Structure</p>', engagement.structure);
        System.assertEquals('<p>Coordination</p>', engagement.coordination);
        System.assertEquals('<p>Expertise</p>', engagement.expertise);
        System.assertEquals('<p>Resources</p>', engagement.resources);
        System.assertEquals('<p>Time</p>', engagement.timeCommitment);

        CollaborativeApplicationFormController.OutputDisseminationWrapper output =
            CollaborativeApplicationFormController.getOutputDissemination(proposal.Id);
        System.assertEquals('<p>Pubs</p>', output.publications);
        System.assertEquals('<p>Conf</p>', output.conferences);
        System.assertEquals('<p>Policy</p>', output.policy);
        System.assertEquals('<p>Impact</p>', output.strategicImpact);
        System.assertEquals('<p>Society</p>', output.society);

        System.assertEquals('<p>Risk</p>', CollaborativeApplicationFormController.getRiskMitigation(proposal.Id));
    }

    @IsTest
    static void returnsCcgAttachmentsWithPerPiSalaryLetters() {
        Proposal__c proposal = createProposal('Catalytic_Collaborative_Grants_CCG');
        Account institute = new Account(Name = 'Test Institute');
        insert institute;
        Contact leadContact = new Contact(FirstName = 'Lead', LastName = 'Pi', Email = 'lead.ccg@example.invalid', AccountId = institute.Id);
        Contact otherContact = new Contact(FirstName = 'Other', LastName = 'Pi', Email = 'other.ccg@example.invalid', AccountId = institute.Id);
        insert new List<Contact>{ leadContact, otherContact };
        Applicant_Proposal_Association__c leadApa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = leadContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI',
            Personal_Salary_Year1__c = 1000
        );
        Applicant_Proposal_Association__c otherApa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = otherContact.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI'
        );
        insert new List<Applicant_Proposal_Association__c>{ leadApa, otherApa };

        String base = 'https://bucket.s3.amazonaws.com/';
        insert new List<User_Documents__c>{
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CCG Final: Collaborator support letter',
                Document_Link__c = base + 'ccg-final-collaborator/x_support.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CCG Final: Draft informed consent form',
                Document_Link__c = base + 'ccg-final-consent/x_consent.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Applicant_Proposal_Association__c = leadApa.Id, Stages__c = 'Full',
                User_Document_Name__c = 'PI Salary: Host institution support letter',
                Document_Link__c = base + 'pi-salary-support/x_letter.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CCG Final: Host institution salary support letter',
                Document_Link__c = base + 'ccg-final-salary/x_old.pdf')
        };

        CollaborativeApplicationFormController.CcgAttachmentsWrapper result =
            CollaborativeApplicationFormController.getCcgAttachments(proposal.Id);
        System.assertEquals(1, result.collaborator.size());
        System.assertEquals(1, result.consent.size());
        System.assertEquals(1, result.legacySalaryLetters.size());
        // Only the lead requests salary; the other PI has neither salary nor a letter.
        System.assertEquals(1, result.salaryLetters.size());
        System.assertEquals(leadApa.Id, result.salaryLetters[0].associationId);
        System.assertEquals(true, result.salaryLetters[0].required);
        System.assertEquals(1, result.salaryLetters[0].letters.size());
    }

    @IsTest
    static void cdgUsesTheSameSectionsWithCdgDocuments() {
        Proposal__c proposal = createProposal('Career_Development_Grants_CDG');
        proposal.Impact__c = '<p>Outcomes</p>';
        update proposal;
        String base = 'https://bucket.s3.amazonaws.com/';
        insert new List<User_Documents__c>{
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CDG Research: Schematic overview',
                Document_Link__c = base + 'cdg-research-schematic/0dc2e47a-5e26-453e-8fc7-fe26bbf34eb3_cdg.png'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CDG Final: Mentored Postdoctoral Fellowship award letter',
                Document_Link__c = base + 'cdg-final-fellowship-award/x_award.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CDG Final: Collaborator support letter',
                Document_Link__c = base + 'cdg-final-collaborator/x_support.pdf'),
            new User_Documents__c(Proposal__c = proposal.Id, Stages__c = 'Full',
                User_Document_Name__c = 'CDG Final: Draft informed consent form',
                Document_Link__c = base + 'cdg-final-consent/x_consent.pdf')
        };

        CollaborativeApplicationFormController.CcgResearchProposalWrapper research =
            CollaborativeApplicationFormController.getCcgResearchProposal(proposal.Id);
        System.assertEquals('<p>Outcomes</p>', research.expectedOutcomes);
        System.assertEquals(1, research.schematic.size());
        System.assertEquals('cdg.png', research.schematic[0].name);

        CollaborativeApplicationFormController.CcgAttachmentsWrapper attachments =
            CollaborativeApplicationFormController.getCcgAttachments(proposal.Id);
        System.assertEquals(1, attachments.fellowshipAward.size());
        System.assertEquals(1, attachments.collaborator.size());
        System.assertEquals(1, attachments.consent.size());
    }

    @IsTest
    static void budgetCarriesSchemeSettings() {
        Proposal__c proposal = createProposal('Catalytic_Collaborative_Grants_CCG');
        proposal.No_Work_on_animals_or_animal_tissue__c = 'No';
        update proposal;
        CollaborativeApplicationFormController.BudgetWrapper budget =
            CollaborativeApplicationFormController.getBudget(proposal.Id);
        System.assertEquals('No', budget.animalWorkAnswer);
        System.assertEquals(5, budget.yearCount); // no scheme duration configured: falls back to 5
        System.assertEquals(0, budget.overheadPercent);
    }

    @IsTest
    static void profilesRejectNonCollaborativeProposal() {
        Proposal__c proposal = createProposal('Early_Career_Fellowship_Basic_ECF');
        try {
            CollaborativeApplicationFormController.getInvestigatorProfiles(proposal.Id);
            System.assert(false, 'Expected an exception for a non-collaborative proposal.');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void attachmentDisplayNameFallsBackToUrlFileName() {
        System.assertEquals('report.pdf',
            CollaborativeApplicationFormController.attachmentDisplayName('report.pdf', null));
        System.assertEquals('my file.pdf',
            CollaborativeApplicationFormController.attachmentDisplayName('UDOC-12',
                'https://b.s3.amazonaws.com/f/0dc2e47a-5e26-453e-8fc7-fe26bbf34eb3_my%20file.pdf?x=1'));
        System.assertEquals('Uploaded document',
            CollaborativeApplicationFormController.attachmentDisplayName('MCG Research: Proof of concept', null));
    }
}