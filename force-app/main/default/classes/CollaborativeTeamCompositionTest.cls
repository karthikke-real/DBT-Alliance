@IsTest
private class CollaborativeTeamCompositionTest {
    @TestSetup static void fixtures() {
        List<Account> institutions = new List<Account>{new Account(Name='Composition A',BillingCountry='India'),new Account(Name='Composition B',BillingCountry='India'),new Account(Name='Composition C',BillingCountry='India')};
        insert institutions;
        List<Contact> people = new List<Contact>();
        for(Integer i=0;i<3;i++) people.add(new Contact(LastName='Composition'+i,AccountId=institutions[i].Id));
        insert people;
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c='Isolated team composition test',Minimum_Team_Size__c=2,Maximum_Team_Size__c=3,Minimum_Institutions__c=2,Maximum_Instituitions__c=2,Maximum_PIs_Per_Instituition__c=2,Lead_PI_Must_Be_In_India__c=true);
        insert year;
        Proposal__c proposal = new Proposal__c(Yearly_Scheme__c=year.Id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId(),Proposal_Status__c='Draft',Application_Stages__c='Full');
        insert proposal;
        insert new List<Applicant_Proposal_Association__c>{member(proposal.Id,people[0].Id,'Team Lead PI'),member(proposal.Id,people[1].Id,'Team PI')};
    }
    private static Applicant_Proposal_Association__c member(Id proposalId, Id contactId, String role) {
        return new Applicant_Proposal_Association__c(Proposal__c=proposalId,Contact__c=contactId,Type__c='Applicant',PI_Role__c=role,Notify_through_Email__c=false);
    }
    private static Id proposal() { return [SELECT Id FROM Proposal__c LIMIT 1].Id; }
    private static Yearly_Schemes__c year() { return [SELECT Id FROM Yearly_Schemes__c LIMIT 1]; }
    private static Id person(Integer index) { String name='Composition'+index; return [SELECT Id FROM Contact WHERE LastName=:name LIMIT 1].Id; }
    @IsTest static void configuredRulesApplyToAllThreeSchemesAndCountLead() {
        Id id=proposal();
        for(String scheme:new List<String>{'Multi_institutional_Collaborative_Grants_MCG','Catalytic_Collaborative_Grants_CCG','Career_Development_Grants_CDG'}) {
            update new Proposal__c(Id=id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(scheme).getRecordTypeId());
            System.assertEquals(0,CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).size());
        }
        Yearly_Schemes__c config=year(); config.Minimum_Team_Size__c=3; update config;
        System.assert(CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).get(id).contains('at least 3'));
    }
    @IsTest static void bulkInsertCannotExceedMaximum() {
        Id id=proposal();
        List<Database.SaveResult> results=Database.insert(new List<Applicant_Proposal_Association__c>{member(id,person(0),'Team PI'),member(id,person(1),'Team PI')},false);
        for(Database.SaveResult result:results) { System.assertEquals(false,result.isSuccess()); System.assert(result.getErrors()[0].getMessage().contains('no more than 3')); }
        System.assertEquals(2,[SELECT count() FROM Applicant_Proposal_Association__c WHERE Proposal__c=:id]);
    }
    @IsTest static void institutionMaximumAndPerInstitutionMaximum() {
        Id id=proposal();
        Database.SaveResult third=Database.insert(member(id,person(2),'Team PI'),false);
        System.assertEquals(false,third.isSuccess()); System.assert(third.getErrors()[0].getMessage().contains('no more than 2 institutions'));
        Yearly_Schemes__c config=year(); config.Maximum_PIs_Per_Instituition__c=1; update config;
        Database.SaveResult same=Database.insert(member(id,person(0),'Team PI'),false);
        System.assertEquals(false,same.isSuccess()); System.assert(same.getErrors()[0].getMessage().contains('same institution'));
    }
    @IsTest static void minimumInstitutionsAndIndiaAreRecheckedAtSubmission() {
        Id id=proposal();
        Id leadContact=person(0);
        Id leadInstitution=[SELECT AccountId FROM Contact WHERE Id=:leadContact].AccountId;
        update new Contact(Id=person(1),AccountId=leadInstitution);
        System.assert(CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).get(id).contains('at least 2 institutions'));
        Yearly_Schemes__c config=year(); config.Minimum_Institutions__c=1; update config;
        Id institution=leadInstitution;
        update new Account(Id=institution,BillingCountry='United States');
        System.assert(CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).get(id).contains('India'));
        config.Lead_PI_Must_Be_In_India__c=false; update config;
        System.assertEquals(0,CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).size());
    }
    @IsTest static void invalidConfigurationBlocksButDraftRemovalIsAllowed() {
        Id id=proposal(); Yearly_Schemes__c config=year(); config.Maximum_Team_Size__c=1; update config;
        System.assert(CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).get(id).contains('conflict'));
        System.assertEquals(false,Database.insert(member(id,person(0),'Team PI'),false).isSuccess());
        delete [SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c=:id AND PI_Role__c='Team PI'];
        System.assertEquals(1,[SELECT count() FROM Applicant_Proposal_Association__c WHERE Proposal__c=:id]);
    }
    @IsTest static void institutionIdentityUsesAccountIdAndECFIsExcluded() {
        Id id=proposal();
        List<Account> institutions=[SELECT Id,Name FROM Account WHERE Name IN ('Composition A','Composition B')];
        for(Account institution:institutions) institution.Name='Same display name';
        update institutions;
        System.assertEquals(0,CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).size());
        update new Proposal__c(Id=id,RecordTypeId=Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId());
        System.assertEquals(0,CollaborativeTeamComposition.submissionIssues(new Set<Id>{id}).size());
    }
}