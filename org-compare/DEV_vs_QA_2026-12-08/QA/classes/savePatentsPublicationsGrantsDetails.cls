/**
 * POST /services/apexrest/savePatentsPublicationsGrantsDetails
 *
 * Saves the Patents, Publications and Grants (Other Grants / Existing Grants) of an Applicant_Proposal_Association__c
 * for the Pre-Interview step, and sets the Pre-Interview flags on every record in the request:
 *
 *   saveType = "draft"  -> Added_in_PreInterview__c = true
 *   saveType = "submit" -> Added_in_PreInterview__c = true and Submitted_in_Preinterview__c = true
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
 *                                                          // With no apaId, only patents / publications / existingGrants can be created
 *                                                          // (Other_Grants__c has no Contact field).
 *   "saveType": "draft" | "submit",
 *   "patents":           [ { "id", "title", "inventors", "patentNumber", "status", "grantingAgencyCountry", "filingGrantedDate" } ],
 *   "publications":      [ { "id", "applicantRole", "authorNames", "journalName", "numberOfCitationsAtPresent", "pmidDoiUrl", "srNo", "title" } ],
 *   "previousDbtGrants": [ { "id", "previousApplReferenceNumber", "previousScheme", "previousApplProjectTitle_Alliance",
 *                            "prevoiusApplDecision", "keyDifferencesFromPreviousApplication" } ],        // Other_Grants__c
 *   "otherGrants":       [ { "id", "nameOfFundingAgencyAndScheme", "projectTitle_Ongoing", "abstract_Ongoing",
 *                            "degreeOfOverlapWithCurrentAllianceApplication", "typeOfFunding_Ongoing",
 *                            "yourRoleOnApplication_Ongoing", "expectedDateOfDecision_Ongoing" } ],      // Other_Grants__c
 *   "existingGrants":    [ { "id", "title", "fundingAgency", "type", "roleOfApplicant", "startDate", "endDate", "durationInMonths",
 *                            "totalAwardAmount", "currencyPicklist", "otherCurrency", "abstractOfOngoingGrant" } ]
 * }
 * Dates are yyyy-MM-dd. Key names match getPatentsPublicationsGrantsDetails.
 *
 * All or nothing: any bad Id, wrong object/type, record of another APA, bad value or failed save rolls everything back.
 * The response lists, per list and in request order, the Id of each saved record and whether it was created.
 */
@RestResource(urlMapping='/savePatentsPublicationsGrantsDetails')
global without sharing class savePatentsPublicationsGrantsDetails {

    private static final String SAVE_DRAFT = 'draft';
    private static final String SAVE_SUBMIT = 'submit';
    private static final String TYPE_PREVIOUS_DBT = 'Previous DBT Grants';
    private static final String TYPE_OTHER = 'Other Grants';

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
        public List<ResultItem> patents = new List<ResultItem>();
        public List<ResultItem> publications = new List<ResultItem>();
        public List<ResultItem> previousDbtGrants = new List<ResultItem>();
        public List<ResultItem> otherGrants = new List<ResultItem>();
        public List<ResultItem> existingGrants = new List<ResultItem>();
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
            if (saveType != SAVE_DRAFT && saveType != SAVE_SUBMIT) {
                throw new ValidationException('saveType must be "draft" or "submit".');
            }
            response.saveType = saveType;
            Boolean submit = saveType == SAVE_SUBMIT;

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
            if (!anything) {
                throw new ValidationException('Provide at least one record to save.');
            }

            Id contactId = body.get('contactId') == null || String.isBlank(String.valueOf(body.get('contactId')))
                ? null : (Id) String.valueOf(body.get('contactId'));

            Id apaContactId;
            if (apaId != null) {
                List<Applicant_Proposal_Association__c> apas = [
                    SELECT Id, Contact__c FROM Applicant_Proposal_Association__c WHERE Id = :apaId
                ];
                if (apas.isEmpty()) {
                    throw new ValidationException('No Applicant Proposal Association record found for the given apaId.');
                }
                apaContactId = apas[0].Contact__c;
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
                            rec.put('Contact__c', newRecordContactId);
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

                List<ResultItem> results = resultsFor(response, cfg.listName);
                for (Integer i = 0; i < inOrder.size(); i++) {
                    ResultItem ri = new ResultItem();
                    ri.id = inOrder[i].Id;
                    ri.created = items[i].recordId == null;
                    results.add(ri);
                }
            }

            response.success = true;
            response.message = submit ? 'Submitted successfully' : 'Saved as draft successfully';
        } catch (Exception e) {
            Database.rollback(sp);
            response.success = false;
            response.message = e.getMessage();
            response.patents = new List<ResultItem>();
            response.publications = new List<ResultItem>();
            response.previousDbtGrants = new List<ResultItem>();
            response.otherGrants = new List<ResultItem>();
            response.existingGrants = new List<ResultItem>();
        }
        return response;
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