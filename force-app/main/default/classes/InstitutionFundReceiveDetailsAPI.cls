/**
 * @description REST API for the Institution "Fund Receive" detail page.
 *
 *              GET /services/apexrest/InstitutionFundReceiveDetailsAPI/?contactId=<Contact Id>
 *
 *              Contact.AccountId (Host) -> Applicant_Host_Association__c -> Proposal__c. Returns the summary cards as
 *              the totals over ALL proposals of the Host (from the Proposal totals), the Bank Details tab
 *              (Bank_Details__c of the Host Account) and the Documents tab (Account_Document__c of the Host Account).
 */
@RestResource(urlMapping='/InstitutionFundReceiveDetailsAPI/*')
global without sharing class InstitutionFundReceiveDetailsAPI {

    @HttpGet
    global static ResponseWrapper getFundReceiveDetails() {
        ResponseWrapper response = new ResponseWrapper();
        try {
            RestRequest req = RestContext.request;
            String contactId = req.params.get('contactId');

            if (String.isBlank(contactId)) {
                response.success = false;
                response.message = 'contactId is required.';
                return response;
            }

            Id conId;
            try {
                conId = (Id) contactId;
                if (conId.getSObjectType() != Contact.SObjectType) {
                    response.success = false;
                    response.message = 'Invalid contactId: not a Contact Id.';
                    return response;
                }
            } catch (Exception e) {
                response.success = false;
                response.message = 'Invalid contactId format.';
                return response;
            }

            // Step 1: Contact -> Account (Host)
            List<Contact> conList = [
                SELECT Id, AccountId
                FROM Contact
                WHERE Id = :conId
                LIMIT 1
            ];
            if (conList.isEmpty()) {
                response.success = false;
                response.message = 'Contact not found.';
                return response;
            }
            if (conList[0].AccountId == null) {
                response.success = false;
                response.message = 'Contact is not associated with an Account.';
                return response;
            }
            Id hostId = conList[0].AccountId;

            // Step 2: Host -> AHA -> Proposal (deduped by Proposal)
            Set<Id> proposalIds = new Set<Id>();
            // The response is host-wide, so one status: Active when any AHA row of the Host is Active,
            // else the status of the oldest AHA row.
            String hostActiveStatus;
            for (Applicant_Host_Association__c aha : [
                SELECT Proposal__c, Status__c
                FROM Applicant_Host_Association__c
                WHERE Host__c = :hostId
                AND Proposal__c != null
                ORDER BY CreatedDate ASC
            ]) {
                proposalIds.add(aha.Proposal__c);
                if (hostActiveStatus != 'Active') {
                    hostActiveStatus = (aha.Status__c == 'Active' || hostActiveStatus == null) ? aha.Status__c : hostActiveStatus;
                }
            }

            // Step 3: cards = totals over all of the Host's proposals.
            CardsInfo cards = new CardsInfo();
            cards.totalSanctioned = 0;
            cards.totalReceived   = 0;
            cards.totalSpent      = 0;
            cards.totalUnspent    = 0;
            cards.totalRemaining  = 0;
            cards.receivedPercent = 0;
            cards.proposalCount   = proposalIds.size();

            if (!proposalIds.isEmpty()) {
                for (Proposal__c p : [
                    SELECT Id, Total_Approved_Amount__c, Total_Released_Amount__c,
                           Total_Spent_Amount__c, Total_Remaining_Amount__c
                    FROM Proposal__c
                    WHERE Id IN :proposalIds
                ]) {
                    cards.totalSanctioned += nz(p.Total_Approved_Amount__c);
                    cards.totalReceived   += nz(p.Total_Released_Amount__c);
                    cards.totalSpent      += nz(p.Total_Spent_Amount__c);
                    cards.totalUnspent    += nz(p.Total_Remaining_Amount__c);
                }
                // Remaining = Sanctioned - Spent.
                cards.totalRemaining = cards.totalSanctioned - cards.totalSpent;
                if (cards.totalSanctioned != 0) {
                    cards.receivedPercent = (cards.totalReceived * 100 / cards.totalSanctioned).setScale(2, RoundingMode.HALF_UP);
                }
            }

            // Step 4: Bank Details tab - Bank_Details__c of the Host Account.
            List<BankDetailItem> bankDetails = new List<BankDetailItem>();
            for (Bank_Details__c b : [
                SELECT Id, Name, Bank_Name__c, Branch__c, Account_Number__c, IFSC_Code__c
                FROM Bank_Details__c
                WHERE Account__c = :hostId
                ORDER BY CreatedDate ASC
            ]) {
                BankDetailItem item = new BankDetailItem();
                item.bankDetailId  = b.Id;
                item.name          = b.Name;
                item.bankName      = b.Bank_Name__c;
                item.branch        = b.Branch__c;
                item.accountNumber = b.Account_Number__c;
                item.ifscCode      = b.IFSC_Code__c;
                bankDetails.add(item);
            }

            // Step 5: Documents tab - Account_Document__c of the Host Account.
            List<DocumentItem> documents = new List<DocumentItem>();
            for (Account_Document__c d : [
                SELECT Id, Name, Document_Name__c, Document_status__c, Document_Link__c
                FROM Account_Document__c
                WHERE Account__c = :hostId
                ORDER BY CreatedDate ASC
            ]) {
                DocumentItem doc = new DocumentItem();
                doc.documentId     = d.Id;
                doc.name           = d.Name;
                doc.documentName   = d.Document_Name__c;
                doc.documentStatus = d.Document_status__c;
                doc.documentLink   = d.Document_Link__c;
                documents.add(doc);
            }

            FundReceiveDetailData data = new FundReceiveDetailData();
            data.hostActiveStatus = hostActiveStatus;
            data.cards       = cards;
            data.bankDetails = bankDetails;
            data.documents   = documents;

            response.success = true;
            response.message = 'Fund receive details retrieved successfully.';
            response.data    = data;
            return response;

        } catch (Exception e) {
            response.success = false;
            response.message = 'Error: ' + e.getMessage();
            return response;
        }
    }

    private static Decimal nz(Decimal value) {
        return value == null ? 0 : value;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global FundReceiveDetailData data;
    }

    global class FundReceiveDetailData {
        global String hostActiveStatus;            // Applicant_Host_Association__c.Status__c: Active if any AHA row of the Host is Active
        global CardsInfo cards;
        global List<BankDetailItem> bankDetails;   // "Bank Details" tab
        global List<DocumentItem> documents;       // "Documents" tab
    }

    // Totals over all proposals of the Host.
    global class CardsInfo {
        global Decimal totalSanctioned;   // SUM Proposal.Total_Approved_Amount__c
        global Decimal totalReceived;     // SUM Proposal.Total_Released_Amount__c
        global Decimal receivedPercent;   // received / sanctioned * 100
        global Decimal totalSpent;        // SUM Proposal.Total_Spent_Amount__c
        global Decimal totalUnspent;      // SUM Proposal.Total_Remaining_Amount__c
        global Decimal totalRemaining;    // totalSanctioned - totalSpent
        global Integer proposalCount;
    }

    global class BankDetailItem {
        global String bankDetailId;
        global String name;            // Bank Details Name (auto number)
        global String bankName;
        global String branch;
        global String accountNumber;
        global String ifscCode;
    }

    // Account_Document__c of the Host Account.
    global class DocumentItem {
        global String documentId;
        global String name;             // Account Document Name (auto number)
        global String documentName;     // Document_Name__c
        global String documentStatus;   // Document_status__c
        global String documentLink;     // Document_Link__c
    }
}