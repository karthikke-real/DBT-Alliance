@RestResource(urlMapping='/proposalDetailsBasic')
global without sharing class ProposalDetailsBasicAPI {

    private static final String PROPOSAL_STATUS_DRAFT = 'Draft';
    private static final String REOPEN_STATUS_CLOSED = 'Closed';

    @HttpPost
    global static ResponseWrapper saveProposalDetails() {

        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint();

        try {
            String requestBody = RestContext.request.requestBody.toString();
            RequestWrapper req = (RequestWrapper) JSON.deserialize(requestBody, RequestWrapper.class);

            if (String.isBlank(req.contactId)) {
                response.success = false;
                response.message = 'Missing required field: contactId.';
                return response;
            }

            if (String.isBlank(req.yearlySchemeId)) {
                response.success = false;
                response.message = 'Missing required field: yearlySchemeId.';
                return response;
            }

            if (String.isBlank(req.recordTypeDeveloperName)) {
                response.success = false;
                response.message = 'Missing required field: recordTypeDeveloperName.';
                return response;
            }

            // Resolve the Proposal Record Type from the Developer Name sent in the payload.
            // Also verifies the record type is available to the running user.
            Id resolvedRecordTypeId = resolveRecordTypeId(req.recordTypeDeveloperName);
            String appStage = getStage(req.yearlySchemeId);
            System.debug('Stage: ' + appStage);

            // 1. Create/Update Proposal__c
            Proposal__c proposal = new Proposal__c();
            if (String.isNotBlank(req.proposalId)) {
                proposal.Id = req.proposalId;
            }
            proposal.RecordTypeId = resolvedRecordTypeId;
            proposal.Yearly_Scheme__c = req.yearlySchemeId;
            proposal.Proposal_In_Basic_Biomedical_Research__c = req.proposalInBasicBiomedicalResearch == null ? false : req.proposalInBasicBiomedicalResearch;
            proposal.Application_Stages__c = appStage;
            upsert proposal;

            // 2. Create/Update Applicant_Proposal_Association__c
            Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
            if (String.isNotBlank(req.applicantProposalAssociationId)) {
                apa.Id = req.applicantProposalAssociationId;
            }
            apa.Contact__c = req.contactId;
            apa.Proposal__c = proposal.Id;
            apa.Yearly_Scheme__c = req.yearlySchemeId;
            apa.Is_Coordinator__c = true;
            upsert apa;
            System.debug('apaId: ' + apa.Id);

            String sectionName = req.sectionName;
            System.debug('sectionName : ' + sectionName);

            if (String.isNotBlank(req.sectionName)) {
                List<Scheme_Section__c> schemeSectionList = [
                    SELECT Id, Name, Applicant_Proposal_Association__c, Data_Filled_Successfully__c, Section_Name__c, Reopen_Status__c, Application_Stages__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :apa.Id
                    AND Section_Name__c = :req.sectionName
                    AND Application_Stages__c = 'Prelims'
                ];
                System.debug('schemeSectionList: ' + schemeSectionList);

                if (!schemeSectionList.isEmpty()) {
                    schemeSectionList[0].Data_Filled_Successfully__c = true;

                    update schemeSectionList;
                    response.sectionUpdateResult = true;
                } else {
                    response.sectionUpdateResult = false;
                }
            }

            // 2b. If the Proposal has been Submitted, close out its
            //     Scheme_Section__c records (Reopen_Status__c = 'Closed').
            //     Proposal_Status__c is re-queried since it is not part of
            //     the request payload and may be set by a separate process.
            Integer sectionsClosedCount = 0;
            if (String.isNotBlank(proposal.Id)) {
                List<Proposal__c> submittedCheck = [
                    SELECT Id, Proposal_Status__c
                    FROM Proposal__c
                    WHERE Id = :proposal.Id
                    LIMIT 1
                ];

                if (!submittedCheck.isEmpty()
                    && submittedCheck[0].Proposal_Status__c != PROPOSAL_STATUS_DRAFT) {

                    List<Scheme_Section__c> sectionsToClose = [
                        SELECT Id, Reopen_Status__c, Application_Stages__c
                        FROM Scheme_Section__c
                        WHERE Applicant_Proposal_Association__c = :apa.Id
                        AND Reopen_Status__c != :REOPEN_STATUS_CLOSED
                        AND Section_Name__c = :req.sectionName
                        AND Application_Stages__c = 'Prelims'
                    ];

                    if (!sectionsToClose.isEmpty()) {
                        for (Scheme_Section__c sec : sectionsToClose) {
                            sec.Reopen_Status__c = REOPEN_STATUS_CLOSED;
                        }
                        update sectionsToClose;
                        sectionsClosedCount = sectionsToClose.size();
                    }
                }
            }
            response.sectionsClosedCount = sectionsClosedCount;

            // 3. Create/Update Applicant_Host_Association__c records
            List<Id> hostAssociationIds = new List<Id>();
            List<Id> createdHostAccountIds = new List<Id>();

            if (req.hosts != null && !req.hosts.isEmpty()) {

                // 3a. Bulk-create Accounts for any host with no hostAccountId
                //     but a hostAccountName supplied in the payload.
                List<Integer> newAccountHostIndexes = new List<Integer>();
                List<Account> newAccountsToInsert = new List<Account>();

                for (Integer i = 0; i < req.hosts.size(); i++) {
                    HostInput h = req.hosts[i];
                    if (String.isBlank(h.hostAccountId) && String.isNotBlank(h.hostAccountName)) {
                        Account acc = new Account();
                        acc.Name = h.hostAccountName;
                        acc.Phone = h.hostAccountPhone;
                        acc.Email__c = h.hostAccountEmail;
                        acc.District__c = h.hostAccountDistrict;
                        acc.BillingStreet = h.hostAccountBillingStreet;
                        acc.BillingCity = h.hostAccountBillingCity;
                        acc.BillingState = h.hostAccountBillingState;
                        acc.BillingPostalCode = h.hostAccountBillingPostalCode;
                        acc.BillingCountry = h.hostAccountBillingCountry;
                        acc.Type = 'Host';
                        newAccountsToInsert.add(acc);
                        newAccountHostIndexes.add(i);
                    }
                }

                if (!newAccountsToInsert.isEmpty()) {
                    insert newAccountsToInsert;
                    for (Integer k = 0; k < newAccountHostIndexes.size(); k++) {
                        Integer hostIdx = newAccountHostIndexes[k];
                        req.hosts[hostIdx].hostAccountId = newAccountsToInsert[k].Id;
                        createdHostAccountIds.add(newAccountsToInsert[k].Id);
                    }
                }

                // 3b. Build the Applicant_Host_Association__c records
                //     (hostAccountId is now populated for newly created
                //     Accounts too, via step 3a above)
                List<Applicant_Host_Association__c> hostRecords = new List<Applicant_Host_Association__c>();
                for (HostInput h : req.hosts) {
                    if (String.isBlank(h.hostAccountId)) {
                        continue; // skip incomplete entries (no existing Id, no Name to create one)
                    }
                    Applicant_Host_Association__c aha = new Applicant_Host_Association__c();
                    if (String.isNotBlank(h.hostAssociationId)) {
                        aha.Id = h.hostAssociationId;
                    }
                    aha.Applicant__c = req.contactId;
                    aha.Host__c = h.hostAccountId;
                    aha.Proposal__c = proposal.Id;
                    aha.Is_the_Host_Instituition_not_for_profit__c = h.isNonProfit;
                    // aha.Roles__c = h.roles;
                    hostRecords.add(aha);
                }
                if (!hostRecords.isEmpty()) {
                    upsert hostRecords;
                    for (Applicant_Host_Association__c r : hostRecords) {
                        hostAssociationIds.add(r.Id);
                    }
                }
            }

            response.success = true;
            response.message = String.isNotBlank(req.proposalId)
                ? 'Proposal updated successfully.'
                : 'Proposal created successfully.';
            response.proposalId = proposal.Id;
            response.applicantProposalAssociationId = apa.Id;
            response.hostAssociationIds = hostAssociationIds;
            response.createdHostAccountIds = createdHostAccountIds;

        } catch (Exception ex) {
            Database.rollback(sp);
            response.success = false;
            response.message = 'An error occurred while saving proposal details: ' + ex.getMessage();
        }

        return response;
    }

    /**
     * Resolves the Proposal__c RecordTypeId from the Record Type Developer Name
     * supplied in the request payload.
     *
     * Uses Schema describe (instead of a RecordType SOQL query) so we can also
     * verify the record type is assigned to / available for the running user.
     * Without this check, a record type that exists in the org but is not
     * assigned to the running user's profile/permission set fails later at
     * upsert with INVALID_CROSS_REFERENCE_KEY.
     */
    private static Id resolveRecordTypeId(String recordTypeDeveloperName) {

        Schema.RecordTypeInfo rtInfo = Schema.SObjectType.Proposal__c
            .getRecordTypeInfosByDeveloperName()
            .get(recordTypeDeveloperName);

        if (rtInfo == null) {
            throw new ProposalDetailsException('Proposal Record Type not found for developer name: ' + recordTypeDeveloperName);
        }

        if (!rtInfo.isActive()) {
            throw new ProposalDetailsException('Proposal Record Type is inactive: ' + recordTypeDeveloperName);
        }

        if (!rtInfo.isAvailable()) {
            throw new ProposalDetailsException(
                'Proposal Record Type "' + recordTypeDeveloperName
                + '" is not assigned to the running user (' + UserInfo.getUserName()
                + '). Assign it via the user\'s Profile or a Permission Set.'
            );
        }

        return rtInfo.getRecordTypeId();
    }

    private static String getStage(String yearlySchemeId) {
        List<Yearly_Schemes__c> schemes = [
            SELECT Application_Stages__c
            FROM Yearly_Schemes__c
            WHERE Id = :yearlySchemeId
            LIMIT 1
        ];

        return schemes.isEmpty() ? null : schemes[0].Application_Stages__c;
    }

    // ---------- Custom Exception ----------

    global class ProposalDetailsException extends Exception {}

    // ---------- Request Wrappers ----------

    global class RequestWrapper {
        public String proposalId;
        public String yearlySchemeId;
        public String contactId;
        public String applicantProposalAssociationId;
        public String recordTypeDeveloperName;
        public Boolean proposalInBasicBiomedicalResearch;
        public List<HostInput> hosts;
        public String sectionName;
    }

    global class HostInput {
        public String hostAssociationId;
        public String hostAccountId;
        public String isNonProfit;
        // public String roles;

        // Used to create a new Account when hostAccountId is blank.
        // Mirrors the fields on HostWrapper / Account.
        public String hostAccountName;
        public String hostAccountPhone;
        public String hostAccountEmail;
        public String hostAccountDistrict;
        public String hostAccountBillingStreet;
        public String hostAccountBillingCity;
        public String hostAccountBillingState;
        public String hostAccountBillingPostalCode;
        public String hostAccountBillingCountry;
    }

    // ---------- Response Wrapper ----------

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public String proposalId;
        public String applicantProposalAssociationId;
        public List<Id> hostAssociationIds;
        public List<Id> createdHostAccountIds;
        public Boolean sectionUpdateResult;
        public Integer sectionsClosedCount;
    }
}





