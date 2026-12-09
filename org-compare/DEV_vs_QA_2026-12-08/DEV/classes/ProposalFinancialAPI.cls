@RestResource(urlMapping='/v1/proposalfinancial/*')
global with sharing class ProposalFinancialAPI {
    @HttpGet
    global static void getProposalFinancialDetails() {
        RestResponse response = RestContext.response;
        try {
            // Get Proposal Id from query parameter
            String proposalIdParam = RestContext.request.params.get('proposalId');
            if (String.isBlank(proposalIdParam)) {sendResponse(400,false,'Proposal Id is required',null);
                return;
            }
            Id proposalId;
            System.debug('proposalId===>'+proposalId);
            try {
                proposalId = Id.valueOf(proposalIdParam);
                if (proposalId.getSObjectType() != Proposal__c.SObjectType) {
                    sendResponse(400, false, 'Invalid Proposal Id', null);
                    return;
                }
            } catch (Exception ex) {
                sendResponse(400,false,'Invalid Proposal Id',null);
                return;
            }
            // Fetch complete Proposal Financial Hierarchy
            List<Proposal__c> proposals = [
                SELECT Id,
                    (SELECT Id,Name__c,Year_Number__c, Active_Status__c, Yearly_Installment_Start_Date__c,Spent_Amount_Host__c,Unspent_Amount_Host__c,Status__c,Reason__c,Interest_Amount__c,Yearly_Installment_End_Date__c,
                            // Quarters under Yearly Installment
                            (SELECT Id,Financial_Year__c,Quarter_Number__c,FY_Quarter__c,Status__c,Spent_Amount_Host__c,Unspent_Amount_Host__c,Interest_Amount__c,Period_Start_Date__c,Yearly_Installment__c,Period_End_Date__c,In_Grant_Period__c,Approved_Amount__c,Scheduled_Release_Amount__c,Amount_Released__c,Amount_In_Process__c,Spent_Amount__c,Financial_Status__c,Unspent_Amount__c,Report_Status__c,Finance_Comments__c,Report_Stage__c,Report_Decision_Date__c,Report_Submitted_On__c,Report_Decision_By__c,Report_Status_Host__c,Report_Stage_Host__c,Report_Submitted_On_Host__c,Spent_Staff__c, Spent_Miscellaneous__c, Spent_Equipment__c, Spent_Flexible_Funding__c, Spent_Access_Charges__c, Spent_WOHI_Allowance__c, Spent_Animal_Purchase_Cost__c, Spent_Host_Institution_Salary__c, Spent_Animal_Experimental_Cost__c, Spent_IA_Salary__c, Spent_Animal_Maintenance_Cost__c, Spent_Training__c, Spent_Animal_Associated_Cost__c, Spent_Materials_and_Consumables__c, Spent_Travel_to_Meeting__c, Spent_Training_Host__c, Spent_WOHI_Allowance_Host__c, Spent_Staff_Host__c, Spent_Miscellaneous_Host__c, Spent_Host_Institution_Salary_Host__c, Spent_Equipment_Host__c, Spent_Animal_Exp_Procedure_Cost_Host__c, Spent_Access_Charges_Host__c, Spent_Animal_Associated_Cost_Host__c, Spent_Animal_Maintenance_Cost_Host__c, Spent_Animal_Purchase_Cost_Host__c, Spent_Flexible_Funding_Host__c, Spent_IA_Salary_Host__c,Spent_Travel_to_Meeting_Host__c, Spent_WOHI_Period_Salary_Host__c,Spent_Materials_and_Consumables_Host__c, // Expenses under Quarter
                                    (SELECT Id,Expense_Category__c,Name,Bank_Account_Instrument_Details__c, Quarter__c,Proposal__c,Source_of_Interest__c,Interest_Amount__c,Document_Uploaded__c,Amount_INR__c,Payment_Mode__c,Description__c,Budget_Head__c,Vendor_Name__c,GST_Tax__c,Quarterly_Master__c,Yearly_Installment__c,Transaction_Type__c,Commitment_Status__c,Commitment_Description__c,Commitment_Date__c,Commitment_Amount__c,LTC__c,Leave_Encashment__c,Employer_Contribution_NPS_PF__c,Other_Irregular_Benefits__c,Rent_Free_Accommodation_Value__c,Invoice_Number__c,Invoice_Date__c,Paid_By__c,Voucher_Number__c,Expense_Date__c,Invoice_Link__c FROM Expenses__r),
                                    // Payments under Quarter
                                    (SELECT Id,Name,Amount__c,Payment_Date__c,UTR_Number__c,Quarter__c,Yearly_Installment__c,Status__c,Payment_Mode__c FROM Payments__r)
                                FROM Quarters__r
                            ),
                            // Payments directly under Installment
                            (SELECT Id,Name,Amount__c,Payment_Date__c,UTR_Number__c,Quarter__c,Yearly_Installment__c,Status__c,Payment_Mode__c FROM Payments__r),
                            // Expenses directly under Installment
                            (SELECT Id,Expense_Category__c,Name,Bank_Account_Instrument_Details__c, Quarter__c,Proposal__c,Source_of_Interest__c,Interest_Amount__c,Document_Uploaded__c,Amount_INR__c,Payment_Mode__c,Description__c,Budget_Head__c,Vendor_Name__c,GST_Tax__c,Quarterly_Master__c,Yearly_Installment__c,Transaction_Type__c,Commitment_Status__c,Commitment_Description__c,Commitment_Date__c,Commitment_Amount__c,LTC__c,Leave_Encashment__c,Employer_Contribution_NPS_PF__c,Other_Irregular_Benefits__c,Rent_Free_Accommodation_Value__c,Invoice_Number__c,Invoice_Date__c,Paid_By__c,Voucher_Number__c,Expense_Date__c,Invoice_Link__c FROM Expense__r)
                        FROM Yearly_Installments__r
                    )
                FROM Proposal__c
                WHERE Id = :proposalId
                WITH USER_MODE
                LIMIT 1
            ];
            if (proposals.isEmpty()) {
                sendResponse(404,false,'Proposal not found',null);
                return;
            }
            sendResponse(200,true,'Proposal financial details retrieved successfully',proposals[0]);
        } catch (Exception ex) {
            // Log actual exception in production
            sendResponse(500,false,'Unable to retrieve Proposal financial details',null);
        }
    }
    // Common Response Method
    private static void sendResponse( Integer statusCode, Boolean success, String message, Object data) {
        RestResponse response = RestContext.response;
        response.statusCode = statusCode;
        response.addHeader('Content-Type','application/json');
        Map<String, Object> responseBody = new Map<String, Object>();
        responseBody.put('success', success);
        responseBody.put('message', message);
        responseBody.put('data', data);
        response.responseBody = Blob.valueOf(JSON.serialize(responseBody));
    }
}