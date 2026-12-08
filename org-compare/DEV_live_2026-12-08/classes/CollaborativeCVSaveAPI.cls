@RestResource(urlMapping='/saveCollaborativeCV')
global with sharing class CollaborativeCVSaveAPI {
    private class CVSaveException extends Exception {}
    private static final Set<String> SCHEMES = new Set<String>{
        'Multi_institutional_Collaborative_Grants_MCG', 'Catalytic_Collaborative_Grants_CCG', 'Career_Development_Grants_CDG'
    };
    private static final Map<String, Set<String>> ALLOWED = new Map<String, Set<String>>{
        'Applicant_Proposal_Association__c' => new Set<String>{'Research_Experience__c','Personal_Salary_Support__c','Other_Affiliations__c','No_Patents_or_Patent_Applications__c','No_Grants__c','CV_Completed__c'},
        'Employment_Details__c' => new Set<String>{'Start_Date__c','End_Date__c','Position__c','Organisation__c','Reporting_To__c','I_am_currently_working_here__c','Department__c','Roles_Responsibilities__c'},
        'Publications__c' => new Set<String>{'Title__c','Author_Names__c','Applicant_Role__c','Journal_Name__c','Date_of_Publication__c','Number_of_citations_at_present__c','PMID_DOI_URL__c','Citation__c','PMCID__c','Joint_Author__c','Lead_Author__c','Contributions__c','Sr_No__c'},
        'Patents__c' => new Set<String>{'Title__c','Patent_Number__c','Inventors__c','Filing_Granted_Date__c','Granted_Date__c','Granting_Agency_Country__c','Status__c'},
        'Existing_Grants__c' => new Set<String>{'Funding_Agency__c','Funding_Source__c','Title__c','Project_Title__c','Title_of_the_Project__c','Start_Date__c','End_Date__c','Total_Award_Amount__c','Amount__c','Currency_Picklist__c','Currency__c','Role_in_the_Project__c'},
        'Scheme_Section__c' => new Set<String>{'Reopen_Status__c'}
    };
    private static final Set<String> MIRRORABLE = new Set<String>{'Employment_Details__c','Publications__c','Patents__c','Existing_Grants__c'};

    @HttpPost
    global static Response save() {
        Response result = new Response();
        Savepoint checkpoint = Database.setSavepoint();
        Boolean previousBypass = GenericApplicantAssociationHandler.bypassAssociationSync;
        try {
            Request req = parseRequest(RestContext.request.requestBody.toString());
            if (req.proposalId == null || req.associationId == null || req.contactId == null || req.operations == null || req.expectedRows == null || req.mirrorObjects == null)
                throw new CVSaveException('Load a valid investigator CV before saving.');
            if (req.operations.size() > 60) throw new CVSaveException('This CV has too many changes for one save.');
            Applicant_Proposal_Association__c association = [SELECT Id, Contact__c, Proposal__c, Type__c, LastModifiedDate, No_Patents_or_Patent_Applications__c FROM Applicant_Proposal_Association__c WHERE Id = :req.associationId FOR UPDATE];
            if (association.Contact__c != req.contactId || association.Proposal__c != req.proposalId || association.Type__c != 'Applicant')
                throw new CVSaveException('This CV does not belong to the selected investigator and proposal.');
            if (req.expectedAssociationModified == null || association.LastModifiedDate.getTime() != req.expectedAssociationModified) throw new CVSaveException('This investigator CV changed. Close and reopen it before saving.');
            Contact profileLock = [SELECT Id FROM Contact WHERE Id = :req.contactId FOR UPDATE];
            Proposal__c proposal = [SELECT Id, Proposal_Status__c, RecordType.DeveloperName FROM Proposal__c WHERE Id = :req.proposalId];
            if (!SCHEMES.contains(proposal.RecordType.DeveloperName)) throw new CVSaveException('This endpoint supports MCG, CCG and CDG CVs only.');
            if (proposal.Proposal_Status__c != 'Draft') {
                List<Scheme_Section__c> reopened = [SELECT Id FROM Scheme_Section__c WHERE Applicant_Proposal_Association__c = :req.associationId AND Application_Stages__c = 'Full' AND Section_Name__c = 'Applicant CV' AND Reopen_Status__c = 'Reopen'];
                if (reopened.isEmpty()) throw new CVSaveException('The application must be Draft or this investigator CV must be reopened.');
            }
            Set<String> expectedScopes = new Set<String>();
            for (ExpectedRows expected : req.expectedRows) {
                if (!ALLOWED.containsKey(expected.objectName) || expected.objectName == 'Applicant_Proposal_Association__c' || expected.objectName == 'Scheme_Section__c' || expected.versions == null)
                    throw new CVSaveException('Invalid CV concurrency check.');
                if (expected.scope != 'application' && expected.scope != 'contact') throw new CVSaveException('Invalid CV scope.');
                if (expected.scope == 'contact' && !MIRRORABLE.contains(expected.objectName)) throw new CVSaveException('Invalid Contact CV scope.');
                String scopeKey = expected.objectName + ':' + expected.scope;
                if (expectedScopes.contains(scopeKey)) throw new CVSaveException('Duplicate CV concurrency check.');
                expectedScopes.add(scopeKey);
                Id associationId = req.associationId, contactId = req.contactId;
                String filter = expected.scope == 'application' ? 'Applicant_Proposal_Association__c = :associationId' : 'Contact__c = :contactId AND Applicant_Proposal_Association__c = null';
                List<SObject> current = Database.query('SELECT Id, LastModifiedDate FROM ' + expected.objectName + ' WHERE ' + filter + ' FOR UPDATE');
                if (current.size() != expected.versions.size()) throw new CVSaveException('The CV changed in Salesforce. Close and reopen it before saving.');
                for (SObject row : current) if (!expected.versions.containsKey((Id)row.get('Id')) || ((Datetime)row.get('LastModifiedDate')).getTime() != expected.versions.get((Id)row.get('Id')))
                    throw new CVSaveException('The CV changed in Salesforce. Close and reopen it before saving.');
            }
            for (String objectName : new List<String>{'Employment_Details__c','Publications__c','Patents__c','Existing_Grants__c'})
                if (!expectedScopes.contains(objectName + ':application')) throw new CVSaveException('Missing application CV concurrency check.');
            Set<String> mirrors = new Set<String>(req.mirrorObjects);
            // "No grants" ticked: the portal leaves Existing_Grants__c out of mirrorObjects so the Contact's reusable grants are not deleted.
            // Value comes from the association PATCH in this request, else the saved value.
            Boolean noGrants = null;
            for (Operation op : req.operations)
                if (op.objectName == 'Applicant_Proposal_Association__c' && op.action == 'PATCH' && op.fields != null && op.fields.containsKey('No_Grants__c')) noGrants = String.valueOf(op.fields.get('No_Grants__c')) == 'true';
            if (noGrants == null) {
                noGrants = false;
                if (Applicant_Proposal_Association__c.SObjectType.getDescribe().fields.getMap().get('No_Grants__c').getDescribe().isAccessible()) {
                    Id savedAssociationId = req.associationId;
                    noGrants = String.valueOf(Database.query('SELECT No_Grants__c FROM Applicant_Proposal_Association__c WHERE Id = :savedAssociationId').get(0).get('No_Grants__c')) == 'true';
                }
            }
            if (!mirrors.contains('Employment_Details__c') || !mirrors.contains('Publications__c') || (!noGrants && !mirrors.contains('Existing_Grants__c'))) throw new CVSaveException('Work experience, publications and existing grants must also save to Contact.');
            for (String objectName : mirrors) if (!MIRRORABLE.contains(objectName) || !expectedScopes.contains(objectName + ':contact')) throw new CVSaveException('Missing Contact CV concurrency check.');
            GenericApplicantAssociationHandler.bypassAssociationSync = true;
            Set<Id> changed = new Set<Id>();
            for (Operation op : req.operations) {
                if (!ALLOWED.containsKey(op.objectName) || op.fields == null || !new Set<String>{'POST','PATCH','DELETE'}.contains(op.action)) throw new CVSaveException('Invalid CV operation.');
                Schema.SObjectType objectType = Schema.getGlobalDescribe().get(op.objectName);
                if (op.objectName == 'Applicant_Proposal_Association__c') {
                    if (op.action != 'PATCH' || op.recordId != req.associationId) throw new CVSaveException('Invalid investigator update.');
                } else if (op.objectName == 'Scheme_Section__c') {
                    if (op.action != 'PATCH') throw new CVSaveException('Invalid reopen update.');
                    Scheme_Section__c section = [SELECT Applicant_Proposal_Association__c, Section_Name__c, Application_Stages__c FROM Scheme_Section__c WHERE Id = :op.recordId];
                    if (section.Applicant_Proposal_Association__c != req.associationId || section.Section_Name__c != 'Applicant CV' || section.Application_Stages__c != 'Full') throw new CVSaveException('The section does not belong to this investigator CV.');
                } else if (op.recordId != null) {
                    Id recordId = op.recordId;
                    List<SObject> owned = Database.query('SELECT Id, Applicant_Proposal_Association__c FROM ' + op.objectName + ' WHERE Id = :recordId');
                    if (owned.size() != 1 || owned[0].get('Applicant_Proposal_Association__c') != req.associationId) throw new CVSaveException('A CV row belongs to another application.');
                }
                if (op.recordId != null && !changed.add(op.recordId)) throw new CVSaveException('A CV row was requested more than once.');
                if (op.action == 'DELETE') {
                    if (!objectType.getDescribe().isDeletable()) throw new CVSaveException('CV row deletion is not permitted.');
                    delete objectType.newSObject(op.recordId);
                    continue;
                }
                SObject target = objectType.newSObject(op.recordId);
                Map<String, Schema.SObjectField> definitions = objectType.getDescribe().fields.getMap();
                Boolean creating = op.action == 'POST';
                if (creating != (op.recordId == null)) throw new CVSaveException('Invalid CV record identifier.');
                if (creating ? !objectType.getDescribe().isCreateable() : !objectType.getDescribe().isUpdateable()) throw new CVSaveException('CV saving is not permitted.');
                for (String fieldName : op.fields.keySet()) {
                    if (fieldName == 'Applicant_Proposal_Association__c') { if (op.fields.get(fieldName) != String.valueOf(req.associationId)) throw new CVSaveException('Invalid application lookup.'); continue; }
                    if (!ALLOWED.get(op.objectName).contains(fieldName) || !definitions.containsKey(fieldName)) throw new CVSaveException('Unsupported CV field: ' + fieldName);
                    Schema.DescribeFieldResult field = definitions.get(fieldName).getDescribe();
                    if (creating ? !field.isCreateable() : !field.isUpdateable()) throw new CVSaveException('CV field is not writable: ' + fieldName);
                    Object value = op.fields.get(fieldName);
                    if (value != null && field.getType() == Schema.DisplayType.Date) value = Date.valueOf(String.valueOf(value));
                    target.put(fieldName, value);
                }
                if (op.objectName != 'Applicant_Proposal_Association__c' && op.objectName != 'Scheme_Section__c') {
                    target.put('Applicant_Proposal_Association__c', req.associationId);
                    target.put('Contact__c', null);
                }
                if (creating) insert target; else update target;
            }
            for (String objectName : mirrors) {
                Id associationId = req.associationId, contactId = req.contactId;
                Schema.DescribeSObjectResult description = Schema.getGlobalDescribe().get(objectName).getDescribe();
                if (!description.isCreateable() || !description.isDeletable()) throw new CVSaveException('Contact CV synchronization is not permitted.');
                List<String> copyFields = new List<String>();
                for (String name : ALLOWED.get(objectName)) if (description.fields.getMap().containsKey(name) && description.fields.getMap().get(name).getDescribe().isCreateable() && description.fields.getMap().get(name).getDescribe().isAccessible()) copyFields.add(name);
                List<SObject> snapshotRows = Database.query('SELECT Id, ' + String.join(copyFields, ',') + ' FROM ' + objectName + ' WHERE Applicant_Proposal_Association__c = :associationId');
                List<SObject> oldProfile = Database.query('SELECT Id FROM ' + objectName + ' WHERE Contact__c = :contactId AND Applicant_Proposal_Association__c = null');
                delete oldProfile;
                List<SObject> copies = new List<SObject>();
                for (SObject row : snapshotRows) { SObject copy = row.clone(false, false, false, false); copy.put('Contact__c', req.contactId); copies.add(copy); }
                insert copies;
            }
            result.success = true;
            result.message = 'CV saved to the application and Contact.';
        } catch (Exception ex) {
            Database.rollback(checkpoint);
            result.success = false;
            result.message = ex.getMessage();
        } finally {
            GenericApplicantAssociationHandler.bypassAssociationSync = previousBypass;
        }
        return result;
    }
    // Operation fields contain mixed JSON values. Apex cannot deserialize
    // Map<String,Object> through JSON.deserialize(..., Request.class).
    private static Request parseRequest(String body) {
        Map<String,Object> values = (Map<String,Object>)JSON.deserializeUntyped(body);
        Request req = new Request();
        req.proposalId = (Id)(String)values.get('proposalId');
        req.associationId = (Id)(String)values.get('associationId');
        req.contactId = (Id)(String)values.get('contactId');
        if (values.get('expectedAssociationModified') != null) req.expectedAssociationModified = Decimal.valueOf(String.valueOf(values.get('expectedAssociationModified'))).longValue();
        if (values.get('mirrorObjects') != null) {
            req.mirrorObjects = new List<String>();
            for (Object name : (List<Object>)values.get('mirrorObjects')) req.mirrorObjects.add((String)name);
        }
        if (values.get('operations') != null) {
            req.operations = new List<Operation>();
            for (Object entry : (List<Object>)values.get('operations')) {
                Map<String,Object> item = (Map<String,Object>)entry;
                Operation op = new Operation();
                op.action = (String)item.get('action'); op.objectName = (String)item.get('objectName');
                op.recordId = (Id)(String)item.get('recordId'); op.fields = (Map<String,Object>)item.get('fields');
                req.operations.add(op);
            }
        }
        if (values.get('expectedRows') != null) {
            req.expectedRows = new List<ExpectedRows>();
            for (Object entry : (List<Object>)values.get('expectedRows')) {
                Map<String,Object> item = (Map<String,Object>)entry;
                ExpectedRows expected = new ExpectedRows();
                expected.objectName = (String)item.get('objectName'); expected.scope = (String)item.get('scope');
                if (item.get('versions') != null) {
                    expected.versions = new Map<Id,Long>();
                    Map<String,Object> versions = (Map<String,Object>)item.get('versions');
                    for (String key : versions.keySet()) expected.versions.put((Id)key, Decimal.valueOf(String.valueOf(versions.get(key))).longValue());
                }
                req.expectedRows.add(expected);
            }
        }
        return req;
    }
    global class Request { public Id proposalId; public Id associationId; public Id contactId; public Long expectedAssociationModified; public List<Operation> operations; public List<String> mirrorObjects; public List<ExpectedRows> expectedRows; }
    global class Operation { public String action; public String objectName; public Id recordId; public Map<String,Object> fields; }
    global class ExpectedRows { public String objectName; public String scope; public Map<Id,Long> versions; }
    global class Response { public Boolean success; public String message; }
}