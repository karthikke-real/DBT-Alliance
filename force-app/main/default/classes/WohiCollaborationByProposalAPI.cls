/**
 * GET /services/apexrest/wohiCollaborationByProposal?proposalId=<Proposal__c Id>
 *
 * wohiCollaborations: coordinator APA, Roles__c = External Sponsor, WOHI_Status__c = Active,
 * every field, plus child visits with Service_Request_Status__c = Active.
 *
 * WOHI data is limited to collaborations whose Applicant_Proposal_Association__c has
 * Is_Coordinator__c = true for the given proposal.
 *
 * "Wohi visit service request": WOHI_Collaboration__c for the same proposal whose
 * Roles__c = External Sponsor and Type__c = WOHI, every field.
 */
@RestResource(urlMapping='/wohiCollaborationByProposal')
global with sharing class WohiCollaborationByProposalAPI {

    private static final String LIST_WOHI_VISIT_SERVICE_REQUEST = 'Wohi visit service request';
    private static final String WOHI_STATUS_ACTIVE = 'Active';
    private static final String VISIT_STATUS_ACTIVE = 'Active';
    private static final String ROLE_EXTERNAL_SPONSOR = 'External Sponsor';
    private static final String TYPE_WOHI = 'WOHI';

    @HttpGet
    global static void getCollaborations() {
        Map<String, Object> response = new Map<String, Object>();
        response.put('success', false);
        response.put('wohiCollaborations', new List<Object>());
        response.put(LIST_WOHI_VISIT_SERVICE_REQUEST, new List<Object>());
        try {
            Id proposalId = toId(RestContext.request.params.get('proposalId'), Proposal__c.SObjectType);
            if (proposalId == null) {
                send(response, 400, 'A valid proposalId is required.');
                return;
            }
            List<Proposal__c> proposals = [SELECT Id, Name FROM Proposal__c WHERE Id = :proposalId];
            if (proposals.isEmpty()) {
                send(response, 404, 'No proposal found for the given proposalId.');
                return;
            }
            Proposal__c proposal = proposals[0];
            response.put('proposalId', proposal.Id);
            response.put('proposalName', proposal.Name);

            List<String> collabFields = allFieldNames(WOHI_Collaboration__c.SObjectType);
            String collabSelect = String.join(collabFields, ', ');

            List<SObject> activeCollabs = Database.query(
                'SELECT ' + collabSelect +
                ' FROM WOHI_Collaboration__c' +
                ' WHERE Applicant_Proposal_Association__r.Proposal__c = :proposalId' +
                ' AND Applicant_Proposal_Association__r.Is_Coordinator__c = true' +
                ' AND Roles__c = :ROLE_EXTERNAL_SPONSOR' +
                ' AND WOHI_Status__c = :WOHI_STATUS_ACTIVE' +
                ' ORDER BY CreatedDate ASC'
            );

            Map<Id, Map<String, Object>> collabById = new Map<Id, Map<String, Object>>();
            List<Object> collaborationRows = new List<Object>();
            for (SObject collab : activeCollabs) {
                Map<String, Object> row = toMap(collab, collabFields);
                row.put('visits', new List<Object>());
                collabById.put(collab.Id, row);
                collaborationRows.add(row);
            }

            if (!collabById.isEmpty()) {
                Set<Id> collabIds = collabById.keySet();
                List<String> visitFields = allFieldNames(WOHI_Collaborator_Visit__c.SObjectType);
                List<SObject> visits = Database.query(
                    'SELECT ' + String.join(visitFields, ', ') +
                    ' FROM WOHI_Collaborator_Visit__c' +
                    ' WHERE WOHI_Collaboration__c IN :collabIds' +
                    ' AND Service_Request_Status__c = :VISIT_STATUS_ACTIVE' +
                    ' ORDER BY CreatedDate ASC'
                );
                for (SObject visit : visits) {
                    Map<String, Object> parent = collabById.get((Id) visit.get('WOHI_Collaboration__c'));
                    ((List<Object>) parent.get('visits')).add(toMap(visit, visitFields));
                }
            }

            List<SObject> sponsorCollabs = Database.query(
                'SELECT ' + collabSelect +
                ' FROM WOHI_Collaboration__c' +
                ' WHERE Applicant_Proposal_Association__r.Proposal__c = :proposalId' +
                ' AND Applicant_Proposal_Association__r.Is_Coordinator__c = true' +
                ' AND Roles__c = :ROLE_EXTERNAL_SPONSOR' +
                ' AND Type__c = :TYPE_WOHI' +
                ' ORDER BY CreatedDate ASC'
            );
            List<Object> serviceRequestRows = new List<Object>();
            for (SObject collab : sponsorCollabs) {
                serviceRequestRows.add(toMap(collab, collabFields));
            }

            response.put('wohiCollaborations', collaborationRows);
            response.put('wohiCollaborationCount', collaborationRows.size());
            response.put(LIST_WOHI_VISIT_SERVICE_REQUEST, serviceRequestRows);
            response.put('success', true);
            send(response, 200, 'OK');
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, e.getMessage() + '\n' + e.getStackTraceString());
            response.put('success', false);
            send(response, 500, 'Unable to retrieve WOHI collaborations: ' + e.getMessage());
        }
    }

    private static List<String> allFieldNames(Schema.SObjectType objectType) {
        List<String> fieldNames = new List<String>();
        for (Schema.SObjectField field : objectType.getDescribe().fields.getMap().values()) {
            Schema.DescribeFieldResult described = field.getDescribe();
            if (described.isAccessible()) {
                fieldNames.add(described.getName());
            }
        }
        fieldNames.sort();
        return fieldNames;
    }

    private static Map<String, Object> toMap(SObject record, List<String> fieldNames) {
        Map<String, Object> values = new Map<String, Object>();
        for (String fieldName : fieldNames) {
            values.put(fieldName, record.get(fieldName));
        }
        return values;
    }

    private static Id toId(String value, Schema.SObjectType expectedType) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            Id recordId = Id.valueOf(value.trim());
            return recordId.getSObjectType() == expectedType ? recordId : null;
        } catch (Exception e) {
            return null;
        }
    }

    private static void send(Map<String, Object> response, Integer statusCode, String message) {
        response.put('statusCode', statusCode);
        response.put('message', message);
        RestContext.response.statusCode = statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(response));
    }
}