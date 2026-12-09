/*
 * CreateTransferFundAPI
 * -----------------------------------------------------------------------
 * REST API in front of the standard sObject create for Transfer_Funds__c. The caller sends the
 * Proposal Id; the API finds the proposal's current active Yearly_Installments__c
 * (Active_Status__c = true) and tags it on the new Transfer_Funds__c before inserting.
 *
 * POST /services/apexrest/CreateTransferFund/
 * Body: {
 *   "proposalId": "<Proposal__c Id>",
 *   "From_Budget_Head__c": "Staff",
 *   "To_Budget_Head__c": "Materials and Consumables",
 *   "Amount_INR__c": 50000,
 *   "Justification__c": "Transfer required due to increased travel expenses."
 * }
 * (A Yearly_Installment__c sent in the body is ignored - the active one is always used.)
 *
 * Active Yearly Installment: none -> 400. More than one -> the latest Yearly_Installment_Start_Date__c.
 * Validation: proposalId, both budget heads (valid picklist values, different from each other),
 * Amount_INR__c > 0 and Justification__c are required.
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/CreateTransferFund/*')
global without sharing class CreateTransferFundAPI {

    @HttpPost
    global static TransferFundResponse createTransferFund() {
        TransferFundResponse response = new TransferFundResponse();
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
                RestContext.request.requestBody.toString()
            );

            String proposalId = asString(body.get('proposalId'));
            String fromHead = asString(body.get('From_Budget_Head__c'));
            String toHead = asString(body.get('To_Budget_Head__c'));
            String justification = asString(body.get('Justification__c'));

            if (String.isBlank(proposalId)) {
                return fail(response, 400, 'proposalId is required.');
            }
            Id proposalRecordId;
            try {
                proposalRecordId = (Id) proposalId;
            } catch (Exception e) {
                return fail(response, 400, 'proposalId is not a valid Id.');
            }
            if (proposalRecordId.getSobjectType() != Proposal__c.SObjectType) {
                return fail(response, 400, 'proposalId is not a Proposal__c Id.');
            }
            if (String.isBlank(fromHead) || String.isBlank(toHead)) {
                return fail(response, 400, 'From_Budget_Head__c and To_Budget_Head__c are required.');
            }
            if (fromHead == toHead) {
                return fail(response, 400, 'From_Budget_Head__c and To_Budget_Head__c must be different.');
            }
            if (!picklistValues(Transfer_Funds__c.From_Budget_Head__c.getDescribe()).contains(fromHead)) {
                return fail(response, 400, 'Invalid From_Budget_Head__c: ' + fromHead);
            }
            if (!picklistValues(Transfer_Funds__c.To_Budget_Head__c.getDescribe()).contains(toHead)) {
                return fail(response, 400, 'Invalid To_Budget_Head__c: ' + toHead);
            }
            Decimal amount = asDecimal(body.get('Amount_INR__c'));
            if (amount == null || amount <= 0) {
                return fail(response, 400, 'Amount_INR__c must be a number greater than zero.');
            }
            if (String.isBlank(justification)) {
                return fail(response, 400, 'Justification__c is required.');
            }

            // the proposal's current active year (latest start date if several)
            List<Yearly_Installments__c> activeYears = [
                SELECT Id, Name, Year_Number__c
                FROM Yearly_Installments__c
                WHERE Proposal__c = :proposalRecordId AND Active_Status__c = true
                ORDER BY Yearly_Installment_Start_Date__c DESC NULLS LAST, Year_Number__c DESC NULLS LAST
                LIMIT 1
            ];
            if (activeYears.isEmpty()) {
                return fail(response, 400, 'No active yearly installment found for this proposal.');
            }

            Transfer_Funds__c transfer = new Transfer_Funds__c(
                Yearly_Installment__c = activeYears[0].Id,
                From_Budget_Head__c = fromHead,
                To_Budget_Head__c = toHead,
                Amount_INR__c = amount,
                Justification__c = justification
            );
            insert transfer;

            response.success = true;
            response.statusCode = 201;
            response.message = 'Transfer fund created.';
            response.transferFundId = transfer.Id;
            response.yearlyInstallmentId = activeYears[0].Id;
            RestContext.response.statusCode = 201;
        } catch (JSONException e) {
            return fail(response, 400, 'Invalid JSON body: ' + e.getMessage());
        } catch (DmlException e) {
            return fail(response, 400, e.getDmlMessage(0));
        } catch (Exception e) {
            return fail(response, 500, e.getMessage());
        }
        return response;
    }

    private static Set<String> picklistValues(Schema.DescribeFieldResult describe) {
        Set<String> values = new Set<String>();
        for (Schema.PicklistEntry entry : describe.getPicklistValues()) {
            values.add(entry.getValue());
        }
        return values;
    }

    private static String asString(Object value) {
        return value == null ? null : String.valueOf(value).trim();
    }

    private static Decimal asDecimal(Object value) {
        if (value == null) {
            return null;
        }
        try {
            return Decimal.valueOf(String.valueOf(value));
        } catch (Exception e) {
            return null;
        }
    }

    private static TransferFundResponse fail(TransferFundResponse response, Integer statusCode, String message) {
        response.success = false;
        response.statusCode = statusCode;
        response.message = message;
        RestContext.response.statusCode = statusCode;
        return response;
    }

    global class TransferFundResponse {
        global Boolean success;
        global Integer statusCode;
        global String message;
        global Id transferFundId;
        global Id yearlyInstallmentId;
    }
}