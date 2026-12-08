@RestResource(urlMapping='/GetNomineeDetails/*')
global without sharing class GetNomineeDetailsAPI {

    private static final String TYPE_NOMINEE = 'Nominee';

    // ---------- Response wrapper (flat) ----------
    global class NomineeResponse {
        global Boolean success;
        global String message;

        global String proposalId;
        global String apaId;
        global String contactId;
        global String accountId;
        global String organisationName;             // Account.Name

        global String salutation;
        global String firstName;
        global String lastName;
        global String gender;
        global String birthdate;                    // yyyy-MM-dd
        global String nationality;
        global String position;
        global String department;                   // Contact.Department

        global String mailingStreet;                // "Complete Address"
        global String mailingCity;
        global String mailingState;
        global String mailingPostalCode;
        global String mailingCountry;

        global String phone;
        global String email;

        global Decimal researchExperienceYears;     // Applicant_Proposal_Association__c.RM_Experience_in_Year__c
        global Decimal researchExperienceMonths;    // Applicant_Proposal_Association__c.RM_Experience_in_Month__c

        global Boolean notifyThroughEmail;          // Applicant_Proposal_Association__c.Notify_through_Email__c
    }

    /**
     * GET /services/apexrest/GetNomineeDetails?proposalId=<Id>[&contactId=<Id>]
     *  - contactId supplied  -> that Contact is loaded
     *  - contactId missing   -> Contact is resolved from the Nominee APA of the proposal
     *  - nothing found       -> success=true with empty form (apaId/contactId null)
     */
    @HttpGet
    global static NomineeResponse getNomineeDetails() {
        NomineeResponse res = new NomineeResponse();
        RestResponse restRes = RestContext.response;

        try {
            String proposalIdStr = RestContext.request.params.get('proposalId');
            String contactIdStr  = RestContext.request.params.get('contactId');

            if (String.isBlank(proposalIdStr)) {
                return fail(res, restRes, 400, 'proposalId is required.');
            }

            Id proposalId;
            Id contactId;
            try {
                proposalId = Id.valueOf(proposalIdStr);
                if (String.isNotBlank(contactIdStr)) {
                    contactId = Id.valueOf(contactIdStr);
                }
            } catch (Exception ex) {
                return fail(res, restRes, 400, 'Invalid proposalId or contactId.');
            }

            res.proposalId = proposalId;

            // Resolve contact from the Nominee APA when contactId is not given
            Applicant_Proposal_Association__c apa;
            if (contactId == null) {
                List<Applicant_Proposal_Association__c> apas = [
                    SELECT Id, Contact__c, Notify_through_Email__c,
                           RM_Experience_in_Year__c, RM_Experience_in_Month__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c = :proposalId
                      AND Type__c = :TYPE_NOMINEE
                      AND Contact__c != null
                    ORDER BY CreatedDate DESC
                    LIMIT 1
                ];
                if (!apas.isEmpty()) {
                    apa = apas[0];
                    contactId = apa.Contact__c;
                }
            } else {
                List<Applicant_Proposal_Association__c> apas = [
                    SELECT Id, Contact__c, Notify_through_Email__c,
                           RM_Experience_in_Year__c, RM_Experience_in_Month__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c = :proposalId
                      AND Contact__c = :contactId
                      AND Type__c = :TYPE_NOMINEE
                    ORDER BY CreatedDate DESC
                    LIMIT 1
                ];
                if (!apas.isEmpty()) {
                    apa = apas[0];
                }
            }

            if (apa != null) {
                res.apaId = apa.Id;
                res.notifyThroughEmail = apa.Notify_through_Email__c;
                res.researchExperienceYears  = apa.RM_Experience_in_Year__c;
                res.researchExperienceMonths = apa.RM_Experience_in_Month__c;
            }

            // Nothing saved yet -> empty form
            if (contactId == null) {
                res.success = true;
                res.message = 'No nominee found for this proposal.';
                return res;
            }

            List<Contact> contacts = [
                SELECT Id, Salutation, FirstName, LastName, Gender__c, Birthdate,
                       Nationality__c, Position__c, Department, AccountId, Account.Name,
                       MailingStreet, MailingCity, MailingState, MailingPostalCode, MailingCountry,
                       Phone, Email
                FROM Contact
                WHERE Id = :contactId
                LIMIT 1
            ];

            if (contacts.isEmpty()) {
                return fail(res, restRes, 404, 'Contact not found.');
            }

            Contact c = contacts[0];

            res.contactId  = c.Id;
            res.accountId  = c.AccountId;
            res.organisationName = c.Account != null ? c.Account.Name : null;

            res.salutation = c.Salutation;
            res.firstName  = c.FirstName;
            res.lastName   = c.LastName;
            res.gender     = c.Gender__c;
            res.birthdate  = c.Birthdate != null ? String.valueOf(c.Birthdate) : null;
            res.nationality = c.Nationality__c;
            res.position   = c.Position__c;
            res.department = c.Department;

            res.mailingStreet     = c.MailingStreet;
            res.mailingCity       = c.MailingCity;
            res.mailingState      = c.MailingState;
            res.mailingPostalCode = c.MailingPostalCode;
            res.mailingCountry    = c.MailingCountry;

            res.phone = c.Phone;
            res.email = c.Email;

            res.success = true;
            res.message = 'Success';
            return res;

        } catch (Exception e) {
            return fail(res, restRes, 500, 'Error: ' + e.getMessage());
        }
    }

    private static NomineeResponse fail(NomineeResponse res, RestResponse restRes, Integer status, String msg) {
        if (restRes != null) {
            restRes.statusCode = status;
        }
        res.success = false;
        res.message = msg;
        return res;
    }
}