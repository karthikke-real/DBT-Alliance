// Collaborative Applications > Interview > Committee Pack: "Move to Interview Decision" (CollaborativeApplicationsController.moveToInterviewDecision)
@IsTest
private class CollaborativeDecisionMoveTest {

    private static Proposal__c proposal(String dcmStatus, String recordTypeName) {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;
        Proposal__c p = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get(recordTypeName).getRecordTypeId(),
            Yearly_Scheme__c = scheme.Id,
            Project_Title__c = 'Decision move test');
        insert p;
        update new Proposal__c(Id = p.Id, Proposal_Status__c = 'Interview', Interview_Stage__c = 'Pre-Interview',
            Pre_Interview_Documentation_Verified__c = 'Verified', DCM_Assignment_Status__c = dcmStatus);
        return p;
    }

    private static Boolean moved(Id proposalId) {
        return [SELECT Moved_To_Interview_Decision__c FROM Proposal__c WHERE Id = :proposalId].Moved_To_Interview_Decision__c;
    }

    @IsTest static void onlyProposalsWithAnAssignedDcmAreMoved() {
        Proposal__c assigned = proposal('Assigned', 'Multi_institutional_Collaborative_Grants_MCG');
        Proposal__c pending = proposal('Pending', 'Multi_institutional_Collaborative_Grants_MCG');
        Test.startTest();
        Integer count = CollaborativeApplicationsController.moveToInterviewDecision(new List<Id>{ assigned.Id, pending.Id });
        Test.stopTest();
        System.assertEquals(1, count);
        System.assertEquals(true, moved(assigned.Id));
        System.assertEquals(false, moved(pending.Id));
    }

    @IsTest static void nothingEligibleOrNothingSelectedIsRejected() {
        Proposal__c fellowship = proposal('Assigned', 'Early_Career_Fellowship_Basic_ECF');
        for (List<Id> ids : new List<List<Id>>{ new List<Id>(), new List<Id>{ fellowship.Id } }) {
            try {
                CollaborativeApplicationsController.moveToInterviewDecision(ids);
                System.assert(false, 'Expected an error');
            } catch (AuraHandledException e) {
                System.assertNotEquals(null, e);
            }
        }
        System.assertEquals(false, moved(fellowship.Id));
    }
}