/*
 * GsrExpenseCaptureAPI
 * -----------------------------------------------------------------------
 * REST API behind the "Expense Capture" screen: creates Expense__c rows (tagged with the chosen Quarter)
 * from one of three guided forms, with the link of the supporting document.
 *
 * POST /services/apexrest/GsrExpenseCapture/
 *   Body: ONE expense object, or an ARRAY of them (up to 20) to save several in one call:
 *     { "formType": "INTEREST" | "SALARY" | "EXPENSE", ... }
 *     [ { "formType": "INTEREST", ... }, { "formType": "SALARY", ... }, ... ]
 *   An array is all-or-nothing: if any item fails, none is saved and the message names the item.
 *
 *   Each expense:
 *     "formType":   "INTEREST" | "SALARY" | "EXPENSE",
 *     "proposalId": "<Proposal__c Id>",
 *     "quarterId":  "<Quarter__c Id>",          // from GsrHostReportAPI
 *     ... the form's fields (see Request below) ...,
 *     "document": { "link": "https://..." }     // optional: file already uploaded to SES by the UI
 *
 *   INTEREST -> Budget_Head__c = 'Interest', always under the proposal's current Active quarter
 *               (quarterId is optional; if sent it must be that quarter)
 *               budgetHead (optional, must be 'Interest' if sent),
 *               sourceOfInterest, interestAmount, bankAccountInstrumentDetails
 *   SALARY   -> Budget_Head__c = 'Host Institution Salary'
 *               budgetHead (optional, must be 'Host Institution Salary' if sent),
 *               amountInr, gstTax, paymentMode, paidBy, rentFreeAccommodation, employerNpsPf,
 *               ltc, leaveEncashment, otherIrregularBenefits, iaCap
 *   EXPENSE  -> any other budget head (sent as budgetHead)
 *               expenseDate, budgetHead, expenseCategory, invoiceNumber, amountInr, paymentMode,
 *               commitmentStatus, transactionType (+ optional vendorName, voucherNumber, invoiceDate, description)
 *
 * Type__c is always set to 'Host' (these forms are used by the Host Finance team).
 * The Quarter is checked by ExpenseQuarterValidator (same Proposal, Active, in grant period) through the
 * Expense__c trigger, so the same rules apply as for GsrQuarterAPI. The document link is stored in
 * Expense__c.Invoice_Link__c and Document_Uploaded__c is set (left false when no link is sent).
 * Everything is rolled back if any step fails.
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/GsrExpenseCapture/*')
global without sharing class GsrExpenseCaptureAPI {

    private static final String FORM_INTEREST = 'INTEREST';
    private static final String FORM_SALARY   = 'SALARY';
    private static final String FORM_EXPENSE  = 'EXPENSE';

    private static final String HEAD_INTEREST = 'Interest';
    private static final String HEAD_SALARY   = 'Host Institution Salary';

    private static final String TYPE_HOST = 'Host';

    private static final Integer MAX_BATCH = 20;

    // A problem with the request itself (missing field, wrong value): answered as HTTP 400.
    private class RequestException extends Exception {}

    @HttpPost
    global static SaveResponse saveExpense() {
        SaveResponse response = new SaveResponse();
        Savepoint sp = Database.setSavepoint();
        try {
            String body = RestContext.request.requestBody == null ? '' : RestContext.request.requestBody.toString().trim();
            if (String.isBlank(body)) {
                return fail(response, 400, 'Request body is required.');
            }
            Boolean isBatch = body.startsWith('[');
            List<Request> requests = isBatch
                ? (List<Request>) JSON.deserialize(body, List<Request>.class)
                : new List<Request>{ (Request) JSON.deserialize(body, Request.class) };

            if (requests.isEmpty()) {
                return fail(response, 400, 'The request contains no expenses.');
            }
            if (requests.size() > MAX_BATCH) {
                return fail(response, 400, 'A request can contain at most ' + MAX_BATCH + ' expenses.');
            }

            // Validate and build every expense first; nothing is inserted until all of them are valid.
            List<Expense__c> expenses = new List<Expense__c>();
            for (Integer i = 0; i < requests.size(); i++) {
                try {
                    expenses.add(build(requests[i]));
                } catch (RequestException e) {
                    Database.rollback(sp);
                    return fail(response, 400, isBatch ? 'Item ' + (i + 1) + ': ' + e.getMessage() : e.getMessage());
                }
            }

            try {
                insert expenses;
            } catch (DmlException e) {
                Database.rollback(sp);
                Integer index = e.getDmlIndex(0);
                String message = e.getDmlMessage(0);
                return fail(response, 400, isBatch ? 'Item ' + (index + 1) + ': ' + message : message);
            }

            response.success = true;
            response.results = new List<ItemResult>();
            for (Integer i = 0; i < expenses.size(); i++) {
                ItemResult item = new ItemResult();
                item.index = i;
                item.formType = requests[i].formType.trim().toUpperCase();
                item.expenseId = expenses[i].Id;
                item.quarterId = expenses[i].Quarter__c;
                item.documentLink = expenses[i].Invoice_Link__c;
                response.results.add(item);
            }
            response.createdCount = expenses.size();
            response.message = isBatch ? expenses.size() + ' expenses created.' : 'Expense created.';
            // A single expense keeps the flat fields.
            if (!isBatch) {
                response.expenseId = expenses[0].Id;
                response.quarterId = expenses[0].Quarter__c;
                response.documentLink = expenses[0].Invoice_Link__c;
            }
        } catch (Exception e) {
            Database.rollback(sp);
            return fail(response, 500, e.getMessage());
        }
        return response;
    }

    // Validates one request and returns the Expense__c to insert. Throws RequestException for a bad request.
    private static Expense__c build(Request req) {
        if (req == null) {
            throw new RequestException('Expense is empty.');
        }
        String formType = req.formType == null ? '' : req.formType.trim().toUpperCase();
        if (formType != FORM_INTEREST && formType != FORM_SALARY && formType != FORM_EXPENSE) {
            throw new RequestException('formType must be INTEREST, SALARY or EXPENSE.');
        }
        if (String.isBlank(req.proposalId)) {
            throw new RequestException('proposalId is required.');
        }
        // INTEREST always goes to the current Active quarter, so only the other forms need a quarterId.
        if (formType != FORM_INTEREST && String.isBlank(req.quarterId)) {
            throw new RequestException('quarterId is required.');
        }

        // Required fields of the chosen form (the asterisked fields on the screen).
        List<String> missing = new List<String>();
        Expense__c expense = new Expense__c();

        if (formType == FORM_INTEREST) {
            // budgetHead may be sent for clarity, but the Interest form is always Interest.
            if (!String.isBlank(req.budgetHead) && req.budgetHead != HEAD_INTEREST) {
                throw new RequestException('budgetHead must be ' + HEAD_INTEREST + ' for the INTEREST form.');
            }
            expense.Budget_Head__c = HEAD_INTEREST;
            // Interest is only added under the proposal's current Active quarter.
            List<Quarter__c> activeQuarters = [
                SELECT Id FROM Quarter__c
                WHERE Proposal__c = :req.proposalId AND Status__c = 'Active' AND In_Grant_Period__c = true
                ORDER BY Yearly_Installment__r.Year_Number__c ASC, Quarter_Number__c ASC
                LIMIT 1
            ];
            if (activeQuarters.isEmpty()) {
                throw new RequestException('This proposal has no current Active quarter, so interest cannot be added.');
            }
            if (!String.isBlank(req.quarterId) && req.quarterId != activeQuarters[0].Id) {
                throw new RequestException('Interest can be added only under the current Active quarter.');
            }
            req.quarterId = activeQuarters[0].Id;
            require(missing, 'sourceOfInterest', req.sourceOfInterest);
            require(missing, 'interestAmount', req.interestAmount);
            require(missing, 'bankAccountInstrumentDetails', req.bankAccountInstrumentDetails);
            expense.Source_of_Interest__c = req.sourceOfInterest;
            expense.Interest_Amount__c = req.interestAmount;
            expense.Bank_Account_Instrument_Details__c = req.bankAccountInstrumentDetails;
        } else if (formType == FORM_SALARY) {
            // budgetHead may be sent for clarity, but the Salary form is always Host Institution Salary.
            if (!String.isBlank(req.budgetHead) && req.budgetHead != HEAD_SALARY) {
                throw new RequestException('budgetHead must be ' + HEAD_SALARY + ' for the SALARY form.');
            }
            expense.Budget_Head__c = HEAD_SALARY;
            require(missing, 'amountInr', req.amountInr);
            require(missing, 'gstTax', req.gstTax);
            require(missing, 'paymentMode', req.paymentMode);
            require(missing, 'paidBy', req.paidBy);
            require(missing, 'rentFreeAccommodation', req.rentFreeAccommodation);
            require(missing, 'employerNpsPf', req.employerNpsPf);
            require(missing, 'ltc', req.ltc);
            require(missing, 'leaveEncashment', req.leaveEncashment);
            require(missing, 'otherIrregularBenefits', req.otherIrregularBenefits);
            require(missing, 'iaCap', req.iaCap);
            expense.Amount_INR__c = req.amountInr;
            expense.GST_Tax__c = req.gstTax;
            expense.Payment_Mode__c = req.paymentMode;
            expense.Paid_By__c = req.paidBy;
            expense.Rent_Free_Accommodation_Value__c = req.rentFreeAccommodation;
            expense.Employer_Contribution_NPS_PF__c = req.employerNpsPf;
            expense.LTC__c = req.ltc;
            expense.Leave_Encashment__c = req.leaveEncashment;
            expense.Other_Irregular_Benefits__c = req.otherIrregularBenefits;
            expense.IA_Cap__c = req.iaCap;
        } else {
            require(missing, 'expenseDate', req.expenseDate);
            require(missing, 'budgetHead', req.budgetHead);
            require(missing, 'expenseCategory', req.expenseCategory);
            require(missing, 'invoiceNumber', req.invoiceNumber);
            require(missing, 'amountInr', req.amountInr);
            require(missing, 'paymentMode', req.paymentMode);
            require(missing, 'commitmentStatus', req.commitmentStatus);
            require(missing, 'transactionType', req.transactionType);
            if (!String.isBlank(req.budgetHead) && !getBudgetHeads().contains(req.budgetHead)) {
                throw new RequestException('Unknown budgetHead: ' + req.budgetHead);
            }
            expense.Expense_Date__c = req.expenseDate;
            expense.Budget_Head__c = req.budgetHead;
            expense.Expense_Category__c = req.expenseCategory;
            expense.Vendor_Name__c = req.vendorName;
            expense.Voucher_Number__c = req.voucherNumber;
            expense.Invoice_Number__c = req.invoiceNumber;
            expense.Invoice_Date__c = req.invoiceDate;
            expense.Amount_INR__c = req.amountInr;
            expense.Payment_Mode__c = req.paymentMode;
            expense.Commitment_Status__c = req.commitmentStatus;
            expense.Transaction_Type__c = req.transactionType;
            expense.Description__c = req.description;
        }

        if (!missing.isEmpty()) {
            throw new RequestException('Required: ' + String.join(missing, ', '));
        }

        // The supporting document is optional. When the UI has uploaded it (SES) it sends the generated link,
        // which is stored on the Expense and marks Document_Uploaded__c.
        String documentLink = req.document == null || req.document.link == null ? null : req.document.link.trim();
        if (!String.isBlank(documentLink) && !documentLink.startsWith('https://')) {
            throw new RequestException('document.link must be an https:// link.');
        }
        Boolean hasDocument = !String.isBlank(documentLink);

        // Proposal and Quarter come from the request (Interest: resolved above), never from the form fields.
        expense.Proposal__c = req.proposalId;
        expense.Quarter__c = req.quarterId;
        expense.Type__c = TYPE_HOST;                 // captured by the Host Finance team
        expense.Invoice_Link__c = hasDocument ? documentLink : null;
        expense.Document_Uploaded__c = hasDocument;
        return expense;
    }

    private static Set<String> getBudgetHeads() {
        Set<String> heads = new Set<String>();
        for (Schema.PicklistEntry entry : Expense__c.Budget_Head__c.getDescribe().getPicklistValues()) {
            heads.add(entry.getValue());
        }
        return heads;
    }

    private static void require(List<String> missing, String name, Object value) {
        if (value == null || (value instanceof String && String.isBlank((String) value))) {
            missing.add(name);
        }
    }

    private static SaveResponse fail(SaveResponse response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    global class Request {
        global String formType;
        global String proposalId;
        global String quarterId;
        // EXPENSE form
        global Date expenseDate;
        global String budgetHead;
        global String expenseCategory;
        global String vendorName;
        global String voucherNumber;
        global String invoiceNumber;
        global Date invoiceDate;
        global String commitmentStatus;
        global String transactionType;
        global String description;
        // shared by SALARY and EXPENSE
        global Decimal amountInr;
        global String paymentMode;
        // SALARY form
        global Decimal gstTax;
        global String paidBy;
        global Decimal rentFreeAccommodation;
        global Decimal employerNpsPf;
        global Decimal ltc;
        global Decimal leaveEncashment;
        global Decimal otherIrregularBenefits;
        global Decimal iaCap;
        // INTEREST form
        global String sourceOfInterest;
        global Decimal interestAmount;
        global String bankAccountInstrumentDetails;
        // optional on every form
        global DocumentInfo document;
    }

    global class DocumentInfo {
        global String link;   // link of the file already uploaded to SES; stored in Expense__c.Invoice_Link__c
    }

    global class SaveResponse {
        global Boolean success;
        global String message;
        // single-expense calls (kept for existing callers)
        global Id expenseId;
        global Id quarterId;
        global String documentLink;
        // every call
        global Integer createdCount;
        global List<ItemResult> results;
    }

    global class ItemResult {
        global Integer index;        // position in the request, starting at 0
        global String formType;
        global Id expenseId;
        global Id quarterId;
        global String documentLink;
    }
}