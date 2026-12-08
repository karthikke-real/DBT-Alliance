/**
 * PATCH /services/apexrest/ProposalExtension?proposalId=<Proposal__c Id>
 * proposalExtendedDate is saved in Proposal__c.Proposal_Extended_Date__c.
 * Every item in projectMilestones creates a new milestone under the proposal; existing milestones are never
 * changed. Milestone__c is required. Allowed fields are in MILESTONE_FIELDS.
 * All changes are saved together: if any one fails, nothing is saved.
 */
@RestResource(urlMapping='/ProposalExtension')
global with sharing class ProposalExtensionAPI {

    private static final List<Schema.SObjectField> MILESTONE_FIELDS = new List<Schema.SObjectField>{
        Project_Milestone__c.Milestone__c,
        Project_Milestone__c.Deliverables_mapped_to_the_objective__c,
        Project_Milestone__c.Start_Date__c,
        Project_Milestone__c.End_Date__c,
        Project_Milestone__c.New_Start_Date__c,
        Project_Milestone__c.New_End_Date__c,
        Project_Milestone__c.Location_Expected_to_Deliver_Milestone__c,
        Project_Milestone__c.Status__c,
        Project_Milestone__c.Project_Milestone_Status__c,
        Project_Milestone__c.Milestone_Delayed__c
    };

    @HttpPatch
    global static void updateProposal() {
        UpdateResponse response = new UpdateResponse();
        Savepoint beforeChanges = Database.setSavepoint();
        try {
            Map<String, Object> body = parseBody();
            for (String key : body.keySet()) {
                if (!new Set<String>{ 'proposalId', 'proposalExtendedDate', 'projectMilestones' }.contains(key)) {
                    throw new RequestException('Unknown property: ' + key);
                }
            }
            // proposalId comes from the URL; it is still accepted in the body
            String urlProposalId = RestContext.request.params.get('proposalId');
            Id proposalId = toId(
                String.isNotBlank(urlProposalId) ? (Object) urlProposalId : body.get('proposalId'),
                Proposal__c.SObjectType
            );
            if (proposalId == null) {
                throw new RequestException('A valid proposalId is required.');
            }
            if (body.containsKey('proposalId') && toId(body.get('proposalId'), Proposal__c.SObjectType) != proposalId) {
                throw new RequestException('proposalId in the body does not match the one in the URL.');
            }
            Boolean changesEndDate = body.containsKey('proposalExtendedDate');
            Boolean changesMilestones = body.containsKey('projectMilestones');
            if (!changesEndDate && !changesMilestones) {
                throw new RequestException('Send proposalExtendedDate, projectMilestones or both.');
            }

            List<Proposal__c> proposals = [
                SELECT Id, Name, Proposed_End_Date__c FROM Proposal__c WHERE Id = :proposalId
            ];
            if (proposals.isEmpty()) {
                send(response, 404, 'No proposal found for the given proposalId.');
                return;
            }

            // validate everything before saving anything
            Proposal__c proposalChange;
            if (changesEndDate) {
                proposalChange = buildProposalChange(proposals[0], body.get('proposalExtendedDate'));
            }
            List<Project_Milestone__c> newMilestones = new List<Project_Milestone__c>();
            if (changesMilestones) {
                newMilestones = buildNewMilestones(proposalId, body.get('projectMilestones'));
            }

            // user mode: the caller's object, field and record permissions apply to the writes
            if (proposalChange != null) {
                update as user proposalChange;
            }
            if (!newMilestones.isEmpty()) {
                insert as user newMilestones;
            }

            Proposal__c saved = [
                SELECT Id, Name, Proposal_Extended_Date__c
                FROM Proposal__c
                WHERE Id = :proposalId
            ];
            response.proposalId = saved.Id;
            response.proposalName = saved.Name;
            response.proposalExtendedDate = saved.Proposal_Extended_Date__c;
            for (Project_Milestone__c milestone : newMilestones) {
                response.createdMilestoneIds.add(milestone.Id);
            }
            response.success = true;
            send(response, 200, 'Saved successfully.');
        } catch (RequestException e) {
            Database.rollback(beforeChanges);
            send(response, 400, e.getMessage());
        } catch (DmlException e) {
            // validation rules, triggers, flows and permissions
            Database.rollback(beforeChanges);
            String failedRecord = e.getDmlId(0) == null ? 'a new record' : 'record ' + e.getDmlId(0);
            send(response, 400, 'Save failed for ' + failedRecord + ': ' + e.getDmlMessage(0));
        } catch (Exception e) {
            Database.rollback(beforeChanges);
            System.debug(LoggingLevel.ERROR, e.getMessage() + '\n' + e.getStackTraceString());
            send(response, 500, 'Unable to save: ' + e.getMessage());
        }
    }

    private static Map<String, Object> parseBody() {
        Blob requestBody = RestContext.request.requestBody;
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(requestBody.toString());
            if (body != null) {
                return body;
            }
        } catch (Exception e) {
            throw new RequestException('The request body must be a JSON object.');
        }
        throw new RequestException('The request body must be a JSON object.');
    }

    private static Proposal__c buildProposalChange(Proposal__c proposal, Object value) {
        Date extendedDate = toDate(value, 'proposalExtendedDate');
        if (extendedDate == null) {
            throw new RequestException('proposalExtendedDate cannot be empty.');
        }
        if (proposal.Proposed_End_Date__c != null && extendedDate < proposal.Proposed_End_Date__c) {
            throw new RequestException('proposalExtendedDate cannot be before the Proposed End Date ' +
                String.valueOf(proposal.Proposed_End_Date__c) + '.');
        }
        return new Proposal__c(Id = proposal.Id, Proposal_Extended_Date__c = extendedDate);
    }

    private static List<Project_Milestone__c> buildNewMilestones(Id proposalId, Object value) {
        if (!(value instanceof List<Object>) || ((List<Object>) value).isEmpty()) {
            throw new RequestException('projectMilestones must be a non-empty list.');
        }
        Map<String, Schema.SObjectField> allowed = new Map<String, Schema.SObjectField>();
        for (Schema.SObjectField field : MILESTONE_FIELDS) {
            allowed.put(field.getDescribe().getName(), field);
        }

        List<Project_Milestone__c> milestones = new List<Project_Milestone__c>();
        for (Object item : (List<Object>) value) {
            if (!(item instanceof Map<String, Object>)) {
                throw new RequestException('Each project milestone must be a JSON object.');
            }
            Map<String, Object> values = (Map<String, Object>) item;
            if (values.containsKey('Id')) {
                throw new RequestException('Do not send Id: this API only creates new project milestones.');
            }
            Project_Milestone__c milestone = new Project_Milestone__c(Proposal__c = proposalId);
            for (String fieldName : values.keySet()) {
                if (!allowed.containsKey(fieldName)) {
                    throw new RequestException('Field is not allowed: ' + fieldName);
                }
                milestone.put(allowed.get(fieldName), convert(values.get(fieldName), allowed.get(fieldName)));
            }
            if (String.isBlank(milestone.Milestone__c)) {
                throw new RequestException('Milestone__c is required to create a project milestone.');
            }
            milestones.add(milestone);
        }
        return milestones;
    }

    private static Object convert(Object value, Schema.SObjectField field) {
        Schema.DescribeFieldResult describe = field.getDescribe();
        String fieldName = describe.getName();
        if (describe.getType() == Schema.DisplayType.BOOLEAN) {
            if (value instanceof Boolean) {
                return value;
            }
            throw new RequestException(fieldName + ' must be true or false.');
        }
        if (describe.getType() == Schema.DisplayType.DATE) {
            return toDate(value, fieldName);
        }
        if (value == null) {
            return null;
        }
        if (!(value instanceof String)) {
            throw new RequestException(fieldName + ' must be text.');
        }
        if (describe.getType() == Schema.DisplayType.PICKLIST) {
            List<String> options = new List<String>();
            for (Schema.PicklistEntry entry : describe.getPicklistValues()) {
                if (entry.isActive()) {
                    if (entry.getValue() == (String) value) {
                        return entry.getValue();
                    }
                    options.add(entry.getValue());
                }
            }
            throw new RequestException(fieldName + ' must be one of: ' + String.join(options, ', '));
        }
        return value;
    }

    // null for an empty value; error for anything that is not a real yyyy-MM-dd date
    private static Date toDate(Object value, String name) {
        if (value == null || value == '') {
            return null;
        }
        String text = String.valueOf(value);
        if (Pattern.matches('\\d{4}-\\d{2}-\\d{2}', text)) {
            List<String> parts = text.split('-');
            Date result = Date.newInstance(
                Integer.valueOf(parts[0]), Integer.valueOf(parts[1]), Integer.valueOf(parts[2]));
            // newInstance rolls invalid days into the next month, so compare it back
            if (result.month() == Integer.valueOf(parts[1]) && result.day() == Integer.valueOf(parts[2])) {
                return result;
            }
        }
        throw new RequestException(name + ' must be a valid date in yyyy-MM-dd format.');
    }

    private static Id toId(Object value, Schema.SObjectType expectedType) {
        if (!(value instanceof String) || String.isBlank((String) value)) {
            return null;
        }
        try {
            Id recordId = Id.valueOf(((String) value).trim());
            return recordId.getSObjectType() == expectedType ? recordId : null;
        } catch (Exception e) {
            return null;
        }
    }

    private static void send(UpdateResponse response, Integer statusCode, String message) {
        response.statusCode = statusCode;
        response.message = message;
        RestContext.response.statusCode = statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(response));
    }

    public class RequestException extends Exception {}

    public class UpdateResponse {
        public Boolean success = false;
        public Integer statusCode;
        public String message;
        public Id proposalId;
        public String proposalName;
        public Date proposalExtendedDate;
        public List<Id> createdMilestoneIds = new List<Id>();
    }
}