/**
 * POST /services/apexrest/savePatentsPublicationsGrantsDetails
 *
 * Saves the Patents, Publications and Grants (Other Grants / Existing Grants) of an Applicant_Proposal_Association__c
 * for the Pre-Interview step, and sets the Pre-Interview flags on every record in the request:
 *
 *   saveType = "draft"  -> Added_in_PreInterview__c = true
 *   saveType = "submit" -> Added_in_PreInterview__c = true and Submitted_in_Preinterview__c = true
 *   saveType = "resubmitted" ("resubmit" is accepted too; case does not matter) -> the same as "submit", and a proposal whose
 *                            Pre-Interview documentation is 'Returned' becomes 'Re-Submitted'
 *   (a draft never clears an existing Submitted_in_Preinterview__c)
 *
 * Body - each list item is either
 *   - a record Id string                  : only the flags are set on that record, or
 *   - an object with the fields below     : no "id" = new record, inserted under apaId;
 *                                           with "id" = that record is updated. Only the keys you send are written.
 *
 * {
 *   "apaId": "<Applicant_Proposal_Association__c Id>",     // required when any item is new, unless contactId is sent
 *   "contactId": "<Contact Id>",                           // optional; new records get Contact__c = contactId, else the APA's Contact.
 *                                                          // With no apaId, the new records are Contact-level only (no APA, so no copy).
 *   "saveType": "draft" | "submit" | "resubmitted",                       // "draft" needs at least one record; "submit" may send none
 *                                                          // (apaId required then), which only marks the APA as submitted
 *   "patents":           [ { "id", "title", "inventors", "patentNumber", "status", "grantingAgencyCountry", "filingGrantedDate", "grantedDate" } ],
 *   "publications":      [ { "id", "applicantRole", "authorNames", "journalName", "dateOfPublication", "numberOfCitationsAtPresent", "pmidDoiUrl", "srNo", "title" } ],
 *   "previousDbtGrants": [ { "id", "previousApplReferenceNumber", "previousScheme", "previousApplProjectTitle_Alliance",
 *                            "prevoiusApplDecision", "keyDifferencesFromPreviousApplication" } ],        // Other_Grants__c
 *   "otherGrants":       [ { "id", "nameOfFundingAgencyAndScheme", "projectTitle_Ongoing", "abstract_Ongoing",
 *                            "degreeOfOverlapWithCurrentAllianceApplication", "typeOfFunding_Ongoing",
 *                            "yourRoleOnApplication_Ongoing", "expectedDateOfDecision_Ongoing" } ],      // Other_Grants__c
 *   "existingGrants":    [ { "id", "title", "fundingAgency", "type", "roleOfApplicant", "startDate", "endDate", "durationInMonths",
 *                            "totalAwardAmount", "currencyPicklist", "otherCurrency", "abstractOfOngoingGrant" } ]
 * }
 *   "hostNotForProfitDocument": [ { "ahaId": "<Applicant_Host_Association__c Id>", "documentStatus", "documentUrl" } ]
 *       updates Document_Status__c / Document_URL__c of those existing AHA records (never creates one; with an apaId the
 *       AHA must belong to that APA's proposal). No Pre-Interview flags are involved, and it also works as the only list in the request.
 * Dates are yyyy-MM-dd. Key names match getPatentsPublicationsGrantsDetails.
 *
 * "preInterviewDocumentationVerified": "Re-Submitted"   // optional; the same key getPatentsPublicationsGrantsDetails returns
 *   Sets the Proposal's Pre_Interview_Documentation_Verified__c (found through apaId) to 'Re-Submitted' when it is currently 'Returned'.
 *   'Re-Submitted' is the only value accepted here (an applicant cannot mark the documents Verified or Returned). A "submit" with an apaId
 *   does the same move on its own when the key is left out. Any other current value is left alone.
 *   The response returns the proposal's resulting value under the same key.
 *
 * "otherCommentApplicant": "<text, max 255>"   // optional; saved to the Proposal's Other_Comment_Applicant__c (found through apaId, which is
 *   required with it). Blank/null clears it; leaving the key out leaves the value alone. Returned under the same key.
 *
 * Contact copy: every record saved under an APA (patents, publications, existingGrants) is also kept as a second, Contact-level
 * record - Contact__c = the request's contactId, else the APA's Contact, and no APA - the same way the Contact's reusable CV is stored.
 * The copy keeps the Id of its APA record in Source_APA_Record_Id__c, so updating an APA record updates its Contact copy as well; a record
 * saved before this existed gets its copy the next time it is saved. The APA-level record itself carries no Contact__c.
 * previousDbtGrants / otherGrants (Other_Grants__c) are saved under the APA only.
 *
 * All or nothing: any bad Id, wrong object/type, record of another APA, bad value or failed save rolls everything back.
 * The response lists, per list and in request order, the Id of each saved record and whether it was created.
 */