/*
@RestResource(urlMapping='/proposalDetailsBasic')
global without sharing class ProposalDetailsBasicAPI {

    private static final String PROPOSAL_STATUS_DRAFT = 'Draft';
    private static final String REOPEN_STATUS_CLOSED = 'Closed';

    @HttpPost
    global static ResponseWrapper saveProposalDetails() {

        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint();

        try {
            String requestBody = RestContext.request.requestBody.toString();
            RequestWrapper req = (RequestWrapper) JSON.deserialize(requestBody, RequestWrapper.class);

            if (String.isBlank(req.contactId)) {
                response.success = false;
                response.message = 'Missing required field: contactId.';
                return response;
            }

            if (String.isBlank(req.yearlySchemeId)) {
                response.success = false;
                response.message = 'Missing required field: yearlySchemeId.';
                return response;
            }

            if (String.isBlank(req.recordTypeDeveloperName)) {
                response.success = false;
                response.message = 'Missing required field: recordTypeDeveloperName.';
                return response;
            }

            // Resolve the Proposal Record Type from the Developer Name sent in the payload
            Id resolvedRecordTypeId = resolveRecordTypeId(req.recordTypeDeveloperName);
            String appStage = getStage(req.yearlySchemeId);
            System.debug('Stage: ' + appStage);

            // 1. Create/Update Proposal__c
            Proposal__c proposal = new Proposal__c();
            if (String.isNotBlank(req.proposalId)) {
                proposal.Id = req.proposalId;
            }
            proposal.RecordTypeId = resolvedRecordTypeId;
            proposal.Yearly_Scheme__c = req.yearlySchemeId;
            proposal.Proposal_In_Basic_Biomedical_Research__c = req.proposalInBasicBiomedicalResearch == null ? false : req.proposalInBasicBiomedicalResearch;
            proposal.Application_Stages__c = appStage;
            upsert proposal;

            // 2. Create/Update Applicant_Proposal_Association__c
            Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
            if (String.isNotBlank(req.applicantProposalAssociationId)) {
                apa.Id = req.applicantProposalAssociationId;
            }
            apa.Contact__c = req.contactId;
            apa.Proposal__c = proposal.Id;
            apa.Yearly_Scheme__c = req.yearlySchemeId;
            apa.Is_Coordinator__c = true;
            upsert apa;
            System.debug('apaId: ' + req.applicantProposalAssociationId);

            String sectionName = req.sectionName;
            System.debug('sectionName : ' + sectionName);

            if (String.isNotBlank(req.sectionName)) {
                List<Scheme_Section__c> schemeSectionList = [
                    SELECT Id, Name, Applicant_Proposal_Association__c, Data_Filled_Successfully__c, Section_Name__c, Reopen_Status__c,Application_Stages__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :apa.Id
                    AND Section_Name__c = :req.sectionName
                    AND Application_Stages__c ='Prelims'
                ];
                System.debug('  : ' + schemeSectionList);

                if (!schemeSectionList.isEmpty()) {
                    schemeSectionList[0].Data_Filled_Successfully__c = true;

                    update schemeSectionList;
                    response.sectionUpdateResult = true;
                } else {
                    response.sectionUpdateResult = false;
                }
            }

            // 2b. If the Proposal has been Submitted, close out all its
            //     Scheme_Section__c records (Reopen_Status__c = 'Closed').
            //     Proposal_Status__c is re-queried since it is not part of
            //     the request payload and may be set by a separate process.
            Integer sectionsClosedCount = 0;
            if (String.isNotBlank(proposal.Id)) {
                List<Proposal__c> submittedCheck = [
                    SELECT Id, Proposal_Status__c
                    FROM Proposal__c
                    WHERE Id = :proposal.Id
                    LIMIT 1
                ];

                if (!submittedCheck.isEmpty()
                    && submittedCheck[0].Proposal_Status__c != PROPOSAL_STATUS_DRAFT) {

                    List<Scheme_Section__c> sectionsToClose = [
                        SELECT Id, Reopen_Status__c,Application_Stages__c
                        FROM Scheme_Section__c
                        WHERE Applicant_Proposal_Association__c = :apa.Id
                        AND Reopen_Status__c != :REOPEN_STATUS_CLOSED AND Section_Name__c = :req.sectionName AND Application_Stages__c ='Prelims'
                    ];

                    if (!sectionsToClose.isEmpty()) {
                        for (Scheme_Section__c sec : sectionsToClose) {
                            sec.Reopen_Status__c = REOPEN_STATUS_CLOSED;
                        }
                        update sectionsToClose;
                        sectionsClosedCount = sectionsToClose.size();
                    }
                }
            }
            response.sectionsClosedCount = sectionsClosedCount;

            // 3. Create/Update Applicant_Host_Association__c records
            List<Id> hostAssociationIds = new List<Id>();
            List<Id> createdHostAccountIds = new List<Id>();

            if (req.hosts != null && !req.hosts.isEmpty()) {

                // 3a. Bulk-create Accounts for any host with no hostAccountId
                //     but a hostAccountName supplied in the payload.
                List<Integer> newAccountHostIndexes = new List<Integer>();
                List<Account> newAccountsToInsert = new List<Account>();

                for (Integer i = 0; i < req.hosts.size(); i++) {
                    HostInput h = req.hosts[i];
                    if (String.isBlank(h.hostAccountId) && String.isNotBlank(h.hostAccountName)) {
                        Account acc = new Account();
                        acc.Name = h.hostAccountName;
                        acc.Phone = h.hostAccountPhone;
                        acc.Email__c = h.hostAccountEmail;
                        acc.District__c = h.hostAccountDistrict;
                        acc.BillingStreet = h.hostAccountBillingStreet;
                        acc.BillingCity = h.hostAccountBillingCity;
                        acc.BillingState = h.hostAccountBillingState;
                        acc.BillingPostalCode = h.hostAccountBillingPostalCode;
                        acc.BillingCountry = h.hostAccountBillingCountry;
                        acc.Type = 'Host';
                        newAccountsToInsert.add(acc);
                        newAccountHostIndexes.add(i);
                    }
                }

                if (!newAccountsToInsert.isEmpty()) {
                    insert newAccountsToInsert;
                    for (Integer k = 0; k < newAccountHostIndexes.size(); k++) {
                        Integer hostIdx = newAccountHostIndexes[k];
                        req.hosts[hostIdx].hostAccountId = newAccountsToInsert[k].Id;
                        createdHostAccountIds.add(newAccountsToInsert[k].Id);
                    }
                }

                // 3b. Build the Applicant_Host_Association__c records
                //     (hostAccountId is now populated for newly created
                //     Accounts too, via step 3a above)
                List<Applicant_Host_Association__c> hostRecords = new List<Applicant_Host_Association__c>();
                for (HostInput h : req.hosts) {
                    if (String.isBlank(h.hostAccountId)) {
                        continue; // skip incomplete entries (no existing Id, no Name to create one)
                    }
                    Applicant_Host_Association__c aha = new Applicant_Host_Association__c();
                    if (String.isNotBlank(h.hostAssociationId)) {
                        aha.Id = h.hostAssociationId;
                    }
                    aha.Applicant__c = req.contactId;
                    aha.Host__c = h.hostAccountId;
                    aha.Proposal__c = proposal.Id;
                    aha.Is_the_Host_Instituition_not_for_profit__c = h.isNonProfit;
                    // aha.Roles__c = h.roles;
                    hostRecords.add(aha);
                }
                if (!hostRecords.isEmpty()) {
                    upsert hostRecords;
                    for (Applicant_Host_Association__c r : hostRecords) {
                        hostAssociationIds.add(r.Id);
                    }
                }
            }

            response.success = true;
            response.message = String.isNotBlank(req.proposalId)
                ? 'Proposal updated successfully.'
                : 'Proposal created successfully.';
            response.proposalId = proposal.Id;
            response.applicantProposalAssociationId = apa.Id;
            response.hostAssociationIds = hostAssociationIds;
            response.createdHostAccountIds = createdHostAccountIds;

        } catch (Exception ex) {
            Database.rollback(sp);
            response.success = false;
            response.message = 'An error occurred while saving proposal details: ' + ex.getMessage();
        }

        return response;
    }

    /**
     * Resolves the Proposal__c RecordTypeId from the Record Type Developer Name
     * supplied in the request payload.
     /
    private static Id resolveRecordTypeId(String recordTypeDeveloperName) {

        List<RecordType> recordTypes = [
            SELECT Id
            FROM RecordType
            WHERE SObjectType = 'Proposal__c'
            AND DeveloperName = :recordTypeDeveloperName
            AND IsActive = true
            LIMIT 1
        ];

        if (recordTypes.isEmpty()) {
            throw new ProposalDetailsException('Proposal Record Type not found for developer name: ' + recordTypeDeveloperName);
        }

        return recordTypes[0].Id;
    }

    private static String getStage(String yearlySchemeId) {
        List<Yearly_Schemes__c> schemes = [
            SELECT Application_Stages__c
            FROM Yearly_Schemes__c
            WHERE Id = :yearlySchemeId
            LIMIT 1
        ];

        return schemes.isEmpty() ? null : schemes[0].Application_Stages__c;
    }

    // ---------- Custom Exception ----------

    global class ProposalDetailsException extends Exception {}

    // ---------- Request Wrappers ----------

    global class RequestWrapper {
        public String proposalId;
        public String yearlySchemeId;
        public String contactId;
        public String applicantProposalAssociationId;
        public String recordTypeDeveloperName;
        public Boolean proposalInBasicBiomedicalResearch;
        public List<HostInput> hosts;
        public String sectionName;
    }

    global class HostInput {
        public String hostAssociationId;
        public String hostAccountId;
        public String isNonProfit;
        // public String roles;

        // Used to create a new Account when hostAccountId is blank.
        // Mirrors the fields on HostWrapper / Account.
        public String hostAccountName;
        public String hostAccountPhone;
        public String hostAccountEmail;
        public String hostAccountDistrict;
        public String hostAccountBillingStreet;
        public String hostAccountBillingCity;
        public String hostAccountBillingState;
        public String hostAccountBillingPostalCode;
        public String hostAccountBillingCountry;
    }

    // ---------- Response Wrapper ----------

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public String proposalId;
        public String applicantProposalAssociationId;
        public List<Id> hostAssociationIds;
        public List<Id> createdHostAccountIds;
        public Boolean sectionUpdateResult;
        public Integer sectionsClosedCount;
    }
}*/














