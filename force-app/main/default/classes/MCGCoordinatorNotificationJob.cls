public with sharing class MCGCoordinatorNotificationJob implements Queueable, Database.AllowsCallouts {
    private Map<Id, Decimal> requests;
    public MCGCoordinatorNotificationJob(Map<Id, Decimal> requests) { this.requests = requests.clone(); }

    public void execute(QueueableContext context) {
        Set<Id> ids = requests.keySet();
        List<Additional_Partcipant__c> updates = new List<Additional_Partcipant__c>();
        Map<Id, Decimal> remaining = new Map<Id, Decimal>();
        Integer processed = 0;
        Id mcgType = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Multi_institutional_Collaborative_Grants_MCG').getRecordTypeId();
        for (Additional_Partcipant__c row : [SELECT Id, Roles__c, Notify_through_Email__c, Re_Notify_Count__c,
            Email__c, Title__c, First_Name__c, Last_Name__c, Organisation__c,
            First_Email_Sent_Date_and_Time__c, Proposal__r.RecordTypeId,
            Proposal__r.Proposal_Id__c FROM Additional_Partcipant__c WHERE Id IN :ids ORDER BY Id]) {
            Decimal count = row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c;
            if (row.Roles__c != 'Programme Coordinator' || row.Notify_through_Email__c != true || count != requests.get(row.Id)
                || row.Proposal__r == null || row.Proposal__r.RecordTypeId != mcgType) continue;
            if (processed >= 10) { remaining.put(row.Id, count); continue; }
            processed++;
            Boolean accepted = false;
            if (String.isNotBlank(row.Email__c)) {
                try {
                    HttpResponse response = SESService.sendEmail(row.Email__c, 'MCG_Programme_Coordinator_Notification', new Map<String, String>{
                        'Title' => row.Title__c, 'FirstName' => row.First_Name__c, 'LastName' => row.Last_Name__c,
                        'Organisation' => row.Organisation__c, 'ProposalId' => row.Proposal__r.Proposal_Id__c
                    });
                    accepted = response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300;
                } catch (Exception ex) { accepted = false; }
            }
            Additional_Partcipant__c saved = new Additional_Partcipant__c(Id = row.Id, Email_Sent__c = accepted);
            if (accepted && row.First_Email_Sent_Date_and_Time__c == null) saved.First_Email_Sent_Date_and_Time__c = System.now();
            updates.add(saved);
        }
        if (!updates.isEmpty()) update updates;
        if (!remaining.isEmpty()) System.enqueueJob(new MCGCoordinatorNotificationJob(remaining));
    }
}