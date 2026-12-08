/*
 * CreateExpenseWithQuarterAPI
 * -----------------------------------------------------------------------
 * REST API: creates an Expense__c record from the supplied fields, tags the
 * Proposal on it, and tags the Quarterly_Master__c whose Quaterly_Month__c
 * (multi-select) contains the month of the expense's Expense_Date__c.
 *
 * Call: POST /services/apexrest/CreateExpenseWithQuarter/
 * Body: {
 *   "proposalId": "<Proposal__c Id>",
 *   "expense": {
 *     "Expense_Date__c": "2026-10-19",
 *     "Amount_INR__c": 1500,
 *     "Vendor_Name__c": "ABC Traders",
 *     "Invoice_Number__c": "INV-001"
 *     ... any other Expense__c fields, keyed by API name
 *   }
 * }
 * -----------------------------------------------------------------------
 */
// ON HOLD: replaced by GsrQuarterAPI (Quarter__c). Original code kept below, commented out.
global without sharing class CreateExpenseWithQuarterAPI {
}


// @RestResource(urlMapping='/CreateExpenseWithQuarter/*')
// global without sharing class CreateExpenseWithQuarterAPI {

//     // Expense__c field holding the Proposal Id.
//     private static final String PROPOSAL_FIELD = 'Proposal__c';

//     private static final List<String> MONTH_NAMES = new List<String>{
//         'January', 'February', 'March', 'April', 'May', 'June',
//         'July', 'August', 'September', 'October', 'November', 'December'
//     };

//     @HttpPost
//     global static CreateExpenseWithQuarterResponse createExpense() {
//         CreateExpenseWithQuarterResponse response = new CreateExpenseWithQuarterResponse();
//         Savepoint sp = Database.setSavepoint();

//         try {
//             Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
//                 RestContext.request.requestBody.toString()
//             );
//             String proposalId = (String) body.get('proposalId');
//             Map<String, Object> fields = body.get('expense') == null
//                 ? new Map<String, Object>()
//                 : (Map<String, Object>) body.get('expense');

//             if (String.isBlank(proposalId)) {
//                 return fail(response, 400, 'proposalId is required.');
//             }

//             Expense__c expense = new Expense__c();
//             Map<String, Schema.SObjectField> fieldMap = Schema.SObjectType.Expense__c.fields.getMap();
//             for (String apiName : fields.keySet()) {
//                 Schema.SObjectField field = fieldMap.get(apiName);
//                 if (field == null) {
//                     return fail(response, 400, 'Unknown Expense__c field: ' + apiName);
//                 }
//                 expense.put(apiName, coerce(field.getDescribe(), fields.get(apiName)));
//             }

//             // Proposal comes from proposalId, never from the expense fields.
//             expense.put(PROPOSAL_FIELD, proposalId);

//             if (expense.Expense_Date__c == null) {
//                 return fail(response, 400, 'expense.Expense_Date__c is required to find the Quarterly Master.');
//             }

//             String monthName = MONTH_NAMES[expense.Expense_Date__c.month() - 1];

//             // INCLUDES matches a single value inside the multi-select picklist.
//             List<Quarterly_Master__c> quarters = [
//                 SELECT Id, QuarterNumber__c
//                 FROM Quarterly_Master__c
//                 WHERE Quaterly_Month__c INCLUDES (:monthName)
//                 LIMIT 1
//             ];
//             if (quarters.isEmpty()) {
//                 return fail(response, 404, 'No Quarterly Master found for month ' + monthName + '.');
//             }

//             expense.Quarterly_Master__c = quarters[0].Id;
//             insert expense;

//             response.success = true;
//             response.message = 'Expense created and Quarterly Master tagged.';
//             response.expenseId = expense.Id;
//             response.quarterlyMasterId = quarters[0].Id;
//             response.quarterNumber = quarters[0].QuarterNumber__c;
//             response.month = monthName;
//         } catch (Exception e) {
//             Database.rollback(sp);
//             response.success = false;
//             response.message = e.getMessage();
//             RestContext.response.statusCode = 500;
//         }
//         return response;
//     }

//     private static CreateExpenseWithQuarterResponse fail(CreateExpenseWithQuarterResponse response, Integer status, String message) {
//         response.success = false;
//         response.message = message;
//         RestContext.response.statusCode = status;
//         return response;
//     }

//     // Converts a JSON value to the type the target field expects.
//     private static Object coerce(Schema.DescribeFieldResult describe, Object value) {
//         if (value == null) {
//             return null;
//         }
//         Schema.DisplayType type = describe.getType();
//         if (type == Schema.DisplayType.DATE) {
//             return Date.valueOf(String.valueOf(value));
//         }
//         if (type == Schema.DisplayType.DATETIME) {
//             return (Datetime) JSON.deserialize('"' + String.valueOf(value) + '"', Datetime.class);
//         }
//         if (type == Schema.DisplayType.CURRENCY || type == Schema.DisplayType.DOUBLE
//             || type == Schema.DisplayType.PERCENT || type == Schema.DisplayType.INTEGER) {
//             return Decimal.valueOf(String.valueOf(value));
//         }
//         if (type == Schema.DisplayType.BOOLEAN) {
//             return Boolean.valueOf(String.valueOf(value));
//         }
//         return String.valueOf(value);
//     }

//     global class CreateExpenseWithQuarterResponse {
//         global Boolean success;
//         global String message;
//         global Id expenseId;
//         global Id quarterlyMasterId;
//         global Decimal quarterNumber;
//         global String month;
//     }
// }