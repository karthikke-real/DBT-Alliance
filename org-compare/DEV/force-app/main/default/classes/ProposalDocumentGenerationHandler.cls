public without sharing class ProposalDocumentGenerationHandler {

    public static void handleAwardStatus(List<Proposal__c> newRecords,Map<Id, Proposal__c> oldMap) {
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c proposal : newRecords) {
            Proposal__c oldProposal = oldMap.get(proposal.Id);
            if ( proposal.Proposal_Status__c == 'Award' && oldProposal != null && oldProposal.Proposal_Status__c != 'Award') {
                proposalIds.add(proposal.Id);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }
        List<DocumentTemplate> templates = [SELECT Id FROM DocumentTemplate WHERE Name = 'Award_Letter_Final_2025' AND Status = 'Active' LIMIT 1];
        if (templates.isEmpty()) {
            System.debug(LoggingLevel.ERROR,'Active CLM Document Template Proposal not found.');
            return;
        }
        Map<Id, Proposal__c> proposalsById = new Map<Id, Proposal__c>([
            SELECT Id, Name, Proposal_Id__c, Project_Title__c, Total_Approved_Amount__c, Grant_Start_Date_Formula__c,
                   Total_Ring_Fenced_Approved_Amount__c, Total_Transfer_Approved_Amount__c
            FROM Proposal__c WHERE Id IN :proposalIds
        ]);

        // Child records of Proposal__c (first record per proposal wins, oldest first)
        Map<Id, Proposal_Participant_Association__c> sponsorByProposal = new Map<Id, Proposal_Participant_Association__c>();
        for (Proposal_Participant_Association__c ppa : [
            SELECT Proposal__c, Participant__r.Name, Participant__r.Salutation, Participant__r.Title__c,
                   Participant__r.Account.Name, Participant__r.MailingStreet, Participant__r.MailingCity,
                   Participant__r.MailingState, Participant__r.MailingPostalCode, Participant__r.MailingCountry
            FROM Proposal_Participant_Association__c
            WHERE Proposal__c IN :proposalIds
            ORDER BY CreatedDate ASC
        ]) {
            if (!sponsorByProposal.containsKey(ppa.Proposal__c)) {
                sponsorByProposal.put(ppa.Proposal__c, ppa);
            }
        }
        Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds
            ORDER BY CreatedDate ASC
        ]) {
            if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                applicantByProposal.put(apa.Proposal__c, apa);
            }
        }
        Map<Id, Applicant_Host_Association__c> hostByProposal = new Map<Id, Applicant_Host_Association__c>();
        for (Applicant_Host_Association__c aha : [
            SELECT Proposal__c, Host__r.Name
            FROM Applicant_Host_Association__c
            WHERE Proposal__c IN :proposalIds
            ORDER BY CreatedDate ASC
        ]) {
            if (!hostByProposal.containsKey(aha.Proposal__c)) {
                hostByProposal.put(aha.Proposal__c, aha);
            }
        }
        Map<Id, List<Map<String, Object>>> ringFencedRows = new Map<Id, List<Map<String, Object>>>();
        Map<Id, List<Map<String, Object>>> transferableRows = new Map<Id, List<Map<String, Object>>>();
        for (Expense_Detail__c ed : [
            SELECT Proposal__c, Type__c, Budget_Head__c, Approved_Amount__c
            FROM Expense_Detail__c
            WHERE Proposal__c IN :proposalIds AND Type__c IN ('Ring Fenced', 'Transferable')
            ORDER BY CreatedDate ASC
        ]) {
            if (ed.Type__c == 'Ring Fenced') {
                if (!ringFencedRows.containsKey(ed.Proposal__c)) {
                    ringFencedRows.put(ed.Proposal__c, new List<Map<String, Object>>());
                }
                ringFencedRows.get(ed.Proposal__c).add(new Map<String, Object>{
                    'RingFencedHeadName' => ed.Budget_Head__c,
                    'ApprovedAmtForRingFenced' => formatAmount(ed.Approved_Amount__c)
                });
            } else {
                if (!transferableRows.containsKey(ed.Proposal__c)) {
                    transferableRows.put(ed.Proposal__c, new List<Map<String, Object>>());
                }
                transferableRows.get(ed.Proposal__c).add(new Map<String, Object>{
                    'TransferableHeadName' => ed.Budget_Head__c,
                    'ApprovedAmtForTransferable' => formatAmount(ed.Approved_Amount__c)
                });
            }
        }
        List<ContentVersion> payloadFiles = new List<ContentVersion>();
        List<Id> orderedProposalIds = new List<Id>();
        for (Proposal__c proposal : proposalsById.values()) {
            Map<String, Object> dataPayload = new Map<String, Object>();
           //dataPayload.put('ProposalId', proposal.Proposal_Id__c != null ? proposal.Proposal_Id__c : String.valueOf(proposal.Id));

            Proposal_Participant_Association__c sponsor = sponsorByProposal.get(proposal.Id);
            Contact sponsorContact = sponsor != null ? sponsor.Participant__r : null;
            Applicant_Proposal_Association__c applicant = applicantByProposal.get(proposal.Id);
            Applicant_Host_Association__c host = hostByProposal.get(proposal.Id);
            Decimal ringFenced = proposal.Total_Ring_Fenced_Approved_Amount__c != null ? proposal.Total_Ring_Fenced_Approved_Amount__c : 0;
            Decimal transferable = proposal.Total_Transfer_Approved_Amount__c != null ? proposal.Total_Transfer_Approved_Amount__c : 0;

            dataPayload.put('SpnsrName', sponsorContact != null ? sponsorContact.Name : '');
            dataPayload.put('SpnsrInstitution', sponsorContact != null && sponsorContact.Account != null ? sponsorContact.Account.Name : '');
            dataPayload.put('SpnsrInstAddrsLine', buildAddressLine(sponsorContact));
            // Salutation falls back to Title__c when empty
            String salutation = '';
            if (sponsorContact != null) {
                salutation = String.isNotBlank(sponsorContact.Salutation) ? sponsorContact.Salutation : (sponsorContact.Title__c != null ? sponsorContact.Title__c : '');
            }
            dataPayload.put('SpnsrSalutation', salutation);
            dataPayload.put('GrantRef', proposal.Proposal_Id__c != null ? proposal.Proposal_Id__c : '');
            dataPayload.put('CurrentDate', formatDate(System.today()));
            dataPayload.put('ConApplicant', applicant != null && applicant.Contact__r != null ? applicant.Contact__r.Name : '');
            dataPayload.put('GrantTitle', proposal.Project_Title__c != null ? proposal.Project_Title__c : '');
            dataPayload.put('HostInstitution', host != null && host.Host__r != null ? host.Host__r.Name : '');
            dataPayload.put('GrantAwardAmnt', formatAmount(proposal.Total_Approved_Amount__c));
            dataPayload.put('GrantStartDate', formatDate(proposal.Grant_Start_Date_Formula__c));

            // Repeating table rows ({{#TableA}}...{{/TableA}}, {{#TableB}}...{{/TableB}})
            dataPayload.put('TableA', ringFencedRows.containsKey(proposal.Id) ? ringFencedRows.get(proposal.Id) : new List<Map<String, Object>>());
            dataPayload.put('TableB', transferableRows.containsKey(proposal.Id) ? transferableRows.get(proposal.Id) : new List<Map<String, Object>>());
            dataPayload.put('TotalApplyforRingFence', formatAmount(ringFenced));
            dataPayload.put('TotalApplyForTransferable', formatAmount(transferable));
            dataPayload.put('TotalApply', formatAmount(ringFenced + transferable));
            ContentVersion payloadFile = new ContentVersion();
            payloadFile.Title ='Proposal_Payload_' + proposal.Id;
            payloadFile.PathOnClient = 'payload.json';
            payloadFile.VersionData = Blob.valueOf(JSON.serialize(dataPayload));
            payloadFile.IsMajorVersion = true;
            payloadFiles.add(payloadFile);
            orderedProposalIds.add(proposal.Id);
        }
        if (payloadFiles.isEmpty()) {
            return;
        }
        insert payloadFiles;
        Map<Id, Id> payloadDocumentIdsByVersionId = new Map<Id, Id>();
        for (ContentVersion cv : [ SELECT Id, ContentDocumentId FROM ContentVersion WHERE Id IN :payloadFiles]) {
            payloadDocumentIdsByVersionId.put(cv.Id,cv.ContentDocumentId);
        }
        List<DocumentGenerationProcess> processes = new List<DocumentGenerationProcess>();
        for (Integer i = 0; i < payloadFiles.size(); i++) {
            Proposal__c proposal = proposalsById.get(orderedProposalIds[i]);
            Map<String, Object> requestData = new Map<String, Object>();
            requestData.put('title','Award Letter - ' + proposal.Name);
            requestData.put('keepIntermediate', false);
            requestData.put('downloadFileFormat', 'pdf');
            DocumentGenerationProcess dgp = new DocumentGenerationProcess();
            dgp.Type = 'GenerateAndConvert';
            dgp.DocumentTemplateId = templates[0].Id;
            dgp.ReferenceObject = proposal.Id;
            dgp.DocGenAdditionalInput = proposal.Id;
            dgp.DocGenAdditionalInputType = 'ContextService';
            dgp.DocumentInputType = 'DocumentTemplate';
            dgp.Status = 'InProgress';
            dgp.RequestText = JSON.serialize(requestData);
            dgp.TokenDataContentDocumentId = payloadDocumentIdsByVersionId.get(payloadFiles[i].Id);
            dgp.DocGenApiVersionType = 'Advanced';
            processes.add(dgp);
        }
        if (!processes.isEmpty()) {
            insert processes;
			List<Id> dgpIds = new List<Id>();
            for (DocumentGenerationProcess p : processes) {
                dgpIds.add(p.Id);
            }
            AsyncOptions opts = new AsyncOptions();
            opts.MinimumQueueableDelayInMinutes = 1;
            System.enqueueJob(new ProposalPayloadCleanupJob(dgpIds, 1), opts);            
          }
    }

    private static String formatAmount(Decimal amount) {
        return (amount != null ? amount : 0).setScale(2).format();
    }

    private static String formatDate(Date d) {
        return d == null ? '' : Datetime.newInstance(d, Time.newInstance(0, 0, 0, 0)).format('dd MMMM yyyy');
    }

    private static String buildAddressLine(Contact c) {
        if (c == null) {
            return '';
        }
        List<String> parts = new List<String>();
        for (String part : new List<String>{ c.MailingStreet, c.MailingCity, c.MailingState, c.MailingPostalCode, c.MailingCountry }) {
            if (String.isNotBlank(part)) {
                parts.add(part.replaceAll('[\r\n]+', ', '));
            }
        }
        return String.join(parts, ', ');
    }
}