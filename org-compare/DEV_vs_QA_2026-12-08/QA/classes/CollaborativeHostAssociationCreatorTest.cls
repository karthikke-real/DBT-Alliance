@IsTest
private class CollaborativeHostAssociationCreatorTest {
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

    private static Eligibility_Question__c createQuestion(Id yearId, String text) {
        Eligibility_Question__c question = new Eligibility_Question__c(
            Yearly_Scheme__c = yearId, Question_Text__c = text, Data_Type__c = 'Picklist', Applies_To_Role__c = 'Team Lead PI'
        );
        insert question;
        return question;
    }

    @IsTest static void createsHostAssociationForTeamLeadPI() {
        Account host = new Account(Name = 'Host Creator Inst', Not_for_Profit__c = true);
        insert host;
        Contact lead = new Contact(LastName = 'HostLead', AccountId = host.Id);
        Contact teamPi = new Contact(LastName = 'HostTeamPi', AccountId = host.Id);
        insert new List<Contact>{ lead, teamPi };
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = createProposal(year.Id, 'Multi_institutional_Collaborative_Grants_MCG');
        Eligibility_Question__c notForProfit = createQuestion(year.Id, 'Is the Host Institution not-for-profit?');
        Eligibility_Question__c otherQuestion = createQuestion(year.Id, 'Is the PI salaried?');

        Test.startTest();
        List<Applicant_Proposal_Association__c> team = new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'),
            new Applicant_Proposal_Association__c(Proposal__c = proposal.Id, Contact__c = teamPi.Id, Type__c = 'Applicant', PI_Role__c = 'Team PI')
        };
        insert team;
        // The portal saves the Eligibility Responses right after the association (same request).
        insert new List<Eligibility_Response__c>{
            new Eligibility_Response__c(Applicant_Proposal_Association__c = team[0].Id, Eligibility_Question__c = otherQuestion.Id, Answer__c = 'Yes'),
            new Eligibility_Response__c(Applicant_Proposal_Association__c = team[0].Id, Eligibility_Question__c = notForProfit.Id, Answer__c = 'No')
        };
        // An update must not create a second host association (creation only).
        update team;
        Test.stopTest();

        List<Applicant_Host_Association__c> hosts = [
            SELECT Applicant__c, Host__c, Is_the_Host_Instituition_not_for_profit__c
            FROM Applicant_Host_Association__c
            WHERE Proposal__c = :proposal.Id
        ];
        System.assertEquals(1, hosts.size());
        System.assertEquals(lead.Id, hosts[0].Applicant__c);
        System.assertEquals(host.Id, hosts[0].Host__c);
        System.assertEquals('No', hosts[0].Is_the_Host_Instituition_not_for_profit__c,
            'The Eligibility Response answer is used, not the Account checkbox (which is ticked here).');
    }

    @IsTest static void leavesNotForProfitBlankWithoutAnAnswer() {
        Account host = new Account(Name = 'Host Creator Inst 3', Not_for_Profit__c = true);
        insert host;
        Contact lead = new Contact(LastName = 'HostLead3', AccountId = host.Id);
        insert lead;
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c proposal = createProposal(year.Id, 'Catalytic_Collaborative_Grants_CCG');
        Eligibility_Question__c otherQuestion = createQuestion(year.Id, 'Is the PI salaried?');

        Test.startTest();
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'
        );
        insert apa;
        // only an unrelated question is answered
        insert new Eligibility_Response__c(Applicant_Proposal_Association__c = apa.Id, Eligibility_Question__c = otherQuestion.Id, Answer__c = 'Yes');
        Test.stopTest();

        List<Applicant_Host_Association__c> hosts = [
            SELECT Host__c, Is_the_Host_Instituition_not_for_profit__c FROM Applicant_Host_Association__c WHERE Proposal__c = :proposal.Id
        ];
        System.assertEquals(1, hosts.size());
        System.assertEquals(host.Id, hosts[0].Host__c);
        System.assertEquals(null, hosts[0].Is_the_Host_Instituition_not_for_profit__c, 'No answer -> blank (the Account value is not used).');
    }

    @IsTest static void doesNotCreateForOtherRecordTypesOrDuplicates() {
        Account host = new Account(Name = 'Host Creator Inst 2');
        insert host;
        Contact lead = new Contact(LastName = 'HostLead2', AccountId = host.Id);
        insert lead;
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c = 'Isolated Apex test fixture');
        insert year;
        Proposal__c fellowship = createProposal(year.Id, 'Early_Career_Fellowship_Basic_ECF');
        Proposal__c ccg = createProposal(year.Id, 'Catalytic_Collaborative_Grants_CCG');
        insert new Applicant_Host_Association__c(Proposal__c = ccg.Id, Applicant__c = lead.Id, Host__c = host.Id);

        Test.startTest();
        insert new List<Applicant_Proposal_Association__c>{
            new Applicant_Proposal_Association__c(Proposal__c = fellowship.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI'),
            new Applicant_Proposal_Association__c(Proposal__c = ccg.Id, Contact__c = lead.Id, Type__c = 'Applicant', PI_Role__c = 'Team Lead PI')
        };
        Test.stopTest();

        System.assertEquals(0, [SELECT count() FROM Applicant_Host_Association__c WHERE Proposal__c = :fellowship.Id]);
        System.assertEquals(1, [SELECT count() FROM Applicant_Host_Association__c WHERE Proposal__c = :ccg.Id]);
    }
}