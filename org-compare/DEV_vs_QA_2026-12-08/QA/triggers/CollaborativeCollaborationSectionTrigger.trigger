trigger CollaborativeCollaborationSectionTrigger on Scheme_Section__c (before insert,before update) {
    Set<Id> associations=new Set<Id>();
    for(Scheme_Section__c row:Trigger.new)if(row.Application_Stages__c=='Full' && row.Data_Filled_Successfully__c==true && row.Section_Name__c!=null && row.Section_Name__c.replaceAll('[^a-zA-Z0-9]','').toLowerCase()=='collaboration' && row.Applicant_Proposal_Association__c!=null)associations.add(row.Applicant_Proposal_Association__c);
    Map<Id,Id> proposals=new Map<Id,Id>();Set<Id> ids=new Set<Id>();
    if(!associations.isEmpty())for(Applicant_Proposal_Association__c row:[SELECT Id,Proposal__c FROM Applicant_Proposal_Association__c WHERE Id IN :associations]){proposals.put(row.Id,row.Proposal__c);ids.add(row.Proposal__c);}
    Map<Id,CollaborativeCollaborationRules.State> states=CollaborativeCollaborationRules.evaluate(ids);
    for(Scheme_Section__c row:Trigger.new)if(associations.contains(row.Applicant_Proposal_Association__c) && row.Application_Stages__c=='Full' && row.Data_Filled_Successfully__c==true && row.Section_Name__c!=null && row.Section_Name__c.replaceAll('[^a-zA-Z0-9]','').toLowerCase()=='collaboration'){
        CollaborativeCollaborationRules.State state=states.get(proposals.get(row.Applicant_Proposal_Association__c));if(state!=null && !state.complete)row.addError(String.join(state.issues,' '));
    }
}