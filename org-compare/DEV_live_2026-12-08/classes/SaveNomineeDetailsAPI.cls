@RestResource(urlMapping='/SaveNomineeDetails/*')
global without sharing class SaveNomineeDetailsAPI {

    private static final String TYPE_NOMINEE  = 'Nominee';
    private static final String ACCOUNT_TYPE  = 'Other';

    // ---------- Request wrapper (flat) ----------
    global class NomineeRequest {
        global String proposalId;
        global String contactId;                    // blank => create Account + Contact

        global String salutation;
        global String firstName;
        global String lastName;
        global String gender;
        global String birthdate;                    // yyyy-MM-dd
        global String nationality;
        global String position;
        global String department;                   // -> Contact.Department
        global String organisationName;             // -> Account.Name (only used when a NEW Account is created)

        global String mailingStreet;                // "Complete Address"
        global String mailingCity;
        global String mailingState;
        global String mailingPostalCode;
        global String mailingCountry;

        global String phone;
        global String email;                        // only used when a NEW Contact is created

        global Decimal researchExperienceYears;     // -> Applicant_Proposal_Association__c.RM_Experience_in_Year__c
        global Decimal researchExperienceMonths;    // -> Applicant_Proposal_Association__c.RM_Experience_in_Month__c

        global Boolean notifyThroughEmail;          // -> Applicant_Proposal_Association__c.Notify_through_Email__c
    }

    // ---------- Response wrapper ----------
    global class SaveResponse {
        global Boolean success;
        global String message;
        global String proposalId;
        global String accountId;
        global String contactId;
        global String apaId;
        global String yearlySchemeId;
        global Boolean contactCreated;
        global Boolean apaCreated;
        global Boolean notifyThroughEmail;
        global Decimal researchExperienceYears;
        global Decimal researchExperienceMonths;
    }

    /**
     * POST /services/apexrest/SaveNomineeDetails
     *  1. contactId present -> update that Contact (Email and Account are left untouched)
     *     contactId blank   -> insert Account (Type = Other) then Contact
     *  2. Upsert Applicant_Proposal_Association__c on Proposal__c + Contact__c + Type__c = Nominee,
     *     tagging Yearly_Scheme__c from the Proposal and setting Notify_through_Email__c,
     *     RM_Experience_in_Year__c and RM_Experience_in_Month__c
     *     (on update these are only changed when they are sent in the request)
     */
    @HttpPost
    global static SaveResponse saveNomineeDetails() {
        SaveResponse res = new SaveResponse();
        res.contactCreated = false;
        res.apaCreated = false;
        RestResponse restRes = RestContext.response;

        // ---------- Parse + validate (before any DML) ----------
        NomineeRequest req;
        Id proposalId;
        Id contactId;

        try {
            if (RestContext.request.requestBody == null) {
                return fail(res, restRes, 400, 'Request body is required.');
            }
            req = (NomineeRequest) JSON.deserialize(
                RestContext.request.requestBody.toString(), NomineeRequest.class
            );
        } catch (Exception ex) {
            return fail(res, restRes, 400, 'Invalid JSON: ' + ex.getMessage());
        }

        if (req == null || String.isBlank(req.proposalId)) {
            return fail(res, restRes, 400, 'proposalId is required.');
        }

        try {
            proposalId = Id.valueOf(req.proposalId);
            if (String.isNotBlank(req.contactId)) {
                contactId = Id.valueOf(req.contactId);
            }
        } catch (Exception ex) {
            return fail(res, restRes, 400, 'Invalid proposalId or contactId.');
        }

        Boolean isNewContact = (contactId == null);

        // Salesforce itself requires LastName on a new Contact
        if (isNewContact && String.isBlank(req.lastName)) {
            return fail(res, restRes, 400, 'lastName is required to create the nominee.');
        }

        Date dob;
        try {
            dob = String.isNotBlank(req.birthdate) ? Date.valueOf(req.birthdate) : null;
        } catch (Exception ex) {
            return fail(res, restRes, 400, 'birthdate must be in yyyy-MM-dd format.');
        }

        // Proposal must exist (also gives us the Yearly Scheme to tag on the APA)
        List<Proposal__c> proposals = [
            SELECT Id, Yearly_Scheme__c                 // CONFIRM: API name on Proposal__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            return fail(res, restRes, 404, 'Proposal not found.');
        }
        Id yearlySchemeId = proposals[0].Yearly_Scheme__c;  // CONFIRM: same field

        // Existing contact must exist
        Contact existingContact;
        if (!isNewContact) {
            List<Contact> found = [
                SELECT Id, AccountId
                FROM Contact
                WHERE Id = :contactId
                LIMIT 1
            ];
            if (found.isEmpty()) {
                return fail(res, restRes, 404, 'Contact not found.');
            }
            existingContact = found[0];
        }

        // ---------- DML (single transaction) ----------
        Savepoint sp = Database.setSavepoint();
        try {
            Contact con;

            if (isNewContact) {
                // 1. Account first
                Account acc = new Account(
                    Name = buildAccountName(req),
                    Type = ACCOUNT_TYPE
                );
                insert acc;

                // 2. Contact
                con = new Contact(AccountId = acc.Id);
                applyContactFields(con, req, dob, true);
                insert con;

                res.accountId = acc.Id;
                res.contactCreated = true;
            } else {
                con = new Contact(Id = existingContact.Id);
                applyContactFields(con, req, dob, false);
                update con;

                res.accountId = existingContact.AccountId;
            }

            res.contactId = con.Id;
            res.proposalId = proposalId;
            res.yearlySchemeId = yearlySchemeId;

            // 3. Applicant_Proposal_Association__c (Nominee) - no duplicates on repeated saves
            List<Applicant_Proposal_Association__c> existingApas = [
                SELECT Id, Yearly_Scheme__c, Notify_through_Email__c,
                       RM_Experience_in_Year__c, RM_Experience_in_Month__c
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c = :proposalId
                  AND Contact__c = :con.Id
                  AND Type__c = :TYPE_NOMINEE
                ORDER BY CreatedDate ASC
                LIMIT 1
            ];

            if (existingApas.isEmpty()) {
                Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
                    Proposal__c      = proposalId,
                    Contact__c       = con.Id,
                    Yearly_Scheme__c = yearlySchemeId,
                    Is_Coordinator__c = true,
                    Type__c          = TYPE_NOMINEE,
                    RM_Experience_in_Year__c  = req.researchExperienceYears,
                    RM_Experience_in_Month__c = req.researchExperienceMonths
                );
                if (req.notifyThroughEmail != null) {
                    apa.Notify_through_Email__c = req.notifyThroughEmail;
                }
                insert apa;
                res.apaId = apa.Id;
                res.apaCreated = true;
                res.notifyThroughEmail = apa.Notify_through_Email__c;
                res.researchExperienceYears  = apa.RM_Experience_in_Year__c;
                res.researchExperienceMonths = apa.RM_Experience_in_Month__c;
            } else {
                Applicant_Proposal_Association__c apa = existingApas[0];
                res.apaId = apa.Id;

                Boolean apaChanged = false;

                // Backfill the scheme if the APA was created without it
                if (apa.Yearly_Scheme__c == null && yearlySchemeId != null) {
                    apa.Yearly_Scheme__c = yearlySchemeId;
                    apaChanged = true;
                }
                // Update the notify flag only when the request carries it and it differs
                if (req.notifyThroughEmail != null && apa.Notify_through_Email__c != req.notifyThroughEmail) {
                    apa.Notify_through_Email__c = req.notifyThroughEmail;
                    apaChanged = true;
                }
                // Update research experience only when the request carries it and it differs
                if (req.researchExperienceYears != null && apa.RM_Experience_in_Year__c != req.researchExperienceYears) {
                    apa.RM_Experience_in_Year__c = req.researchExperienceYears;
                    apaChanged = true;
                }
                if (req.researchExperienceMonths != null && apa.RM_Experience_in_Month__c != req.researchExperienceMonths) {
                    apa.RM_Experience_in_Month__c = req.researchExperienceMonths;
                    apaChanged = true;
                }
                if (apaChanged) {
                    update apa;
                }
                res.notifyThroughEmail = apa.Notify_through_Email__c;
                res.researchExperienceYears  = apa.RM_Experience_in_Year__c;
                res.researchExperienceMonths = apa.RM_Experience_in_Month__c;
            }

            res.success = true;
            res.message = 'Nominee details saved successfully.';
            return res;

        } catch (Exception e) {
            Database.rollback(sp);
            res.contactCreated = false;
            res.apaCreated = false;
            res.accountId = null;
            res.contactId = null;
            res.apaId = null;
            res.yearlySchemeId = null;
            res.notifyThroughEmail = null;
            res.researchExperienceYears = null;
            res.researchExperienceMonths = null;
            return fail(res, restRes, 500, 'Error: ' + e.getMessage());
        }
    }

    // ---------- Helpers ----------

    private static void applyContactFields(Contact c, NomineeRequest r, Date dob, Boolean isNew) {
        c.Salutation = clean(r.salutation);
        c.FirstName  = clean(r.firstName);
        // LastName is mandatory on Contact - never blank it out on update
        if (String.isNotBlank(r.lastName)) {
            c.LastName = r.lastName.trim();
        }
        c.Gender__c      = clean(r.gender);
        c.Birthdate      = dob;
        c.Nationality__c = clean(r.nationality);
        c.Position__c    = clean(r.position);
        c.Department     = clean(r.department);

        c.MailingStreet     = clean(r.mailingStreet);
        c.MailingCity       = clean(r.mailingCity);
        c.MailingState      = clean(r.mailingState);
        c.MailingPostalCode = clean(r.mailingPostalCode);
        c.MailingCountry    = clean(r.mailingCountry);

        c.Phone = clean(r.phone);

        // Email is disabled in the UI: set only when the Contact is created
        if (isNew) {
            c.Email = clean(r.email);
        }

        // Research experience (RM_Experience_in_Year__c / _Month__c) now lives on the APA, not the Contact
    }

    private static String buildAccountName(NomineeRequest r) {
        String name = clean(r.organisationName);
        if (String.isBlank(name)) {
            name = ((r.firstName != null ? r.firstName.trim() + ' ' : '') + r.lastName.trim()).trim();
        }
        return name.left(255);
    }

    private static String clean(String s) {
        return String.isBlank(s) ? null : s.trim();
    }

    private static SaveResponse fail(SaveResponse res, RestResponse restRes, Integer status, String msg) {
        if (restRes != null) {
            restRes.statusCode = status;
        }
        res.success = false;
        res.message = msg;
        return res;
    }
}