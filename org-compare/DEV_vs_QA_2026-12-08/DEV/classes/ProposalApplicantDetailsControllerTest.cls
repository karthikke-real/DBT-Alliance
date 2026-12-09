@IsTest
private class ProposalApplicantDetailsControllerTest {

    private class Fixture {
        Id proposalId;
        Id associationId;
        Id sectionId;
    }

    private static Fixture createFixture(Boolean withApplicant) {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c proposal = new Proposal__c(
            Yearly_Scheme__c = scheme.Id,
            Application_Stages__c = 'Prelims',
            Project_Title__c = 'Applicant details test proposal',
            Keywords__c = 'test'
        );
        insert proposal;

        Fixture fixture = new Fixture();
        fixture.proposalId = proposal.Id;
        if (withApplicant) {
            Contact applicant = new Contact(
                FirstName = 'Applicant',
                LastName = 'Test',
                Email = 'applicant.test@example.invalid'
            );
            insert applicant;
            Applicant_Proposal_Association__c association = new Applicant_Proposal_Association__c(
                Proposal__c = proposal.Id,
                Contact__c = applicant.Id,
                Is_Coordinator__c = true
            );
            insert association;
            fixture.associationId = association.Id;

            insert new List<Proposal_Participant_Association__c>{
                new Proposal_Participant_Association__c(
                    Proposal__c = proposal.Id,
                    Participant__c = applicant.Id,
                    Roles__c = 'Supervisor',
                    Stage__c = 'Prelims'
                ),
                new Proposal_Participant_Association__c(
                    Proposal__c = proposal.Id,
                    Participant__c = applicant.Id,
                    Roles__c = 'Sponsor',
                    Stage__c = 'Prelims'
                )
            };

            Account host = new Account(Name = 'Applicant host organization');
            insert host;
            insert new Applicant_Host_Association__c(
                Applicant__c = applicant.Id,
                Host__c = host.Id,
                Proposal__c = proposal.Id
            );

            insert new Additional_Partcipant__c(
                Proposal__c = proposal.Id,
                Contact__c = applicant.Id,
                Roles__c = 'Referee',
                First_Name__c = 'Reference',
                Last_Name__c = 'Applicant',
                Email__c = 'reference@example.invalid',
                Stage__c = 'Prelims'
            );

            Scheme_Section__c section = new Scheme_Section__c(
                Applicant_Proposal_Association__c = association.Id,
                Section_Name__c = 'Applicant section',
                Application_Stages__c = 'Prelims'
            );
            insert section;
            fixture.sectionId = section.Id;
        }
        return fixture;
    }

    private static SObject insertRelatedRecord(
        String objectName,
        Map<String, Id> relatedIds,
        Map<String, Object> suppliedValues
    ) {
        Schema.SObjectType objectType = Schema.getGlobalDescribe().get(objectName);
        if (objectType == null) {
            return null;
        }
        SObject record = objectType.newSObject();
        Map<String, Schema.SObjectField> fields = objectType.getDescribe().fields.getMap();
        for (String fieldName : fields.keySet()) {
            Schema.DescribeFieldResult field = fields.get(fieldName).getDescribe();
            if (!field.isCreateable() || field.isDeprecatedAndHidden()) {
                continue;
            }
            if (field.getType() == Schema.DisplayType.Reference) {
                for (Schema.SObjectType targetType : field.getReferenceTo()) {
                    Id relatedId = relatedIds.get(String.valueOf(targetType));
                    if (relatedId != null) {
                        record.put(fieldName, relatedId);
                        break;
                    }
                }
            }
            if (field.isNillable() || field.isDefaultedOnCreate() || record.get(fieldName) != null) {
                continue;
            }
            Schema.DisplayType fieldType = field.getType();
            if (fieldType == Schema.DisplayType.Boolean) {
                record.put(fieldName, false);
            } else if (fieldType == Schema.DisplayType.Date) {
                record.put(fieldName, Date.today());
            } else if (fieldType == Schema.DisplayType.DateTime) {
                record.put(fieldName, Datetime.now());
            } else if (fieldType == Schema.DisplayType.Integer) {
                record.put(fieldName, 1);
            } else if (fieldType == Schema.DisplayType.Double
                || fieldType == Schema.DisplayType.Currency
                || fieldType == Schema.DisplayType.Percent) {
                record.put(fieldName, 1);
            } else if (fieldType == Schema.DisplayType.Picklist
                || fieldType == Schema.DisplayType.MultiPicklist) {
                for (Schema.PicklistEntry option : field.getPicklistValues()) {
                    if (option.isActive()) {
                        record.put(fieldName, option.getValue());
                        break;
                    }
                }
            } else if (fieldType == Schema.DisplayType.String
                || fieldType == Schema.DisplayType.TextArea
                || fieldType == Schema.DisplayType.Email
                || fieldType == Schema.DisplayType.Phone
                || fieldType == Schema.DisplayType.Url) {
                if (fieldName == 'Name' && field.isAutoNumber()) {
                    continue;
                }
                record.put(fieldName, fieldType == Schema.DisplayType.Email ? 'related@example.invalid' : 'Test');
            }
        }
        if (suppliedValues != null) {
            for (String fieldName : suppliedValues.keySet()) {
                record.put(fieldName, suppliedValues.get(fieldName));
            }
        }
        try {
            insert record;
            return record;
        } catch (DmlException ex) {
            return null;
        }
    }

