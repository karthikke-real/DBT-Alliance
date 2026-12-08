@RestResource(urlMapping='/collaborativeSponsorEndorsement')
global without sharing class CollaborativeSponsorEndorsementAPI {
    global class Request {public Id ppaId;public String token;public Long expires;public Map<String,String> fields;public String documentUrl;}
    global class Response {public Boolean success;public String message;public String proposalReference;public String applicantName;public String institution;public Map<String,String> fields;public Map<String,List<String>> options;public String documentUrl;public String documentStatus;public Boolean canSubmit;public Boolean requiresNewDocument;}
    private class EndorsementException extends Exception {}
    private static final Map<String,String> FIELDS=new Map<String,String>{'title'=>'Salutation','firstName'=>'FirstName','lastName'=>'LastName','nationality'=>'Nationality__c','gender'=>'Gender__c','designation'=>'Position__c','department'=>'Department','telephone'=>'Phone'};
    private static CollaborativeSponsorEndorsementRules.Context authorized(Id id,String token,Long expires) {
        if(id==null||id.getSObjectType()!=Proposal_Participant_Association__c.SObjectType||String.isBlank(token)||!Pattern.matches('[a-fA-F0-9]{64}',token)||expires==null||expires<=Datetime.now().getTime())throw new EndorsementException('This invitation is invalid or expired. Ask the PI for a new invitation.');
        CollaborativeSponsorEndorsementRules.Context context=CollaborativeSponsorEndorsementRules.contexts(new Set<Id>{id}).get(id);
        if(context==null||!context.valid||!context.direct||context.sponsor.Notify_through_Email__c!=true||String.isBlank(context.sponsor.Invitation_Link__c)||!context.sponsor.Invitation_Link__c.endsWith('&expires='+expires+'&token='+token))throw new EndorsementException('This invitation is no longer valid. Ask the PI for a new invitation.');
        if(!context.sponsor.Invitation_Link__c.contains('&recipient='+CollaborativeSponsorEndorsementRules.fingerprint(context)+'&expires='))throw new EndorsementException('The sponsor assignment or invitation email changed. Ask the PI for a new invitation.');
        return context;
    }
    private static Boolean editable(CollaborativeSponsorEndorsementRules.Context context) {
        if(context.sponsor.Proposal__r.Proposal_Status__c=='Draft'&&!CollaborativeSponsorEndorsementRules.submitted(context.sponsor))return true;
        return CollaborativeSponsorEndorsementRules.reopened(context.sponsor.Proposal__c);
    }
    @HttpGet global static Response load() {
        Response result=new Response();
        try {
            Id id=(Id)RestContext.request.params.get('ppaId');String token=RestContext.request.params.get('token');Long expires=Long.valueOf(RestContext.request.params.get('expires'));
            CollaborativeSponsorEndorsementRules.Context context=authorized(id,token,expires);Proposal_Participant_Association__c row=context.sponsor;
            List<String> names=FIELDS.values();String q='SELECT Email,'+String.join(names,',')+' FROM Contact WHERE Id = :contactId';Id contactId=row.Participant__c;
            List<SObject> contacts=Database.query(q);SObject person=contacts[0];result.fields=new Map<String,String>();result.options=new Map<String,List<String>>();
            Map<String,Schema.SObjectField> descriptions=Contact.SObjectType.getDescribe().fields.getMap();
            for(String key:FIELDS.keySet()) {
                Object value=person.get(FIELDS.get(key));result.fields.put(key,value==null?'':String.valueOf(value));
                Schema.DescribeFieldResult field=descriptions.get(FIELDS.get(key)).getDescribe();
                if(field.getType()==Schema.DisplayType.Picklist){List<String> values=new List<String>();for(Schema.PicklistEntry entry:field.getPicklistValues())if(entry.isActive())values.add(entry.getValue());result.options.put(key,values);}
            }
            result.fields.put('email',String.valueOf(person.get('Email')));result.institution=row.Participant__r.Account.Name;
            result.proposalReference=row.Proposal__r.Proposal_Id__c;result.applicantName=context.applicantName;
            result.documentUrl=row.Document_URL_for_Full__c;result.documentStatus=String.isBlank(row.Document_Status_for_Full__c)?'Pending':row.Document_Status_for_Full__c;
            result.canSubmit=editable(context);result.requiresNewDocument=row.Document_Status_for_Full__c=='ReSubmit';result.success=true;
        }catch(Exception failure){RestContext.response.statusCode=400;result.success=false;result.message='This invitation could not be opened. Ask the PI to resend it.';}
        return result;
    }
    @HttpPost global static Response submit() {
        Response result=new Response();Savepoint checkpoint=Database.setSavepoint();
        try {
            Request req=(Request)JSON.deserialize(RestContext.request.requestBody.toString(),Request.class);if(req==null)throw new EndorsementException('Invalid request.');
            CollaborativeSponsorEndorsementRules.Context context=authorized(req.ppaId,req.token,req.expires);
            // Match the assignment API lock order: Proposal, then PPA, then Contact.
            Id proposalId=context.sponsor.Proposal__c;
            Proposal__c proposal=[SELECT Id FROM Proposal__c WHERE Id=:proposalId FOR UPDATE];
            Proposal_Participant_Association__c locked=[SELECT Id FROM Proposal_Participant_Association__c WHERE Id=:req.ppaId FOR UPDATE];
            context=authorized(req.ppaId,req.token,req.expires);Proposal_Participant_Association__c row=context.sponsor;
            if(!editable(context)) {
                if(CollaborativeSponsorEndorsementRules.submitted(row)&&req.documentUrl==row.Document_URL_for_Full__c){result.success=true;result.message='Your endorsement is already submitted.';return result;}
                throw new EndorsementException('This endorsement is closed for changes. Ask the PI if a replacement is needed.');
            }
            if(req.fields==null)throw new EndorsementException('Complete the sponsor details.');
            for(String key:new Set<String>{'title','firstName','lastName','gender','designation','department','telephone'})if(String.isBlank(req.fields.get(key)))throw new EndorsementException('Complete the required sponsor details: '+key+'.');
            Id contactId=row.Participant__c;Contact person=[SELECT Id FROM Contact WHERE Id=:contactId FOR UPDATE];
            Map<String,Schema.SObjectField> descriptions=Contact.SObjectType.getDescribe().fields.getMap();
            for(String key:FIELDS.keySet()) {
                String value=req.fields.get(key);if(value!=null)value=value.trim();Schema.DescribeFieldResult field=descriptions.get(FIELDS.get(key)).getDescribe();
                if(value!=null&&value.length()>field.getLength())throw new EndorsementException('The value for '+key+' is too long.');
                if(String.isNotBlank(value)&&field.getType()==Schema.DisplayType.Picklist&&field.isRestrictedPicklist()){Boolean valid=false;for(Schema.PicklistEntry entry:field.getPicklistValues())if(entry.isActive()&&entry.getValue()==value)valid=true;if(!valid)throw new EndorsementException('Select a valid '+key+'.');}
                person.put(FIELDS.get(key),value);
            }
            Boolean reuse=CollaborativeSponsorEndorsementRules.submitted(row)&&req.documentUrl==row.Document_URL_for_Full__c;
            if(String.isBlank(req.documentUrl)||!req.documentUrl.startsWith('https://'))throw new EndorsementException('Upload the signed endorsement document before submitting.');
            Url file=new Url(req.documentUrl);String path=file.getPath().toLowerCase();
            if(!reuse&&(!file.getHost().toLowerCase().endsWith('.amazonaws.com')||!path.contains('/sponsor-endorsements/'+String.valueOf(row.Id).toLowerCase()+'/')||!Pattern.matches('(?i).+\\.(pdf|doc|docx)$',path)))throw new EndorsementException('Upload a PDF or Word endorsement document for this invitation.');
            if(row.Document_Status_for_Full__c=='ReSubmit'&&req.documentUrl==row.Document_URL_for_Full__c)throw new EndorsementException('Upload a new endorsement document for resubmission.');
            update person;
            String status=row.Document_Status_for_Full__c=='ReSubmit'?'ReSubmitted':'Submitted';
            update new Proposal_Participant_Association__c(Id=row.Id,Document_URL_for_Full__c=req.documentUrl,Document_Uploaded_for_Full__c=true,Document_Status_for_Full__c=status);
            // The installed CollaborativeSponsorDocumentTrigger refreshes completion
            // in this same transaction when the PPA document fields change.
            result.success=true;result.documentUrl=req.documentUrl;result.documentStatus=status;result.message='Your sponsor details and endorsement document have been submitted.';
        }catch(Exception failure){Database.rollback(checkpoint);RestContext.response.statusCode=400;result.success=false;result.message=failure.getMessage();}
        return result;
    }
}