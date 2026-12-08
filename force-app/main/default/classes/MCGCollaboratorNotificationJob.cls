public with sharing class MCGCollaboratorNotificationJob implements Queueable, Database.AllowsCallouts {
    private Map<Id, Decimal> requests;
    public MCGCollaboratorNotificationJob(Map<Id, Decimal> requests) { this.requests = requests.clone(); }

    private static String html(String value) { return value==null?'':value.escapeHtml4(); }
    public void execute(QueueableContext context) {
        Set<Id> ids = requests.keySet();
        List<Additional_Partcipant__c> updates = new List<Additional_Partcipant__c>();
        Map<Id, Decimal> remaining = new Map<Id, Decimal>();
        Integer processed = 0;
        Set<String> supportedTypes = CollaborativeCollaborationRules.SCHEMES;
        URL_s__mdt portal=URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl=portal==null?null:portal.URL_Value__c;
        if(String.isNotBlank(baseUrl))baseUrl=baseUrl.trim();
        if(baseUrl!=null && !baseUrl.endsWith('/'))baseUrl+='/';
        for (Additional_Partcipant__c row : [SELECT Id, Roles__c, Notify_through_Email__c, Re_Notify_Count__c,
            Email__c, Title__c, First_Name__c, Last_Name__c, Organisation__c,
            First_Email_Sent_Date_and_Time__c, Proposal__r.RecordType.DeveloperName, Invitation_Link__c,
            Proposal__r.Proposal_Id__c FROM Additional_Partcipant__c WHERE Id IN :ids ORDER BY Id]) {
            Decimal count = row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c;
            if (row.Roles__c != 'Collaborator' || row.Notify_through_Email__c != true || count != requests.get(row.Id)
                || row.Proposal__r == null || !supportedTypes.contains(row.Proposal__r.RecordType.DeveloperName)) continue;
            if (processed >= 10) { remaining.put(row.Id, count); continue; }
            processed++;
            Boolean accepted = false;
            String link;
            if(String.isNotBlank(baseUrl) && baseUrl.startsWith('https://'))link=baseUrl+'collaborator?participantId='+row.Id+'&expires='+String.valueOf(Datetime.now().addDays(30).getTime())+'&token='+EncodingUtil.convertToHex(Crypto.generateAesKey(256));
            String scheme=row.Proposal__r.RecordType.DeveloperName;
            String schemeName=scheme=='Catalytic_Collaborative_Grants_CCG'?'CCG':scheme=='Career_Development_Grants_CDG'?'CDG':'MCG';
            if (String.isNotBlank(row.Email__c) && link!=null) {
                try {
                    HttpResponse response = SESService.sendEmail(row.Email__c, 'MCG_Collaborator_Notification', new Map<String, String>{
                        'Title' => html(row.Title__c), 'FirstName' => html(row.First_Name__c), 'LastName' => html(row.Last_Name__c),
                        'Organisation' => html(row.Organisation__c), 'ProposalId' => html(row.Proposal__r.Proposal_Id__c),
                        // SESService already escapes ordinary values. Its _HTML merge path
                        // preserves this URL after exactly one standard HTML encoding.
                        'SchemeName' => schemeName, 'InvitationLink' => link, 'InvitationLink_HTML' => html(link)
                    });
                    accepted = response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300;
                } catch (Exception ex) { accepted = false; }
            }
            Additional_Partcipant__c saved = new Additional_Partcipant__c(Id = row.Id, Email_Sent__c = accepted);
            if (accepted) saved.Invitation_Link__c=link;
            if (accepted && row.First_Email_Sent_Date_and_Time__c == null) saved.First_Email_Sent_Date_and_Time__c = System.now();
            updates.add(saved);
        }
        if (!updates.isEmpty()) update updates;
        if (!remaining.isEmpty()) System.enqueueJob(new MCGCollaboratorNotificationJob(remaining));
    }
}