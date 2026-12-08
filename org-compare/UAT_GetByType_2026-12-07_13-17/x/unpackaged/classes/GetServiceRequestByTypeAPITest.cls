@isTest
private class GetServiceRequestByTypeAPITest {

    private static GetServiceRequestByTypeAPI.ServiceRequestResponse call(Map<String, String> params) {
        RestRequest req = new RestRequest();
        req.params.putAll(params);
        return GetServiceRequestByTypeAPI.buildResponse(req);
    }

    @isTest
    static void requiresContact() {
        System.assertEquals(false, call(new Map<String, String>()).success);
    }

    @isTest
    static void restEndpointWritesJson() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        RestRequest req = new RestRequest();
        req.params.put('contactId', c.Id);
        req.params.put('requestType', 'Transfer Funds');
        RestContext.request = req;
        RestContext.response = new RestResponse();
        GetServiceRequestByTypeAPI.getServiceRequests();
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(RestContext.response.responseBody.toString());
        System.assertEquals(true, body.get('success'));
    }

    @isTest
    static void rejectsUnknownType() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        System.assertEquals(false, call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'Nope' }).success);
    }

    @isTest
    static void returnsOnlyThatTypesFields() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Transfer Funds', Status__c = 'Pending',
            FromBudgetHead__c = 'Staff', To_Budget_Head__c = 'Equipment', Amount_INR__c = 500, Justification_Reason__c = 'Need');
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Maternity', Status__c = 'Pending');

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'Transfer Funds' });
        System.assertEquals(true, r.success);
        System.assertEquals(1, r.records.size());
        System.assertEquals('Staff', r.records[0].values.get('FromBudgetHead__c'));
        System.assertEquals(500, r.records[0].values.get('Amount_INR__c'));
        System.assert(!r.records[0].values.containsKey('Leave_Duration_in_Days__c'));
        System.assert(r.records[0].values.containsKey('To_Budget_Head__c'));
        System.assert(!r.records[0].values.containsKey('From__c'));
    }

    @isTest
    static void maternityReturnsJustificationReasonAndItsDocuments() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        Service_Request__c withDoc = new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Maternity',
            Status__c = 'Pending', Justification_Reason__c = 'Medical');
        Service_Request__c withoutDoc = new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Maternity', Status__c = 'Pending');
        insert new List<Service_Request__c>{ withDoc, withoutDoc };
        insert new User_Documents__c(Service_Request__c = withDoc.Id, Title__c = 'Supporting Document',
            User_Document_Name__c = 'proof.pdf', Document_Link__c = 'https://example.com/proof.pdf');

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id });
        System.assertEquals(2, r.records.size());
        for (GetServiceRequestByTypeAPI.RequestRecord rec : r.records) {
            System.assert(rec.values.containsKey('Justification_Reason__c'));
            System.assert(!rec.values.containsKey('Justification_for_Extension__c'));
            if (rec.id == withDoc.Id) {
                System.assertEquals('Medical', rec.values.get('Justification_Reason__c'));
                System.assertEquals(1, rec.documents.size());
                System.assertEquals('Supporting Document', rec.documents[0].title);
                System.assertEquals('proof.pdf', rec.documents[0].fileName);
                System.assertEquals('https://example.com/proof.pdf', rec.documents[0].documentLink);
            } else {
                System.assertEquals(0, rec.documents.size());
            }
        }
    }

    @isTest
    static void everyRequestTypeBuildsAValidQuery() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        for (Schema.PicklistEntry e : Service_Request__c.Request_Type__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => e.getValue() });
                System.assertEquals(true, r.success, e.getValue() + ': ' + r.message);
            }
        }
    }

    @isTest
    static void equipmentReplacementIncludesNewAndOldRecords() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Equipment__c oldItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'Old', Quantity__c = 2, Cost_per_Item__c = 100);
        insert oldItem;
        Equipment__c newItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'New', Quantity__c = 1,
            Cost_per_Item__c = 300, Old_Equipment_Id__c = oldItem.Id);
        insert newItem;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Equipment Modification', Equipment__c = newItem.Id);

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'Equipment Modification' });
        GetServiceRequestByTypeAPI.RelatedRecord related = r.records[0].related.get('Equipment__c');
        System.assertEquals('New', related.values.get('Equipment_Name__c'));
        System.assertEquals(300, related.values.get('Cost_per_Item__c'));
        System.assertEquals(oldItem.Id, related.oldId);
        System.assertEquals('Old', related.oldValues.get('Equipment_Name__c'));
    }

    @isTest
    static void staffModificationIncludesStaffBudget() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Staff_Budget__c oldBudget = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Job_Title__c = 'Technician');
        insert oldBudget;
        Staff_Budget__c newBudget = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Job_Title__c = 'Student',
            Staff_Budget_replaced_with__c = oldBudget.Id);
        insert newBudget;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Staff Modification', Staff_Budget__c = newBudget.Id);

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'Staff Modification' });
        GetServiceRequestByTypeAPI.RelatedRecord related = r.records[0].related.get('Staff_Budget__c');
        System.assertEquals('Student', related.values.get('Job_Title__c'));
        System.assertEquals('Technician', related.oldValues.get('Job_Title__c'));
    }

    @isTest
    static void visitMilestoneAndCollaborationAreIncluded() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        WOHI_Collaborator_Visit__c visit = new WOHI_Collaborator_Visit__c(Start_Date__c = Date.newInstance(2026, 10, 1), New_Start_Date__c = Date.newInstance(2026, 11, 1));
        insert visit;
        Project_Milestone__c milestone = new Project_Milestone__c(Milestone__c = 'M1', New_End_Date__c = Date.newInstance(2026, 12, 1));
        insert milestone;
        WOHI_Collaboration__c collaboration = new WOHI_Collaboration__c(FirstName__c = 'A');
        insert collaboration;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Work Outside Host Institution (WOHI) - Date Change', WOHI_Collaborator_Visit__c = visit.Id);
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Extension Request', Project_Milestone__c = milestone.Id);
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'External Sponsor Modification (WOHI)', WOHI_Collaboration__c = collaboration.Id);

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'Work Outside Host Institution (WOHI) - Date Change' });
        System.assertEquals(Date.newInstance(2026, 11, 1), r.records[0].related.get('WOHI_Collaborator_Visit__c').values.get('New_Start_Date__c'));
        r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'Extension Request' });
        System.assertEquals(Date.newInstance(2026, 12, 1), r.records[0].related.get('Project_Milestone__c').values.get('New_End_Date__c'));
        r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'External Sponsor Modification (WOHI)' });
        System.assertEquals(collaboration.Id, r.records[0].related.get('WOHI_Collaboration__c').id);
    }

    @isTest
    static void visitModificationReturnsDroppedVisitOrOldAndNewVisit() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        WOHI_Collaborator_Visit__c dropped = new WOHI_Collaborator_Visit__c(Name__c = 'Dropped Visit');
        WOHI_Collaborator_Visit__c oldVisit = new WOHI_Collaborator_Visit__c(Name__c = 'Old Visit');
        insert new List<WOHI_Collaborator_Visit__c>{ dropped, oldVisit };
        // Change_Request__c depends on Service_Request_Status2__c = 'Change Request'
        dropped.Service_Request_Status2__c = 'Change Request';
        dropped.Change_Request__c = 'Dropped';
        oldVisit.Service_Request_Status2__c = 'Change Request';
        oldVisit.Change_Request__c = 'Replaced';
        update new List<WOHI_Collaborator_Visit__c>{ dropped, oldVisit };
        WOHI_Collaborator_Visit__c newVisit = new WOHI_Collaborator_Visit__c(Name__c = 'New Visit',
            Service_Request_Status2__c = 'Change Request', Change_Request__c = 'Replaced',
            WOHI_Collaborator_Visit_Replaced_With__c = oldVisit.Id);
        insert newVisit;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'WOHI Visit Modification', Drop_Replace_Visit__c = 'Drop',
            Justification_Reason__c = 'Not needed', WOHI_Collaborator_Visit__c = dropped.Id);
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'WOHI Visit Modification', Drop_Replace_Visit__c = 'Replace',
            Justification_Reason__c = 'Swap', WOHI_Collaborator_Visit__c = newVisit.Id);

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'WOHI Visit Modification' });
        System.assert(r.success, r.message);
        System.assertEquals(2, r.records.size());
        for (GetServiceRequestByTypeAPI.RequestRecord rec : r.records) {
            GetServiceRequestByTypeAPI.RelatedRecord related = rec.related.get('WOHI_Collaborator_Visit__c');
            if (rec.values.get('Drop_Replace_Visit__c') == 'Drop') {
                System.assertEquals('Not needed', rec.values.get('Justification_Reason__c'));
                System.assertEquals('Dropped Visit', related.values.get('Name__c'));
                System.assertEquals('Dropped', related.values.get('Change_Request__c'));
                System.assertEquals(null, related.oldId);
            } else {
                System.assertEquals('Swap', rec.values.get('Justification_Reason__c'));
                System.assertEquals('New Visit', related.values.get('Name__c'));
                System.assertEquals(oldVisit.Id, related.oldId);
                System.assertEquals('Old Visit', related.oldValues.get('Name__c'));
            }
        }
    }

    @isTest
    static void sponsorReplaceReturnsNewAndOldCollaboration() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        WOHI_Collaboration__c oldSponsor = new WOHI_Collaboration__c(FirstName__c = 'Old');
        insert oldSponsor;
        WOHI_Collaboration__c newSponsor = new WOHI_Collaboration__c(FirstName__c = 'New', WOHI_Collaboration_Replace_With__c = oldSponsor.Id);
        insert newSponsor;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'External Sponsor Modification (WOHI)',
            Drop_replace_external_sponsor__c = 'Replace Existing Sponsor', WOHI_Collaboration__c = newSponsor.Id);

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'External Sponsor Modification (WOHI)' });
        System.assert(r.success, r.message);
        GetServiceRequestByTypeAPI.RelatedRecord related = r.records[0].related.get('WOHI_Collaboration__c');
        System.assertEquals(newSponsor.Id, related.id);
        System.assertEquals(oldSponsor.Id, related.oldId);
        System.assertEquals(oldSponsor.Id, [SELECT Id FROM WOHI_Collaboration__c WHERE Id = :related.oldId].Id);
    }

    @isTest
    static void withoutTypeReturnsAllTypesEachWithItsOwnFields() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Equipment__c item = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'Item', Quantity__c = 1);
        insert item;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Equipment Modification', Equipment__c = item.Id,
            What_is_the_change_proposed__c = 'Add equipment');
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Sickness',
            From__c = Date.newInstance(2026, 10, 7), To__c = Date.newInstance(2026, 10, 8));
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Transfer Funds', Amount_INR__c = 10);

        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id });
        System.assertEquals(true, r.success);
        System.assertEquals(null, r.requestType);
        System.assertEquals(3, r.records.size());
        for (GetServiceRequestByTypeAPI.RequestRecord rec : r.records) {
            String type = (String) rec.values.get('Request_Type__c');
            if (type == 'Equipment Modification') {
                System.assert(rec.values.containsKey('What_is_the_change_proposed__c'));
                System.assert(!rec.values.containsKey('From__c'));
                System.assert(!rec.values.containsKey('Amount_INR__c'));
                System.assertEquals(item.Id, rec.related.get('Equipment__c').id);
            } else if (type == 'Sickness') {
                System.assert(rec.values.containsKey('From__c'));
                System.assert(!rec.values.containsKey('What_is_the_change_proposed__c'));
                System.assert(rec.related.isEmpty());
            } else {
                System.assert(rec.values.containsKey('Amount_INR__c'));
                System.assert(!rec.values.containsKey('From__c'));
            }
        }
    }

    @isTest
    static void lookupNamesAreIncluded() {
        Contact c = new Contact(LastName = 'Applicant');
        insert c;
        Project_Milestone__c m = new Project_Milestone__c(Milestone__c = 'M1');
        insert m;
        insert new Service_Request__c(Applicant__c = c.Id, Request_Type__c = 'Extension Request', Project_Milestone__c = m.Id);
        GetServiceRequestByTypeAPI.ServiceRequestResponse r = call(new Map<String, String>{ 'contactId' => c.Id, 'requestType' => 'Extension Request' });
        System.assertEquals(m.Id, r.records[0].values.get('Project_Milestone__c'));
        System.assertNotEquals(null, r.records[0].values.get('Project_Milestone__c_Name'));
    }
}