@RestResource(urlMapping='/savePatentsPublicationsGrantsDetails')
global without sharing class savePatentsPublicationsGrantsDetails {

    private static final String SAVE_DRAFT = 'draft';
    private static final String SAVE_SUBMIT = 'submit';
    // submitting again after the Grants Team returned the documents: a submit that also moves the proposal to 'Re-Submitted'
    private static final String SAVE_RESUBMITTED = 'resubmitted';
    private static final String TYPE_PREVIOUS_DBT = 'Previous DBT Grants';
    private static final String TYPE_OTHER = 'Other Grants';
    private static final String RESUBMITTED = 'Re-Submitted';

    private class ValidationException extends Exception {}

    // What one request list maps to.
    private class ListConfig {
        String listName;
        Schema.SObjectType objectType;
        Map<String, String> fieldByKey;     // request key -> field API name
        String grantsType;                  // only for the two Other_Grants__c lists
        ListConfig(String listName, Schema.SObjectType objectType, Map<String, String> fieldByKey, String grantsType) {
            this.listName = listName;
            this.objectType = objectType;
            this.fieldByKey = fieldByKey;
            this.grantsType = grantsType;
        }
    }

    // One list item after parsing.
    private class Item {
        Id recordId;                        // null = new record
        Map<String, Object> values;         // request keys actually sent
    }

    global class ResultItem {
        public Id id;
        public Boolean created;
    }

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public String saveType;
        public Id apaId;
        public Id contactId;
        public String preInterviewDocumentationVerified;   // the proposal's value after the save
        public String otherCommentApplicant;               // the proposal's Other_Comment_Applicant__c after the save
        public List<ResultItem> patents = new List<ResultItem>();
        public List<ResultItem> publications = new List<ResultItem>();
        public List<ResultItem> previousDbtGrants = new List<ResultItem>();
        public List<ResultItem> otherGrants = new List<ResultItem>();
        public List<ResultItem> existingGrants = new List<ResultItem>();
        public List<ResultItem> hostNotForProfitDocument = new List<ResultItem>();
    }

    private static List<ListConfig> configs() {
        return new List<ListConfig>{
            new ListConfig('patents', Patents__c.SObjectType, new Map<String, String>{
                'title' => 'Title__c',
                'inventors' => 'Inventors__c',
                'patentNumber' => 'Patent_Number__c',
                'status' => 'Status__c',
                'grantingAgencyCountry' => 'Granting_Agency_Country__c',
                'filingGrantedDate' => 'Filing_Granted_Date__c',
                'grantedDate' => 'Granted_Date__c'
            }, null),
            new ListConfig('publications', Publications__c.SObjectType, new Map<String, String>{
                'applicantRole' => 'Applicant_Role__c',
                'authorNames' => 'Author_Names__c',
                'journalName' => 'Journal_Name__c',
                'dateOfPublication' => 'Date_of_Publication__c',
                'numberOfCitationsAtPresent' => 'Number_of_citations_at_present__c',
                'pmidDoiUrl' => 'PMID_DOI_URL__c',
                'srNo' => 'Sr_No__c',
                'title' => 'Title__c'
            }, null),
            new ListConfig('previousDbtGrants', Other_Grants__c.SObjectType, new Map<String, String>{
                'previousApplReferenceNumber' => 'Previous_Application_Reference_Number__c',
                'previousScheme' => 'Previous_Scheme__c',
                'previousApplProjectTitle_Alliance' => 'Previous_Application_Project_Title__c',
                'prevoiusApplDecision' => 'Decision_on_previous_application__c',
                'keyDifferencesFromPreviousApplication' => 'Key_difference_from_previous_application__c'
            }, TYPE_PREVIOUS_DBT),
            new ListConfig('otherGrants', Other_Grants__c.SObjectType, new Map<String, String>{
                'nameOfFundingAgencyAndScheme' => 'Name_of_Ongoing_funding_agency_Scheme__c',
                'projectTitle_Ongoing' => 'Ongoing_Project_Title__c',
                'abstract_Ongoing' => 'Abstract_Ongoing__c',
                'degreeOfOverlapWithCurrentAllianceApplication' => 'Overlap_with_current_IA_application__c',
                'typeOfFunding_Ongoing' => 'Type_of_funding__c',
                'yourRoleOnApplication_Ongoing' => 'Your_Role_on_the_Application__c',
                'expectedDateOfDecision_Ongoing' => 'Expected_date_of_decision__c'
            }, TYPE_OTHER),
            new ListConfig('existingGrants', Existing_Grants__c.SObjectType, new Map<String, String>{
                'title' => 'Title__c',
                'fundingAgency' => 'Funding_Agency__c',
                'type' => 'Type__c',
                'roleOfApplicant' => 'Role_of_Applicant__c',
                'startDate' => 'Start_Date__c',
                'endDate' => 'End_Date__c',
                'durationInMonths' => 'Duration_In_Months__c',
                'totalAwardAmount' => 'Total_Award_Amount__c',
                'currencyPicklist' => 'Currency__c',
                'otherCurrency' => 'Other_Currency__c',
                'abstractOfOngoingGrant' => 'Abstracts_of_ongoing_grants_fellowship__c'
            }, null)
        };
    }

    @HttpPost
    global static ResponseWrapper save() {
        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint();

        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(RestContext.request.requestBody.toString());

            String saveType = body.get('saveType') == null ? '' : String.valueOf(body.get('saveType')).trim().toLowerCase();
            // "resubmit" is accepted as a spelling of "resubmitted"
            if (saveType == 'resubmit') {
                saveType = SAVE_RESUBMITTED;
            }
            if (saveType != SAVE_DRAFT && saveType != SAVE_SUBMIT && saveType != SAVE_RESUBMITTED) {
                throw new ValidationException('saveType must be "draft", "submit" or "resubmitted".');
            }
            response.saveType = saveType;
            // a resubmit is a submit (flags, APA marked submitted) that also marks a Returned proposal 'Re-Submitted'
            Boolean submit = saveType == SAVE_SUBMIT || saveType == SAVE_RESUBMITTED;

            Id apaId = body.get('apaId') == null || String.isBlank(String.valueOf(body.get('apaId')))
                ? null : (Id) String.valueOf(body.get('apaId'));

            // ---- Parse every list ----
            Map<String, List<Item>> itemsByList = new Map<String, List<Item>>();
            Boolean anything = false;
            Boolean anyNew = false;
            for (ListConfig cfg : configs()) {
                List<Item> items = parseItems(body.get(cfg.listName), cfg);
                itemsByList.put(cfg.listName, items);
                for (Item item : items) {
                    anything = true;
                    if (item.recordId == null) {
                        anyNew = true;
                    }
                }
            }
            List<Map<String, Object>> hostDocuments = parseHostDocuments(body.get('hostNotForProfitDocument'));
            // A draft needs at least one record. A submit may have none: it then only marks the APA as submitted.
            if (!anything && hostDocuments.isEmpty()) {
                if (!submit) {
                    throw new ValidationException('Provide at least one record to save.');
                }
                if (apaId == null) {
                    throw new ValidationException('apaId is required to submit when there are no records to save.');
                }
            }

            String requestedStatus = body.get('preInterviewDocumentationVerified') == null
                ? null : String.valueOf(body.get('preInterviewDocumentationVerified')).trim();
            if (String.isNotBlank(requestedStatus)) {
                if (requestedStatus != RESUBMITTED) {
                    throw new ValidationException('preInterviewDocumentationVerified can only be set to "' + RESUBMITTED + '".');
                }
                if (apaId == null) {
                    throw new ValidationException('apaId is required to set preInterviewDocumentationVerified.');
                }
            }

            // optional applicant comment, kept on the Proposal (Other_Comment_Applicant__c); blank clears it
            Boolean hasOtherComment = body.containsKey('otherCommentApplicant');
            String otherComment = body.get('otherCommentApplicant') == null ? null : String.valueOf(body.get('otherCommentApplicant')).trim();
            if (hasOtherComment) {
                if (apaId == null) {
                    throw new ValidationException('apaId is required to set otherCommentApplicant.');
                }
                if (otherComment != null && otherComment.length() > 255) {
                    throw new ValidationException('otherCommentApplicant can be at most 255 characters.');
                }
            }

            Id contactId = body.get('contactId') == null || String.isBlank(String.valueOf(body.get('contactId')))
                ? null : (Id) String.valueOf(body.get('contactId'));

            Id apaContactId;
            Id apaProposalId;
            if (apaId != null) {
                List<Applicant_Proposal_Association__c> apas = [
                    SELECT Id, Contact__c, Proposal__c FROM Applicant_Proposal_Association__c WHERE Id = :apaId
                ];
                if (apas.isEmpty()) {
                    throw new ValidationException('No Applicant Proposal Association record found for the given apaId.');
                }
                apaContactId = apas[0].Contact__c;
                apaProposalId = apas[0].Proposal__c;
                response.apaId = apaId;
            } else if (anyNew && contactId == null) {
                throw new ValidationException('apaId or contactId is required to create new records.');
            }

            if (contactId != null) {
                if (contactId.getSObjectType() != Contact.SObjectType
                    || [SELECT COUNT() FROM Contact WHERE Id = :contactId] == 0) {
                    throw new ValidationException('No Contact record found for the given contactId.');
                }
                response.contactId = contactId;
            }
            // New records go under the Contact sent in the request, else the APA's Contact.
            Id newRecordContactId = contactId != null ? contactId : apaContactId;

            // ---- Validate existing Ids, then save list by list ----
            for (ListConfig cfg : configs()) {
                List<Item> items = itemsByList.get(cfg.listName);
                if (items.isEmpty()) {
                    continue;
                }
                validateExisting(items, cfg, apaId);

                Map<String, Schema.SObjectField> describeFields = cfg.objectType.getDescribe().fields.getMap();
                List<SObject> toInsert = new List<SObject>();
                List<SObject> toUpdate = new List<SObject>();
                List<SObject> inOrder = new List<SObject>();

                for (Item item : items) {
                    SObject rec = item.recordId == null ? cfg.objectType.newSObject() : cfg.objectType.newSObject(item.recordId);
                    for (String key : item.values.keySet()) {
                        if (key == 'id') {
                            continue;
                        }
                        String fieldName = cfg.fieldByKey.get(key);
                        if (fieldName == null) {
                            throw new ValidationException('Unknown field "' + key + '" in "' + cfg.listName + '".');
                        }
                        rec.put(fieldName, coerce(describeFields.get(fieldName), item.values.get(key), key));
                    }
                    rec.put('Added_in_PreInterview__c', true);
                    if (submit) {
                        rec.put('Submitted_in_Preinterview__c', true);
                    }
                    if (item.recordId == null) {
                        if (apaId == null && !describeFields.containsKey('Contact__c')) {
                            throw new ValidationException('apaId is required to create new records in "' + cfg.listName + '".');
                        }
                        rec.put('Applicant_Proposal_Association__c', apaId);
                        if (describeFields.containsKey('Contact__c')) {
                            // under an APA the record carries no Contact (its Contact-level copy is made below);
                            // with no APA the record itself is the Contact-level one
                            rec.put('Contact__c', apaId != null ? null : newRecordContactId);
                        }
                        if (cfg.grantsType != null) {
                            rec.put('Grants_Type__c', cfg.grantsType);
                        }
                        toInsert.add(rec);
                    } else {
                        toUpdate.add(rec);
                    }
                    inOrder.add(rec);
                }

                if (!toInsert.isEmpty()) {
                    insert toInsert;
                }
                if (!toUpdate.isEmpty()) {
                    update toUpdate;
                }

                syncContactCopies(cfg, inOrder, contactId);

                List<ResultItem> results = resultsFor(response, cfg.listName);
                for (Integer i = 0; i < inOrder.size(); i++) {
                    ResultItem ri = new ResultItem();
                    ri.id = inOrder[i].Id;
                    ri.created = items[i].recordId == null;
                    results.add(ri);
                }
            }

            saveHostDocuments(hostDocuments, apaProposalId, response);

            // On submit, the APA itself is marked as having its Pre-Interview documentation submitted.
            if (submit && apaId != null) {
                update new Applicant_Proposal_Association__c(
                    Id = apaId,
                    Pre_Interview_Documentation_Submitted__c = true
                );
            }

            // A proposal whose Pre-Interview documentation was Returned by the Grants Team goes to 'Re-Submitted' when the applicant
            // submits again, or when the request sends preInterviewDocumentationVerified = 'Re-Submitted'. Other values stay as they are.
            if (apaProposalId != null) {
                Proposal__c proposal = [SELECT Id, Pre_Interview_Documentation_Verified__c, Other_Comment_Applicant__c FROM Proposal__c WHERE Id = :apaProposalId];
                Boolean changed = false;
                if ((submit || String.isNotBlank(requestedStatus)) && proposal.Pre_Interview_Documentation_Verified__c == 'Returned') {
                    proposal.Pre_Interview_Documentation_Verified__c = RESUBMITTED;
                    changed = true;
                }
                if (hasOtherComment) {
                    proposal.Other_Comment_Applicant__c = String.isBlank(otherComment) ? null : otherComment;
                    changed = true;
                }
                if (changed) {
                    update proposal;
                }
                response.preInterviewDocumentationVerified = proposal.Pre_Interview_Documentation_Verified__c;
                response.otherCommentApplicant = proposal.Other_Comment_Applicant__c;
            }

            response.success = true;
            response.message = saveType == SAVE_RESUBMITTED ? 'Re-submitted successfully' : (submit ? 'Submitted successfully' : 'Saved as draft successfully');
        } catch (Exception e) {
            Database.rollback(sp);
            response.success = false;
            response.message = e.getMessage();
            response.hostNotForProfitDocument = new List<ResultItem>();
            response.patents = new List<ResultItem>();
            response.publications = new List<ResultItem>();
            response.previousDbtGrants = new List<ResultItem>();
            response.otherGrants = new List<ResultItem>();
            response.existingGrants = new List<ResultItem>();
        }
        return response;
    }

    // Keeps the Contact-level copy of every APA-level record in step: a new record gets a copy; an updated record updates its copy
    // (found through Source_APA_Record_Id__c) or gets one when it has none yet. Records with no APA (already Contact-level) are left
    // alone. The copy has Contact__c and no APA, and no Pre-Interview flags. Contact = the request's contactId, else the APA's Contact.
    private static void syncContactCopies(ListConfig cfg, List<SObject> saved, Id requestContactId) {
        if (cfg.grantsType != null) {
            return;   // previousDbtGrants / otherGrants (Other_Grants__c) are saved under the APA only
        }
        Map<String, Schema.SObjectField> fieldMap = cfg.objectType.getDescribe().fields.getMap();
        if (!fieldMap.containsKey('Contact__c') || !fieldMap.containsKey('Source_APA_Record_Id__c')) {
            return;
        }
        List<String> fields = new List<String>(cfg.fieldByKey.values());
        if (fieldMap.containsKey('CurrencyIsoCode')) {
            fields.add('CurrencyIsoCode');
        }
        Set<Id> savedIds = new Set<Id>();
        for (SObject rec : saved) {
            savedIds.add(rec.Id);
        }
        List<SObject> rows = Database.query(
            'SELECT Id, Contact__c, Applicant_Proposal_Association__c, Applicant_Proposal_Association__r.Contact__c, '
            + String.join(fields, ', ') + ' FROM ' + cfg.objectType + ' WHERE Id IN :savedIds');

        Set<String> sourceKeys = new Set<String>();
        for (SObject row : rows) {
            if (row.get('Applicant_Proposal_Association__c') != null) {
                sourceKeys.add(String.valueOf(row.Id));
            }
        }
        if (sourceKeys.isEmpty()) {
            return;
        }
        Map<String, Id> copyIdBySource = new Map<String, Id>();
        for (SObject copy : Database.query(
            'SELECT Id, Source_APA_Record_Id__c FROM ' + cfg.objectType + ' WHERE Source_APA_Record_Id__c IN :sourceKeys')) {
            copyIdBySource.put((String) copy.get('Source_APA_Record_Id__c'), copy.Id);
        }

        List<SObject> toInsert = new List<SObject>();
        List<SObject> toUpdate = new List<SObject>();
        for (SObject row : rows) {
            if (row.get('Applicant_Proposal_Association__c') == null) {
                continue;
            }
            SObject apa = row.getSObject('Applicant_Proposal_Association__r');
            Id copyContactId = requestContactId != null ? requestContactId : (apa == null ? null : (Id) apa.get('Contact__c'));
            String key = String.valueOf(row.Id);
            Id existingCopyId = copyIdBySource.get(key);
            if (existingCopyId == null && copyContactId == null) {
                continue;   // the APA has no Contact to copy to
            }
            SObject copy = existingCopyId == null ? cfg.objectType.newSObject() : cfg.objectType.newSObject(existingCopyId);
            for (String fieldName : fields) {
                copy.put(fieldName, row.get(fieldName));
            }
            if (existingCopyId == null) {
                copy.put('Contact__c', copyContactId);
                copy.put('Source_APA_Record_Id__c', key);
                toInsert.add(copy);
            } else {
                toUpdate.add(copy);
            }
            // the APA-level record carries no Contact (older records may still have one)
            if (row.get('Contact__c') != null) {
                SObject cleared = cfg.objectType.newSObject(row.Id);
                cleared.put('Contact__c', null);
                toUpdate.add(cleared);
            }
        }

        // The Contact -> APA cloning trigger must not copy these Contact-level records back into other APAs.
        Boolean previousBypass = GenericApplicantAssociationHandler.bypassAssociationSync;
        GenericApplicantAssociationHandler.bypassAssociationSync = true;
        try {
            if (!toInsert.isEmpty()) {
                insert toInsert;
            }
            if (!toUpdate.isEmpty()) {
                update toUpdate;
            }
        } finally {
            GenericApplicantAssociationHandler.bypassAssociationSync = previousBypass;
        }
    }

    // Accepts [ "<Id>", { "id": ..., fields... } ]
    private static List<Item> parseItems(Object raw, ListConfig cfg) {
        List<Item> items = new List<Item>();
        if (raw == null) {
            return items;
        }
        if (!(raw instanceof List<Object>)) {
            throw new ValidationException('"' + cfg.listName + '" must be a list.');
        }
        for (Object entry : (List<Object>) raw) {
            Item item = new Item();
            item.values = new Map<String, Object>();
            if (entry instanceof String) {
                item.recordId = (Id) entry;
            } else if (entry instanceof Map<String, Object>) {
                Map<String, Object> m = (Map<String, Object>) entry;
                item.values = m;
                Object idValue = m.get('id');
                item.recordId = idValue == null || String.isBlank(String.valueOf(idValue)) ? null : (Id) String.valueOf(idValue);
            } else {
                throw new ValidationException('Each item in "' + cfg.listName + '" must be an Id or an object.');
            }
            items.add(item);
        }
        return items;
    }

    // Accepts [ { "ahaId": ..., "documentStatus": ..., "documentUrl": ... } ]
    private static List<Map<String, Object>> parseHostDocuments(Object raw) {
        List<Map<String, Object>> docs = new List<Map<String, Object>>();
        if (raw == null) {
            return docs;
        }
        if (!(raw instanceof List<Object>)) {
            throw new ValidationException('"hostNotForProfitDocument" must be a list.');
        }
        for (Object entry : (List<Object>) raw) {
            if (!(entry instanceof Map<String, Object>)) {
                throw new ValidationException('Each item in "hostNotForProfitDocument" must be an object.');
            }
            docs.add((Map<String, Object>) entry);
        }
        return docs;
    }

    // Updates Document_Status__c / Document_URL__c of existing Applicant_Host_Association__c records
    // (no creation). Only the keys sent are written; blank clears the field. When the request has an
    // apaId, the AHA must belong to that APA's proposal.
    private static void saveHostDocuments(List<Map<String, Object>> docs, Id apaProposalId, ResponseWrapper response) {
        if (docs.isEmpty()) {
            return;
        }
        Map<String, String> fieldByKey = new Map<String, String>{
            'documentStatus' => 'Document_Status__c',
            'documentUrl' => 'Document_URL__c'
        };
        Map<String, Schema.SObjectField> describeFields = Applicant_Host_Association__c.SObjectType.getDescribe().fields.getMap();

        Set<Id> ahaIds = new Set<Id>();
        for (Map<String, Object> doc : docs) {
            Object idValue = doc.get('ahaId');
            if (idValue == null || String.isBlank(String.valueOf(idValue))) {
                throw new ValidationException('ahaId is required in "hostNotForProfitDocument".');
            }
            Id ahaId = (Id) String.valueOf(idValue);
            if (ahaId.getSObjectType() != Applicant_Host_Association__c.SObjectType) {
                throw new ValidationException(ahaId + ' in "hostNotForProfitDocument" is not an Applicant_Host_Association__c record.');
            }
            if (!ahaIds.add(ahaId)) {
                throw new ValidationException(ahaId + ' is sent twice in "hostNotForProfitDocument".');
            }
        }

        Map<Id, Applicant_Host_Association__c> found = new Map<Id, Applicant_Host_Association__c>([
            SELECT Id, Proposal__c FROM Applicant_Host_Association__c WHERE Id IN :ahaIds
        ]);
        List<Applicant_Host_Association__c> toUpdate = new List<Applicant_Host_Association__c>();
        for (Map<String, Object> doc : docs) {
            Id ahaId = (Id) String.valueOf(doc.get('ahaId'));
            Applicant_Host_Association__c existing = found.get(ahaId);
            if (existing == null) {
                throw new ValidationException('Not found in "hostNotForProfitDocument": ' + ahaId);
            }
            if (apaProposalId != null && existing.Proposal__c != apaProposalId) {
                throw new ValidationException(ahaId + ' in "hostNotForProfitDocument" belongs to a different Proposal.');
            }
            Applicant_Host_Association__c rec = new Applicant_Host_Association__c(Id = ahaId);
            for (String key : doc.keySet()) {
                if (key == 'ahaId') {
                    continue;
                }
                String fieldName = fieldByKey.get(key);
                if (fieldName == null) {
                    throw new ValidationException('Unknown field "' + key + '" in "hostNotForProfitDocument".');
                }
                rec.put(fieldName, coerce(describeFields.get(fieldName), doc.get(key), key));
            }
            toUpdate.add(rec);
        }
        update toUpdate;

        for (Applicant_Host_Association__c rec : toUpdate) {
            ResultItem ri = new ResultItem();
            ri.id = rec.Id;
            ri.created = false;
            response.hostNotForProfitDocument.add(ri);
        }
    }

    // Existing records: right object, exists, for the APA in the request (when given), right Grants_Type__c.
    private static void validateExisting(List<Item> items, ListConfig cfg, Id apaId) {
        Set<Id> ids = new Set<Id>();
        for (Item item : items) {
            if (item.recordId != null) {
                if (item.recordId.getSObjectType() != cfg.objectType) {
                    throw new ValidationException(item.recordId + ' in "' + cfg.listName + '" is not a ' + cfg.objectType + ' record.');
                }
                ids.add(item.recordId);
            }
        }
        if (ids.isEmpty()) {
            return;
        }
        String soql = 'SELECT Id, Applicant_Proposal_Association__c'
            + (cfg.grantsType != null ? ', Grants_Type__c' : '')
            + ' FROM ' + cfg.objectType + ' WHERE Id IN :ids';
        Map<Id, SObject> found = new Map<Id, SObject>(Database.query(soql));
        for (Id recordId : ids) {
            SObject rec = found.get(recordId);
            if (rec == null) {
                throw new ValidationException('Not found in "' + cfg.listName + '": ' + recordId);
            }
            if (apaId != null && (Id) rec.get('Applicant_Proposal_Association__c') != apaId) {
                throw new ValidationException(recordId + ' in "' + cfg.listName + '" belongs to a different Applicant Proposal Association.');
            }
            if (cfg.grantsType != null && (String) rec.get('Grants_Type__c') != cfg.grantsType) {
                throw new ValidationException(recordId + ' in "' + cfg.listName + '" must have Grants_Type__c "' + cfg.grantsType + '".');
            }
        }
    }

    private static List<ResultItem> resultsFor(ResponseWrapper response, String listName) {
        if (listName == 'patents') return response.patents;
        if (listName == 'publications') return response.publications;
        if (listName == 'previousDbtGrants') return response.previousDbtGrants;
        if (listName == 'otherGrants') return response.otherGrants;
        return response.existingGrants;
    }

    // JSON value -> the field's Apex type. Blank means "clear it".
    private static Object coerce(Schema.SObjectField field, Object value, String key) {
        if (value == null || String.isBlank(String.valueOf(value))) {
            return null;
        }
        String text = String.valueOf(value).trim();
        Schema.DisplayType type = field.getDescribe().getType();
        try {
            if (type == Schema.DisplayType.DATE) {
                return Date.valueOf(text.left(10));
            }
            if (type == Schema.DisplayType.DOUBLE || type == Schema.DisplayType.CURRENCY
                || type == Schema.DisplayType.PERCENT || type == Schema.DisplayType.INTEGER) {
                return Decimal.valueOf(text);
            }
            if (type == Schema.DisplayType.BOOLEAN) {
                return Boolean.valueOf(text);
            }
        } catch (Exception e) {
            throw new ValidationException('Invalid value "' + text + '" for "' + key + '".');
        }
        return text;
    }
}