/**
 * @description
 * POST REST API to create OR update a Proposal, together with its:
 *   - Applicant_Proposal_Association__c (the Applicant tied to the Proposal)
 *   - Applicant_Host_Association__c     (0..N Hosts for that Proposal/Applicant)
 * all in a single request / single transaction.
 *
 * The Proposal's RecordTypeId is NOT passed in directly. Instead it is
 * derived from "yearlySchemeId":
 *   Yearly_Schemes__c.Scheme_Items__c (lookup) --> Scheme_Items__c.Name
 *   --> mapped to a Proposal__c Record Type Developer Name (see
 *       SCHEME_ITEM_TO_RECORD_TYPE below) --> resolved to the actual
 *       RecordTypeId at runtime via Schema describe (so this works across
 *       sandboxes/orgs without hardcoded 15/18-char Ids).
 *
 * NOTE: Assumes the "Scheme Items" object's API name is Scheme_Items__c.
 * Update SCHEME_ITEMS_OBJECT references below if the actual API name differs.
 *
 * HOST ACCOUNT HANDLING:
 *   For each entry in "hosts":
 *     - If "hostAccountId" is provided, that existing Account is used as the Host.
 *     - If "hostAccountId" is blank but "hostAccountName" is provided, a new
 *       Account is created (bulk-safe, single DML for all such hosts in the
 *       request) using the Account fields supplied in the payload, and the
 *       newly created Account's Id is used as the Host.
 *     - If both are blank, that host entry is skipped.
 *
 * SUBMITTED PROPOSAL -> CLOSE SECTIONS:
 *   After the Proposal is upserted, its current Proposal_Status__c is
 *   re-queried (it is not part of the request payload; it is expected to be
 *   set by a separate submit process/flow). If Proposal_Status__c =
 *   'Submitted', ALL Scheme_Section__c records tied to this Proposal's
 *   Applicant_Proposal_Association__c are bulk-updated so that
 *   Reopen_Status__c = 'Closed'. This runs regardless of whether
 *   "sectionName" was supplied in the payload, and is bulk-safe
 *   (single SOQL, single DML) and covered by the existing savepoint.
 *
 * Endpoint:
 *   POST /services/apexrest/proposalDetailsBasic
 *
 * CREATE vs UPDATE:
 *   - Pass no "proposalId" (or blank) -> creates a new Proposal__c.
 *   - Pass an existing "proposalId" -> updates that Proposal__c.
 *   - Same pattern applies per-record for applicantProposalAssociationId
 *     and hostAssociationId (inside each host) -> if provided, that
 *     specific record is updated; if blank, a new one is created.
 *
 * Sample Request Body (existing host Account):
 * {
 *   "proposalId": "a0Y...",                 // omit/blank to create a new Proposal
 *   "yearlySchemeId": "a0W...",
 *   "contactId": "003...",
 *   "applicantProposalAssociationId": "a0Z...", // omit/blank to create new
 *   "proposalInBasicBiomedicalResearch": true,
 *   "hosts": [
 *     {
 *       "hostAssociationId": "a0X...",      // omit/blank to create new
 *       "hostAccountId": "001...",
 *       "isNonProfit": "Yes"
 *     }
 *   ]
 * }
 *
 * Sample Request Body (new host Account created on the fly):
 * {
 *   "proposalId": "a0Y...",
 *   "yearlySchemeId": "a0W...",
 *   "contactId": "003...",
 *   "hosts": [
 *     {
 *       "hostAccountName": "St. John's Research Institute",
 *       "hostAccountPhone": "080-12345678",
 *       "hostAccountEmail": "contact@sjri.org",
 *       "hostAccountDistrict": "Bengaluru Urban",
 *       "hostAccountBillingStreet": "Sarjapur Road",
 *       "hostAccountBillingCity": "Bengaluru",
 *       "hostAccountBillingState": "Karnataka",
 *       "hostAccountBillingPostalCode": "560034",
 *       "hostAccountBillingCountry": "India",
 *       "isNonProfit": "Yes"
 *     }
 *   ]
 * }
 *
 * Sample Response Body:
 * {
 *   "success": true,
 *   "message": "Proposal created successfully.",
 *   "proposalId": "a0Y...",
 *   "applicantProposalAssociationId": "a0Z...",
 *   "hostAssociationIds": ["a0X..."],
 *   "createdHostAccountIds": ["001..."],
 *   "sectionUpdateResult": null,
 *   "sectionsClosedCount": 0
 * }
 */

 /*
@RestResource(urlMapping='/proposalDetailsBasic')
global without sharing class ProposalDetailsBasicAPI {

    // Scheme Item Name -> Proposal__c Record Type Developer Name
    private static final Map<String, String> SCHEME_ITEM_TO_RECORD_TYPE = new Map<String, String>{
        'Career Development Grants [CDG]' => 'Career_Development_Grants_CDG',
        'Catalytic Collaborative Grants [CCG]' => 'Catalytic_Collaborative_Grants_CCG',
        'Clinical and Public Health Early Career Research Fellowship – [CPHE]' => 'Clinical_and_Public_Health_Early_Career_Research_Fellowship_CPHE',
        'Clinical and Public Health Intermediate Research Fellowship - [CPHI]' => 'Clinical_and_Public_Health_Intermediate_Research_Fellowship_CPHI',
        'Early Career Fellowship - Basic [ECF]' => 'Early_Career_Fellowship_Basic_ECF',
        'Intermediate Fellowship - Basic[IF]' => 'Intermediate_Fellowship_Basic',
        'Multi-institutional Collaborative Grants [MCG]' => 'Multi_institutional_Collaborative_Grants_MCG',
        'RM Fellowships [RMF]' => 'RM_Fellowships_RMF',
        'RM Grants [RMG]' => 'RM_Grants_RMG',
        'RM Travel Bursaries [RMTB]' => 'RM_Travel_Bursaries_RMTB'
    };

    private static final String PROPOSAL_STATUS_DRAFT = 'Draft';
    private static final String REOPEN_STATUS_CLOSED = 'Closed';

    @HttpPost
    global static ResponseWrapper saveProposalDetails() {

        ResponseWrapper response = new ResponseWrapper();
        Savepoint sp = Database.setSavepoint();

        try {
            String requestBody = RestContext.request.requestBody.toString();
            RequestWrapper req = (RequestWrapper) JSON.deserialize(requestBody, RequestWrapper.class);

            if (String.isBlank(req.contactId)) {
                response.success = false;
                response.message = 'Missing required field: contactId.';
                return response;
            }

            if (String.isBlank(req.yearlySchemeId)) {
                response.success = false;
                response.message = 'Missing required field: yearlySchemeId.';
                return response;
            }

            // Resolve the Proposal Record Type from the Yearly Scheme's Scheme Item
            Id resolvedRecordTypeId = resolveRecordTypeId(req.yearlySchemeId);
            String appStage = getStage(req.yearlySchemeId);
            System.debug('Stage: ' + appStage);

            // 1. Create/Update Proposal__c
            Proposal__c proposal = new Proposal__c();
            if (String.isNotBlank(req.proposalId)) {
                proposal.Id = req.proposalId;
            }
            proposal.RecordTypeId = resolvedRecordTypeId;
            proposal.Yearly_Scheme__c = req.yearlySchemeId;
            proposal.Proposal_In_Basic_Biomedical_Research__c = req.proposalInBasicBiomedicalResearch == null ? false : req.proposalInBasicBiomedicalResearch;
            proposal.Application_Stages__c = appStage;
            upsert proposal;

            // 2. Create/Update Applicant_Proposal_Association__c
            Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
            if (String.isNotBlank(req.applicantProposalAssociationId)) {
                apa.Id = req.applicantProposalAssociationId;
            }
            apa.Contact__c = req.contactId;
            apa.Proposal__c = proposal.Id;
            apa.Yearly_Scheme__c = req.yearlySchemeId;
            apa.Is_Coordinator__c = true;
            upsert apa;
            System.debug('apaId: ' + req.applicantProposalAssociationId);

            String sectionName = req.sectionName;
            System.debug('sectionName : ' + sectionName);

            if (String.isNotBlank(req.sectionName)) {
                List<Scheme_Section__c> schemeSectionList = [
                    SELECT Id, Name, Applicant_Proposal_Association__c, Data_Filled_Successfully__c, Section_Name__c, Reopen_Status__c,Application_Stages__c
                    FROM Scheme_Section__c
                    WHERE Applicant_Proposal_Association__c = :apa.Id
                    AND Section_Name__c = :req.sectionName
                    AND Application_Stages__c ='Prelims'
                ];
                System.debug('  : ' + schemeSectionList);

                if (!schemeSectionList.isEmpty()) {
                    schemeSectionList[0].Data_Filled_Successfully__c = true;

                    update schemeSectionList;
                    response.sectionUpdateResult = true;
                } else {
                    response.sectionUpdateResult = false;
                }
            }

            // 2b. If the Proposal has been Submitted, close out all its
            //     Scheme_Section__c records (Reopen_Status__c = 'Closed').
            //     Proposal_Status__c is re-queried since it is not part of
            //     the request payload and may be set by a separate process.
            Integer sectionsClosedCount = 0;
            if (String.isNotBlank(proposal.Id)) {
                List<Proposal__c> submittedCheck = [
                    SELECT Id, Proposal_Status__c
                    FROM Proposal__c
                    WHERE Id = :proposal.Id
                    LIMIT 1
                ];

                if (!submittedCheck.isEmpty()
                    && submittedCheck[0].Proposal_Status__c != PROPOSAL_STATUS_DRAFT) {

                    List<Scheme_Section__c> sectionsToClose = [
                        SELECT Id, Reopen_Status__c,Application_Stages__c
                        FROM Scheme_Section__c
                        WHERE Applicant_Proposal_Association__c = :apa.Id
                        AND Reopen_Status__c != :REOPEN_STATUS_CLOSED AND Section_Name__c = :req.sectionName AND Application_Stages__c ='Prelims'
                    ];

                    if (!sectionsToClose.isEmpty()) {
                        for (Scheme_Section__c sec : sectionsToClose) {
                            sec.Reopen_Status__c = REOPEN_STATUS_CLOSED;
                        }
                        update sectionsToClose;
                        sectionsClosedCount = sectionsToClose.size();
                    }
                }
            }
            response.sectionsClosedCount = sectionsClosedCount;

            // 3. Create/Update Applicant_Host_Association__c records
            List<Id> hostAssociationIds = new List<Id>();
            List<Id> createdHostAccountIds = new List<Id>();

            if (req.hosts != null && !req.hosts.isEmpty()) {

                // 3a. Bulk-create Accounts for any host with no hostAccountId
                //     but a hostAccountName supplied in the payload.
                List<Integer> newAccountHostIndexes = new List<Integer>();
                List<Account> newAccountsToInsert = new List<Account>();

                for (Integer i = 0; i < req.hosts.size(); i++) {
                    HostInput h = req.hosts[i];
                    if (String.isBlank(h.hostAccountId) && String.isNotBlank(h.hostAccountName)) {
                        Account acc = new Account();
                        acc.Name = h.hostAccountName;
                        acc.Phone = h.hostAccountPhone;
                        acc.Email__c = h.hostAccountEmail;
                        acc.District__c = h.hostAccountDistrict;
                        acc.BillingStreet = h.hostAccountBillingStreet;
                        acc.BillingCity = h.hostAccountBillingCity;
                        acc.BillingState = h.hostAccountBillingState;
                        acc.BillingPostalCode = h.hostAccountBillingPostalCode;
                        acc.BillingCountry = h.hostAccountBillingCountry;
                        acc.Type = 'Host';
                        newAccountsToInsert.add(acc);
                        newAccountHostIndexes.add(i);
                    }
                }

                if (!newAccountsToInsert.isEmpty()) {
                    insert newAccountsToInsert;
                    for (Integer k = 0; k < newAccountHostIndexes.size(); k++) {
                        Integer hostIdx = newAccountHostIndexes[k];
                        req.hosts[hostIdx].hostAccountId = newAccountsToInsert[k].Id;
                        createdHostAccountIds.add(newAccountsToInsert[k].Id);
                    }
                }

                // 3b. Build the Applicant_Host_Association__c records
                //     (hostAccountId is now populated for newly created
                //     Accounts too, via step 3a above)
                List<Applicant_Host_Association__c> hostRecords = new List<Applicant_Host_Association__c>();
                for (HostInput h : req.hosts) {
                    if (String.isBlank(h.hostAccountId)) {
                        continue; // skip incomplete entries (no existing Id, no Name to create one)
                    }
                    Applicant_Host_Association__c aha = new Applicant_Host_Association__c();
                    if (String.isNotBlank(h.hostAssociationId)) {
                        aha.Id = h.hostAssociationId;
                    }
                    aha.Applicant__c = req.contactId;
                    aha.Host__c = h.hostAccountId;
                    aha.Proposal__c = proposal.Id;
                    aha.Is_the_Host_Instituition_not_for_profit__c = h.isNonProfit;
                    // aha.Roles__c = h.roles;
                    hostRecords.add(aha);
                }
                if (!hostRecords.isEmpty()) {
                    upsert hostRecords;
                    for (Applicant_Host_Association__c r : hostRecords) {
                        hostAssociationIds.add(r.Id);
                    }
                }
            }

            response.success = true;
            response.message = String.isNotBlank(req.proposalId)
                ? 'Proposal updated successfully.'
                : 'Proposal created successfully.';
            response.proposalId = proposal.Id;
            response.applicantProposalAssociationId = apa.Id;
            response.hostAssociationIds = hostAssociationIds;
            response.createdHostAccountIds = createdHostAccountIds;

        } catch (Exception ex) {
            Database.rollback(sp);
            response.success = false;
            response.message = 'An error occurred while saving proposal details: ' + ex.getMessage();
        }

        return response;
    }

    /**
     * Resolves the Proposal__c RecordTypeId from a Yearly Scheme:
     *   Yearly_Schemes__c -> Scheme_Items__c (lookup) -> Scheme_Items__c.Name
     *   -> SCHEME_ITEM_TO_RECORD_TYPE map -> Schema describe -> RecordTypeId
     /
    private static Id resolveRecordTypeId(String yearlySchemeId) {

        List<Yearly_Schemes__c> schemes = [
            SELECT Id, Scheme_Items__c
            FROM Yearly_Schemes__c
            WHERE Id = :yearlySchemeId
            LIMIT 1
        ];

        if (schemes.isEmpty()) {
            throw new ProposalDetailsException('Yearly Scheme not found for Id: ' + yearlySchemeId);
        }

        Yearly_Schemes__c scheme = schemes[0];
        if (scheme.Scheme_Items__c == null) {
            throw new ProposalDetailsException('Yearly Scheme has no Scheme Item linked: ' + yearlySchemeId);
        }

        List<Scheme_Items__c> schemeItems = [
            SELECT Id, Name
            FROM Scheme_Items__c
            WHERE Id = :scheme.Scheme_Items__c
            LIMIT 1
        ];

        if (schemeItems.isEmpty()) {
            throw new ProposalDetailsException('Scheme Item not found for Id: ' + scheme.Scheme_Items__c);
        }

        String schemeItemName = schemeItems[0].Name;
        String recordTypeDevName = SCHEME_ITEM_TO_RECORD_TYPE.get(schemeItemName);

        if (String.isBlank(recordTypeDevName)) {
            throw new ProposalDetailsException('No Record Type mapping found for Scheme Item: ' + schemeItemName);
        }

        Schema.RecordTypeInfo rtInfo = Schema.SObjectType.Proposal__c
            .getRecordTypeInfosByDeveloperName()
            .get(recordTypeDevName);

        if (rtInfo == null) {
            throw new ProposalDetailsException('Proposal Record Type not found for developer name: ' + recordTypeDevName);
        }

        return rtInfo.getRecordTypeId();
    }

    private static String getStage(String yearlySchemeId) {
        List<Yearly_Schemes__c> schemes = [
            SELECT Application_Stages__c
            FROM Yearly_Schemes__c
            WHERE Id = :yearlySchemeId
            LIMIT 1
        ];

        return schemes.isEmpty() ? null : schemes[0].Application_Stages__c;
    }

    // ---------- Custom Exception ----------

    global class ProposalDetailsException extends Exception {}

    // ---------- Request Wrappers ----------

    global class RequestWrapper {
        public String proposalId;
        public String yearlySchemeId;
        public String contactId;
        public String applicantProposalAssociationId;
        public Boolean proposalInBasicBiomedicalResearch;
        public List<HostInput> hosts;
        public String sectionName;
    }

    global class HostInput {
        public String hostAssociationId;
        public String hostAccountId;
        public String isNonProfit;
        // public String roles;

        // Used to create a new Account when hostAccountId is blank.
        // Mirrors the fields on HostWrapper / Account.
        public String hostAccountName;
        public String hostAccountPhone;
        public String hostAccountEmail;
        public String hostAccountDistrict;
        public String hostAccountBillingStreet;
        public String hostAccountBillingCity;
        public String hostAccountBillingState;
        public String hostAccountBillingPostalCode;
        public String hostAccountBillingCountry;
    }

    // ---------- Response Wrapper ----------

    global class ResponseWrapper {
        public Boolean success;
        public String message;
        public String proposalId;
        public String applicantProposalAssociationId;
        public List<Id> hostAssociationIds;
        public List<Id> createdHostAccountIds;
        public Boolean sectionUpdateResult;
        public Integer sectionsClosedCount;
    }
}*/