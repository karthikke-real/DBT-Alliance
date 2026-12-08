@RestResource(urlMapping='/collaborativeCollaborator')
global without sharing class CollaborativeCollaboratorAPI {
    global class Request { public Id participantId; public String token; public Long expires; public Map<String,String> fields; public String documentUrl; public String documentName; }
    global class Response { public Boolean success; public String message; public String scheme; public Map<String,String> fields; public Map<String,List<String>> options; public String documentUrl; public String documentName; }
    private class InvitationException extends Exception {}
    private static final Map<String,List<String>> CANDIDATES = new Map<String,List<String>>{
        'title'=>new List<String>{'Title__c','Salutation__c'},'firstName'=>new List<String>{'First_Name__c','FirstName__c'},'lastName'=>new List<String>{'Last_Name__c','LastName__c'},
        'emailAddress'=>new List<String>{'Email__c'},'organisation'=>new List<String>{'Organisation__c'},'currentPosition'=>new List<String>{'Designation__c','Current_Position__c'},
        'nationality'=>new List<String>{'Nationality__c'},'gender'=>new List<String>{'Gender__c'},'department'=>new List<String>{'Department__c'},'cityTown'=>new List<String>{'City_Town__c','City__c'},
        'district'=>new List<String>{'District__c'},'state'=>new List<String>{'State__c'},'postcode'=>new List<String>{'Postcode__c','Pincode__c','Postal_Code__c'},
        'telephoneNo'=>new List<String>{'TelephoneNo__c','Telephone__c','Phone__c','Telephone_No__c'},'expertise'=>new List<String>{'Expertise__c'},
        'yearsExperience'=>new List<String>{'Years_of_Experience_as_independent_PI__c','Years_of_Experience__c','Experience_in_Years__c'},
        'extentOfCollaboration'=>new List<String>{'Extent_and_nature_of_collaboration__c'},'mtaRequired'=>new List<String>{'Will_the_collaboration_require_MTA__c'}
    };
    private static Map<String,String> mapping() {
        Map<String,Schema.SObjectField> available=Additional_Partcipant__c.SObjectType.getDescribe().fields.getMap(); Map<String,String> result=new Map<String,String>();
        for (String key:CANDIDATES.keySet()) for (String name:CANDIDATES.get(key)) if (available.containsKey(name)) { result.put(key,name); break; }
        return result;
    }
    private static Additional_Partcipant__c authorized(Id id,String token,Long expires,Boolean lockRow) {
        if (id==null || id.getSObjectType()!=Additional_Partcipant__c.SObjectType || String.isBlank(token) || !Pattern.matches('[a-fA-F0-9]{64}',token) || expires==null || expires<Datetime.now().getTime()) throw new InvitationException('This invitation is invalid or expired. Ask the Team Lead PI for a new invitation.');
        String q='SELECT Id,Proposal__c,Roles__c,Notify_through_Email__c,Invitation_Link__c,DocumentUploaded__c,Proposal__r.RecordType.DeveloperName FROM Additional_Partcipant__c WHERE Id = :id'+(lockRow?' FOR UPDATE':'');
        List<Additional_Partcipant__c> rows=Database.query(q);
        if (rows.size()!=1 || rows[0].Roles__c!='Collaborator' || rows[0].Notify_through_Email__c!=true || !CollaborativeCollaborationRules.SCHEMES.contains(rows[0].Proposal__r.RecordType.DeveloperName) || String.isBlank(rows[0].Invitation_Link__c) || !rows[0].Invitation_Link__c.endsWith('&expires='+String.valueOf(expires)+'&token='+token)) throw new InvitationException('This invitation is no longer valid. Ask the Team Lead PI for a new invitation.');
        return rows[0];
    }
    private static List<User_Documents__c> documents(Id id) {
        return [SELECT Id,User_Document_Name__c,Document_Link__c,Upload_Status__c,Stages__c FROM User_Documents__c WHERE Additional_Partcipant__c = :id AND Stages__c = 'Full' ORDER BY CreatedDate DESC,Id DESC];
    }
    @HttpGet global static Response load() {
        Response result=new Response();
        try {
            Id id=(Id)RestContext.request.params.get('participantId'); String token=RestContext.request.params.get('token'); Long expires=Long.valueOf(RestContext.request.params.get('expires'));
            Additional_Partcipant__c member=authorized(id,token,expires,false); Map<String,String> names=mapping();
            List<String> fields=new List<String>(names.values()); String q='SELECT '+String.join(fields,',')+' FROM Additional_Partcipant__c WHERE Id = :id'; List<SObject> detailRows=Database.query(q); SObject record=detailRows[0];
            result.fields=new Map<String,String>(); result.options=new Map<String,List<String>>();
            Map<String,Schema.SObjectField> available=Additional_Partcipant__c.SObjectType.getDescribe().fields.getMap();
            for (String key:names.keySet()) {
                Object value=record.get(names.get(key));
                String text=value==null?'':String.valueOf(value);
                if(key=='yearsExperience' && value!=null)text=String.valueOf(Decimal.valueOf(text).setScale(0));
                result.fields.put(key,text);
                Schema.DescribeFieldResult description=available.get(names.get(key)).getDescribe();
                if (description.getType()==Schema.DisplayType.Picklist) { List<String> options=new List<String>(); for (Schema.PicklistEntry entry:description.getPicklistValues()) if(entry.isActive()) options.add(entry.getValue()); result.options.put(key,options); }
            }
            for (User_Documents__c doc:documents(id)) if (CollaborativeCollaborationRules.validDocument(doc)) {result.documentUrl=doc.Document_Link__c;result.documentName=doc.User_Document_Name__c;break;}
            result.scheme=member.Proposal__r.RecordType.DeveloperName; result.success=true;
        } catch(Exception ex) {RestContext.response.statusCode=400;result.success=false;result.message='This invitation could not be opened. Ask the Team Lead PI to resend it.';}
        return result;
    }
    @HttpPost global static Response submit() {
        Response result=new Response(); Savepoint checkpoint=Database.setSavepoint();
        try {
            Request req=(Request)JSON.deserialize(RestContext.request.requestBody.toString(),Request.class);
            if(req==null)throw new InvitationException('Invalid request.');
            Additional_Partcipant__c member=authorized(req.participantId,req.token,req.expires,true);
            Proposal__c proposal=[SELECT Id,Proposal_Status__c FROM Proposal__c WHERE Id = :member.Proposal__c];
            if(proposal.Proposal_Status__c!='Draft') {
                Integer reopened=[SELECT count() FROM Scheme_Section__c WHERE Applicant_Proposal_Association__r.Proposal__c = :member.Proposal__c AND Application_Stages__c='Full' AND Section_Name__c='Collaboration' AND Reopen_Status__c='Reopen'];
                if(reopened==0)throw new InvitationException('This application is closed for collaborator changes.');
            }
            if(req.fields==null)throw new InvitationException('Complete the collaborator details.');
            Set<String> required=new Set<String>{'title','firstName','lastName','organisation','currentPosition','expertise','extentOfCollaboration','mtaRequired'};
            Map<String,String> names=mapping(); Map<String,Schema.SObjectField> available=Additional_Partcipant__c.SObjectType.getDescribe().fields.getMap();
            for(String key:required)if(String.isBlank(req.fields.get(key)) || !names.containsKey(key))throw new InvitationException('Complete the required collaborator details: '+key+'.');
            SObject updateRow=new Additional_Partcipant__c(Id=member.Id);
            for(String key:names.keySet()) {
                if(key=='emailAddress')continue;
                String value=req.fields.get(key); Schema.DescribeFieldResult description=available.get(names.get(key)).getDescribe();
                if(value!=null)value=value.trim();
                // Collaborative Grants (CDG/CCG/MCG) no longer collects years of experience - ignore it.
                if(key=='yearsExperience')continue;
                if(description.getType()==Schema.DisplayType.Double || description.getType()==Schema.DisplayType.Currency || description.getType()==Schema.DisplayType.Percent || description.getType()==Schema.DisplayType.Integer) {
                    if(String.isBlank(value))updateRow.put(names.get(key),null);
                    else {
                        if(key=='postcode' && !Pattern.matches('^[0-9]+$',value))throw new InvitationException('Enter a valid numeric postcode.');
                        try {updateRow.put(names.get(key),Decimal.valueOf(value));}
                        catch(Exception invalidNumber) {throw new InvitationException('Enter a valid number for '+key+'.');}
                    }
                    continue;
                }
                if(value!=null && description.getLength()>0 && value.length()>description.getLength())throw new InvitationException('The value for '+key+' is too long.');
                if(String.isNotBlank(value) && description.getType()==Schema.DisplayType.Picklist && description.isRestrictedPicklist()) {
                    Boolean accepted=false; for(Schema.PicklistEntry entry:description.getPicklistValues())if(entry.isActive() && entry.getValue()==value)accepted=true;
                    if(!accepted)throw new InvitationException('Select a valid '+key+'.');
                }
                updateRow.put(names.get(key),value);
            }
            Boolean validUrl=false;
            if(String.isNotBlank(req.documentUrl) && req.documentUrl.startsWith('https://')) {
                Url location=new Url(req.documentUrl); String host=location.getHost().toLowerCase();
                validUrl=host.endsWith('.amazonaws.com') && location.getPath().contains('/collaborative-collaborator/');
            }
            User_Documents__c existing;
            for(User_Documents__c doc:documents(member.Id))if(CollaborativeCollaborationRules.validDocument(doc) && doc.Document_Link__c==req.documentUrl){existing=doc;break;}
            if(existing==null && (!validUrl || String.isBlank(req.documentName) || !Pattern.matches('(?i).+\\.(pdf|doc|docx)$',req.documentName)))throw new InvitationException('Upload a PDF or Word support document before submitting.');
            updateRow.put('DocumentUploaded__c',true); update updateRow;
            if(existing==null)insert new User_Documents__c(Additional_Partcipant__c=member.Id,Proposal__c=member.Proposal__c,Stages__c='Full',User_Document_Name__c=req.documentName,Document_Link__c=req.documentUrl,Upload_Status__c='Submitted/Uploaded');
            CollaborativeCollaborationRules.refresh(new Set<Id>{member.Proposal__c});
            result.success=true;result.documentUrl=req.documentUrl;result.documentName=req.documentName;result.message='Collaborator details and support document submitted.';
        } catch(Exception ex) {Database.rollback(checkpoint);RestContext.response.statusCode=400;result.success=false;result.message=ex.getMessage();}
        return result;
    }
}