    private static void createRelatedDetailRecords(Fixture fixture) {
        Account host = [
            SELECT Id FROM Account WHERE Name = 'Applicant host organization' LIMIT 1
        ];
        Contact applicant = [
            SELECT Id FROM Contact WHERE Email = 'applicant.test@example.invalid' LIMIT 1
        ];
        Map<String, Id> relatedIds = new Map<String, Id>{
            'Proposal__c' => fixture.proposalId,
            'Applicant_Proposal_Association__c' => fixture.associationId,
            'Contact' => applicant.Id,
            'Account' => host.Id
        };

        for (String objectName : new List<String>{
            'Education_Details__c', 'Employment_Details__c', 'Patents__c', 'Publications__c',
            'Achievements__c', 'Other_Grants__c', 'Existing_Grants__c', 'Equipment__c',
            'Miscellaneous__c', 'WOHI_Allowance__c', 'Staff_Budget__c', 'Project_Milestone__c',
            'Suggested_Reviewer__c'
        }) {
            Map<String, Object> values = new Map<String, Object>();
            if (objectName == 'Project_Milestone__c') {
                values.put('Start_Date__c', Date.today());
                values.put('End_Date__c', Date.today().addDays(1));
            }
            insertRelatedRecord(objectName, relatedIds, values);
        }

        SObject animals = insertRelatedRecord(
            'Animals__c', relatedIds, new Map<String, Object>{ 'Proposal__c' => fixture.proposalId }
        );
        if (animals != null) {
            relatedIds.put('Animals__c', (Id) animals.get('Id'));
            insertRelatedRecord('Animal_Species__c', relatedIds, null);
            insertRelatedRecord('Animal_Associated_costs__c', relatedIds, null);
        }
        SObject human = insertRelatedRecord(
            'Human__c', relatedIds, new Map<String, Object>{ 'Proposal__c' => fixture.proposalId }
        );
        if (human != null) {
            relatedIds.put('Human__c', (Id) human.get('Id'));
            insertRelatedRecord('User_Documents__c', relatedIds, new Map<String, Object>{
                'Document_Link__c' => 'https://example.invalid/human-consent/consent.pdf',
                'User_Document_Name__c' => 'Consent Attachment'
            });
        }
        SObject collaboration = insertRelatedRecord('WOHI_Collaboration__c', relatedIds, null);
        if (collaboration != null) {
            relatedIds.put('WOHI_Collaboration__c', (Id) collaboration.get('Id'));
            insertRelatedRecord('WOHI_Collaborator_Visit__c', relatedIds, null);
        }
    }

    @IsTest
    static void emptyAndInvalidInputs() {
        ProposalApplicantDetailsController.getSchemeSectionsForProposal(null);
        ProposalApplicantDetailsController.getProposalSummary(null);
        ProposalApplicantDetailsController.reopenSchemeSections(null);
        ProposalApplicantDetailsController.reopenSchemeSections('');
        ProposalApplicantDetailsController.reopenSchemeSections('[]');

        try {
            ProposalApplicantDetailsController.getProposalDetails(null);
        } catch (AuraHandledException ex) {
        }

        Fixture fixture = createFixture(false);
        ProposalApplicantDetailsController.getSchemeSectionsForProposal(fixture.proposalId);
        ProposalApplicantDetailsController.getProposalSummary(fixture.proposalId);
        ProposalApplicantDetailsController.getProposalDetails(fixture.proposalId);

        insert new List<User_Documents__c>{
            new User_Documents__c(
                Proposal__c = fixture.proposalId,
                Stages__c = 'Full',
                Upload_Status__c = 'Submitted/Uploaded',
                Document_Link__c = 'https://example.invalid/flowcharts/proposal.png',
                User_Document_Name__c = 'Proposal flowchart'
            ),
            new User_Documents__c(
                Proposal__c = fixture.proposalId,
                Stages__c = 'Full',
                Upload_Status__c = 'Submitted/Uploaded',
                Document_Link__c = 'https://example.invalid/documents/support.pdf'
            ),
            new User_Documents__c(
                Proposal__c = fixture.proposalId,
                Stages__c = 'Full',
                Upload_Status__c = 'Submitted/Uploaded',
                Document_Link__c = 'https://example.invalid/other/ignored.txt'
            )
        };
        ProposalApplicantDetailsController.getProposalDetails(fixture.proposalId);

        Id missingProposalId = fixture.proposalId;
        delete [SELECT Id FROM Proposal__c WHERE Id = :fixture.proposalId];
        ProposalApplicantDetailsController.getSchemeSectionsForProposal(missingProposalId);
        ProposalApplicantDetailsController.getProposalSummary(missingProposalId);
        try {
            ProposalApplicantDetailsController.getProposalDetails(missingProposalId);
        } catch (AuraHandledException ex) {
        }
    }

    @IsTest
    static void applicantDetailsAndSectionReopen() {
        Fixture fixture = createFixture(true);
        createRelatedDetailRecords(fixture);

        ProposalApplicantDetailsController.getSchemeSectionsForProposal(fixture.proposalId);
        ProposalApplicantDetailsController.getProposalSummary(fixture.proposalId);
        ProposalApplicantDetailsController.getProposalDetails(fixture.proposalId);

        ProposalApplicantDetailsController.SectionReopenRequest request =
            new ProposalApplicantDetailsController.SectionReopenRequest();
        request.sectionId = fixture.sectionId;
        request.reason = 'Applicant requested an update';
        ProposalApplicantDetailsController.reopenSchemeSections(
            JSON.serialize(new List<ProposalApplicantDetailsController.SectionReopenRequest>{ request })
        );

        request.reason = ' ';
        try {
            ProposalApplicantDetailsController.reopenSchemeSections(
                JSON.serialize(new List<ProposalApplicantDetailsController.SectionReopenRequest>{ request })
            );
        } catch (AuraHandledException ex) {
        }
    }
}