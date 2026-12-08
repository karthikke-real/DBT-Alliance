@IsTest
private class CollabPreInterviewDetailsCtrlTest {
    @IsTest static void returnsApplicantRecordsAndFlags() {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture'); insert year;
        Id mcg = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        Proposal__c proposal = new Proposal__c(RecordTypeId = mcg, Proposal_Status__c = 'Draft', Application_Stages__c = 'Full', Yearly_Scheme__c = year.Id); insert proposal;
        Contact contact = new Contact(LastName = 'PreInterview Fixture', Email = 'preinterview@example.invalid'); insert contact;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = contact.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'); insert apa;
        insert new Patents__c(Applicant_Proposal_Association__c = apa.Id, Title__c = 'Fixture patent');
        insert new Publications__c(Applicant_Proposal_Association__c = apa.Id, Title__c = 'Fixture publication');
        insert new Existing_Grants__c(Applicant_Proposal_Association__c = apa.Id, Title__c = 'Fixture grant', Funding_Agency__c = 'Fixture agency', Role_in_the_Project__c = 'Fixture role');
        insert new Other_Grants__c(Applicant_Proposal_Association__c = apa.Id, Grants_Type__c = 'Previous DBT Grants');
        insert new Other_Grants__c(Applicant_Proposal_Association__c = apa.Id, Grants_Type__c = 'Other Grants', Ongoing_Project_Title__c = 'Fixture ongoing');

        List<CollabPreInterviewDetailsCtrl.ApplicantData> result = CollabPreInterviewDetailsCtrl.getDetails(proposal.Id);
        System.assertEquals(1, result.size());
        CollabPreInterviewDetailsCtrl.ApplicantData applicant = result[0];
        System.assertEquals('PreInterview Fixture', applicant.contactName);
        System.assertEquals(1, applicant.patents.size()); System.assertEquals(false, applicant.patents[0].addedInPreInterview);
        System.assertEquals(1, applicant.publications.size());
        System.assertEquals(1, applicant.previousDbtGrants.size()); System.assertEquals(1, applicant.otherGrants.size());
        System.assertEquals('Fixture role', applicant.existingGrants[0].roleInProject);
        System.assertEquals('Fixture agency', applicant.existingGrants[0].fundingSource);
    }
    @IsTest static void proposalWithoutApplicantsAndMissingProposal() {
        System.assertEquals(0, CollabPreInterviewDetailsCtrl.getDetails('a0mC3000000000000A').size());
        try { CollabPreInterviewDetailsCtrl.getDetails(null); System.assert(false); }
        catch (AuraHandledException expected) { System.assert(true); }
    }
}