/**
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 * Class Name      : WohiVisitModificationAPI
 * Author          : <YourName>
 * Created Date    : Nov 05, 2026
 * Last Modified By: <YourName>
 * Last Modified On: Nov 05, 2026
 * Description     : Custom Apex REST API for the "WOHI Visit Modification" service request.
 *                   POST /services/apexrest/wohiVisitModification
 *                   Body: { "action": "Drop", "proposalId": "<Proposal__c Id>",
 *                           "contactId": "<Contact Id>", "visitId": "<WOHI_Collaborator_Visit__c Id>",
 *                           "justificationReason": "<required - saved on Service_Request__c.Justification_Reason__c>" }
 *                   Drop    : flags the existing visit (Change Request / Dropped) and creates a
 *                             Service_Request__c tagged to that visit — all-or-nothing.
 *                   Replace : body also carries the new visit - { name, position, organisation, aim,
 *                             startDate, endDate (yyyy-MM-dd) }. Creates the new visit (same collaboration
 *                             and Year/Travel type as the old one), flags the old visit
 *                             (Change Request / Replaced; the NEW visit's Replaced With = old visit) and creates a
 *                             Service_Request__c tagged to the NEW visit - all-or-nothing.
 *
 * Change History  :
 *  Date          │   Author     │   Change
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 *  Nov 05, 2026  │ <YourName>   │ Initial version (Drop)
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 */
@RestResource(urlMapping='/wohiVisitModification/*')
global without sharing class WohiVisitModificationAPI {

    private static final String REQUEST_TYPE   = 'WOHI Visit Modification';
    private static final String STATUS_CHANGE  = 'Change Request';
    private static final String CHANGE_DROPPED = 'Dropped';
    private static final String CHANGE_REPLACED = 'Replaced';

    global class RequestWrapper {
        global String action;
        global String proposalId;
        global String contactId;
        global String visitId;
        global String justificationReason;   // required for Drop and Replace -> Service_Request__c.Justification_Reason__c
        // Replace only - details of the new visit
        global String name;
        global String position;
        global String organisation;
        global String aim;
        global String startDate;
        global String endDate;
    }

    global class ResponseWrapper {
        global Boolean success = false;
        global String message;
        global String serviceRequestId;
        global String visitId;
        global String newVisitId;
    }

    @HttpPost
    global static ResponseWrapper handlePost() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            if (req.requestBody == null || String.isBlank(req.requestBody.toString())) {
                return fail(response, 'Request body is required.');
            }
            RequestWrapper input = (RequestWrapper) JSON.deserialize(req.requestBody.toString(), RequestWrapper.class);

            if (String.isBlank(input.action)) {
                return fail(response, 'action is required.');
            }
            if (input.action.equalsIgnoreCase('Drop')) {
                return dropVisit(input, response);
            }
            if (input.action.equalsIgnoreCase('Replace')) {
                return replaceVisit(input, response);
            }
            return fail(response, 'Unsupported action: ' + input.action);
        } catch (Exception e) {
            return fail(response, e.getMessage());
        }
    }

    private static ResponseWrapper dropVisit(RequestWrapper input, ResponseWrapper response) {
        if (String.isBlank(input.proposalId)) return fail(response, 'proposalId is required.');
        if (String.isBlank(input.contactId))  return fail(response, 'contactId is required.');
        if (String.isBlank(input.visitId))    return fail(response, 'visitId is required.');
        if (String.isBlank(input.justificationReason)) return fail(response, 'justificationReason is required.');

        List<WOHI_Collaborator_Visit__c> visits = [
            SELECT Id, Service_Request_Status2__c
            FROM WOHI_Collaborator_Visit__c
            WHERE Id = :input.visitId
            LIMIT 1
        ];
        if (visits.isEmpty()) {
            return fail(response, 'No WOHI Collaborator Visit found for the given visitId.');
        }
        WOHI_Collaborator_Visit__c visit = visits[0];

        // Duplicate guard: a visit with a pending change request cannot be changed again.
        if (visit.Service_Request_Status2__c == STATUS_CHANGE) {
            return fail(response, 'A change request is already pending for this visit.');
        }

        Savepoint sp = Database.setSavepoint();
        try {
            visit.Service_Request_Status2__c = STATUS_CHANGE;
            visit.Change_Request__c          = CHANGE_DROPPED;
            update visit;

            Service_Request__c sr = new Service_Request__c(
                Active_Grant__c            = input.proposalId,
                Request_Type__c            = REQUEST_TYPE,
                Applicant__c               = input.contactId,
                WOHI_Collaborator_Visit__c = visit.Id,
                Drop_Replace_Visit__c      = 'Drop',
                Justification_Reason__c    = input.justificationReason,
                Status__c 				   = 'Under Approval'
            );
            insert sr;

            response.success          = true;
            response.message          = 'Service Request created successfully.';
            response.serviceRequestId = sr.Id;
            response.visitId          = visit.Id;
        } catch (Exception e) {
            Database.rollback(sp);
            return fail(response, e.getMessage());
        }
        return response;
    }

    private static ResponseWrapper replaceVisit(RequestWrapper input, ResponseWrapper response) {
        if (String.isBlank(input.proposalId)) return fail(response, 'proposalId is required.');
        if (String.isBlank(input.contactId))  return fail(response, 'contactId is required.');
        if (String.isBlank(input.visitId))    return fail(response, 'visitId is required.');
        if (String.isBlank(input.justificationReason)) return fail(response, 'justificationReason is required.');
        if (String.isBlank(input.name) || String.isBlank(input.position) || String.isBlank(input.organisation)
            || String.isBlank(input.aim) || String.isBlank(input.startDate) || String.isBlank(input.endDate)) {
            return fail(response, 'name, position, organisation, aim, startDate and endDate are required.');
        }

        Date startDt;
        Date endDt;
        try {
            startDt = Date.valueOf(input.startDate);
            endDt   = Date.valueOf(input.endDate);
        } catch (Exception e) {
            return fail(response, 'startDate and endDate must be in yyyy-MM-dd format.');
        }
        if (endDt <= startDt) {
            return fail(response, 'endDate must be after startDate.');
        }

        List<WOHI_Collaborator_Visit__c> visits = [
            SELECT Id, Service_Request_Status2__c, WOHI_Collaboration__c, Year__c, Travel_type__c
            FROM WOHI_Collaborator_Visit__c
            WHERE Id = :input.visitId
            LIMIT 1
        ];
        if (visits.isEmpty()) {
            return fail(response, 'No WOHI Collaborator Visit found for the given visitId.');
        }
        WOHI_Collaborator_Visit__c oldVisit = visits[0];

        if (oldVisit.Service_Request_Status2__c == STATUS_CHANGE) {
            return fail(response, 'A change request is already pending for this visit.');
        }

        Savepoint sp = Database.setSavepoint();
        try {
            // 1. New visit - under the same collaboration, Year / Travel type carried over.
            WOHI_Collaborator_Visit__c newVisit = new WOHI_Collaborator_Visit__c(
                WOHI_Collaboration__c                   = oldVisit.WOHI_Collaboration__c,
                Name__c                                 = input.name,
                Position__c                             = input.position,
                Organisation__c                         = input.organisation,
                Visit_is_related_to_Aim_Objective_No__c = input.aim,
                Start_Date__c                           = startDt,
                End_Date__c                             = endDt,
                Year__c                                 = oldVisit.Year__c,
                Travel_type__c                          = oldVisit.Travel_type__c,
                Service_Request_Status2__c              = STATUS_CHANGE,
                Change_Request__c                       = CHANGE_REPLACED,
                Service_Request_Status__c				= 'Inactive',
                WOHI_Collaborator_Visit_Replaced_With__c = oldVisit.Id   // new visit -> old visit it replaces
            );
            insert newVisit;

            // 2. Old visit - flag as replaced.
            oldVisit.Service_Request_Status2__c = STATUS_CHANGE;
            oldVisit.Change_Request__c          = CHANGE_REPLACED;
            update oldVisit;

            // 3. Service Request - tagged to the new visit.
            Service_Request__c sr = new Service_Request__c(
                Active_Grant__c            = input.proposalId,
                Request_Type__c            = REQUEST_TYPE,
                Applicant__c               = input.contactId,
                WOHI_Collaborator_Visit__c = newVisit.Id,
                Drop_Replace_Visit__c      = 'Replace',
                Justification_Reason__c    = input.justificationReason,
                Status__c 				   = 'Under Approval'
            );
            insert sr;

            response.success          = true;
            response.message          = 'Service Request created successfully.';
            response.serviceRequestId = sr.Id;
            response.visitId          = oldVisit.Id;
            response.newVisitId       = newVisit.Id;
        } catch (Exception e) {
            Database.rollback(sp);
            return fail(response, e.getMessage());
        }
        return response;
    }

    private static ResponseWrapper fail(ResponseWrapper response, String message) {
        response.success = false;
        response.message = message;
        return response;
    }
}