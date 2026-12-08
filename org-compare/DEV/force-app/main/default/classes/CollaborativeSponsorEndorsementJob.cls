public without sharing class CollaborativeSponsorEndorsementJob implements Queueable,Database.AllowsCallouts {
    private Map<Id,Decimal> requests;
    private Map<Id,String> recipientKeys;
    public CollaborativeSponsorEndorsementJob(Map<Id,Decimal> requests){
        this.requests=requests.clone();this.recipientKeys=new Map<Id,String>();
        Map<Id,CollaborativeSponsorEndorsementRules.Context> contexts=CollaborativeSponsorEndorsementRules.contexts(requests.keySet());
        for(Id id:contexts.keySet())if(contexts.get(id).valid&&contexts.get(id).direct)recipientKeys.put(id,CollaborativeSponsorEndorsementRules.fingerprint(contexts.get(id)));
    }
    private CollaborativeSponsorEndorsementJob(Map<Id,Decimal> requests,Map<Id,String> recipientKeys){this.requests=requests.clone();this.recipientKeys=recipientKeys.clone();}
    public void execute(QueueableContext job) {
        URL_s__mdt portal=URL_s__mdt.getInstance('React_Site_Link');String base=portal==null?null:portal.URL_Value__c;
        if(String.isBlank(base)||!base.trim().startsWith('https://'))return;base=base.trim();if(!base.endsWith('/'))base+='/';
        Map<Id,CollaborativeSponsorEndorsementRules.Context> contexts=CollaborativeSponsorEndorsementRules.contexts(requests.keySet());
        Set<Id> closedProposals=new Set<Id>();for(CollaborativeSponsorEndorsementRules.Context context:contexts.values())if(context.sponsor.Proposal__r.Proposal_Status__c!='Draft')closedProposals.add(context.sponsor.Proposal__c);
        Set<Id> reopened=CollaborativeSponsorEndorsementRules.reopenedProposals(closedProposals);
        Map<Id,Decimal> remaining=new Map<Id,Decimal>();List<Proposal_Participant_Association__c> updates=new List<Proposal_Participant_Association__c>();Integer processed=0;
        for(Id id:requests.keySet()) {
            CollaborativeSponsorEndorsementRules.Context context=contexts.get(id);if(context==null||!context.valid||!context.direct)continue;
            if(recipientKeys==null||recipientKeys.get(id)!=CollaborativeSponsorEndorsementRules.fingerprint(context))continue;
            Proposal_Participant_Association__c row=context.sponsor;Decimal count=row.Re_Notify_Count__c==null?0:row.Re_Notify_Count__c;
            if(row.Notify_through_Email__c!=true||count!=requests.get(id))continue;
            if(row.Proposal__r.Proposal_Status__c!='Draft'&&!reopened.contains(row.Proposal__c))continue;
            if(processed>=10){remaining.put(id,count);continue;}processed++;
            String link=base+'sponsor-endorsement?ppaId='+id+'&recipient='+CollaborativeSponsorEndorsementRules.fingerprint(context)+'&expires='+Datetime.now().addDays(30).getTime()+'&token='+EncodingUtil.convertToHex(Crypto.generateAesKey(256));
            Boolean accepted=false;
            if(String.isNotBlank(row.Participant__r.Email))try {
                HttpResponse response=SESService.sendEmail(row.Participant__r.Email,'Collaborative_Sponsor_Endorsement',new Map<String,String>{'FirstName'=>row.Participant__r.FirstName,'LastName'=>row.Participant__r.LastName,'Organisation'=>row.Participant__r.Account.Name,'ProposalId'=>row.Proposal__r.Proposal_Id__c,'ApplicantName'=>context.applicantName,'InvitationLink_HTML'=>link.escapeHtml4()});
                accepted=response!=null&&response.getStatusCode()>=200&&response.getStatusCode()<300;
            }catch(Exception failure){accepted=false;}
            Proposal_Participant_Association__c saved=new Proposal_Participant_Association__c(Id=id,Email_Sent__c=accepted);
            if(accepted)saved.Invitation_Link__c=link;updates.add(saved);
        }
        // Do not let an in-flight callout overwrite a newer reminder or reassignment.
        Map<Id,CollaborativeSponsorEndorsementRules.Context> current=CollaborativeSponsorEndorsementRules.contexts(requests.keySet());
        List<Proposal_Participant_Association__c> confirmed=new List<Proposal_Participant_Association__c>();
        for(Proposal_Participant_Association__c updateRow:updates){
            CollaborativeSponsorEndorsementRules.Context fresh=current.get(updateRow.Id),priorContext=contexts.get(updateRow.Id);
            if(fresh==null||!fresh.valid||!fresh.direct||fresh.sponsor.Notify_through_Email__c!=true)continue;
            Decimal count=fresh.sponsor.Re_Notify_Count__c==null?0:fresh.sponsor.Re_Notify_Count__c;
            if(count!=requests.get(updateRow.Id)||CollaborativeSponsorEndorsementRules.fingerprint(fresh)!=CollaborativeSponsorEndorsementRules.fingerprint(priorContext))continue;
            confirmed.add(updateRow);
        }
        if(!confirmed.isEmpty())update confirmed;
        if(!remaining.isEmpty())System.enqueueJob(new CollaborativeSponsorEndorsementJob(remaining,recipientKeys));
    }
}