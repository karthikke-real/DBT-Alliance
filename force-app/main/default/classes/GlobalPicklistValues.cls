@RestResource(urlMapping='/getGlobalPicklistValues')
global without sharing class GlobalPicklistValues {

    @HttpGet
    global static ResponseWrapper getPicklistValues() {

        ResponseWrapper response = new ResponseWrapper();

        // Nationality
        Schema.DescribeFieldResult nationalityFieldResult = Contact.Nationality__c.getDescribe();
        response.nationalityValues = getSafePicklistValues(nationalityFieldResult);

        // Institution Categories
        Schema.DescribeFieldResult institutionCategoriesFieldResult = Account.Institution_Categories__c.getDescribe();
        response.institutionalCategoriesValues = getSafePicklistValues(institutionCategoriesFieldResult);

        // Title
        Schema.DescribeFieldResult titleFieldResult = Contact.Title__c.getDescribe();
        response.titleFieldResultValues = getSafePicklistValues(titleFieldResult);

        // Gender
        Schema.DescribeFieldResult genderFieldResult = Contact.Gender__c.getDescribe();
        response.genderFieldResultValues = getSafePicklistValues(genderFieldResult);

        // WOHI Collaboration: Title
        Schema.DescribeFieldResult wohiCollaborationTitleFieldResult = WOHI_Collaboration__c.Title__c.getDescribe();
        response.wohiCollaborationTitleValues = getSafePicklistValues(wohiCollaborationTitleFieldResult);

        // Roles (Exclude Applicant)
        Schema.DescribeFieldResult rolesFieldResult = Proposal_Participant_Association__c.Roles__c.getDescribe();
        response.rolesValues = getSafePicklistValues(rolesFieldResult,
            new Set<String>{ 'Applicant' } // API Value
        );

        Schema.DescribeFieldResult jobTitleFieldResult = Staff_Budget__c.Job_Title__c.getDescribe();
        response.jobTitleFieldResultValues = getSafePicklistValues(jobTitleFieldResult);

        Schema.DescribeFieldResult yearFieldResult = Equipment__c.Year_Required__c.getDescribe();
        response.yearFieldResultResultValues = getSafePicklistValues(jobTitleFieldResult);

        // Country
        Schema.DescribeFieldResult countryFieldResult = Contact.Country__c.getDescribe();
        response.countryValues = getSafePicklistValues(countryFieldResult);

        // Decision on Previous Application
        Schema.DescribeFieldResult decisionOnPreviousApplicationFieldResult = Other_Grants__c.Decision_on_previous_application__c.getDescribe();
        response.decisionOnPreviousApplicationValues = getSafePicklistValues(decisionOnPreviousApplicationFieldResult);

        // Pursuing Degree
        Schema.DescribeFieldResult pursuingDegreeFieldResult = Education_Details__c.Specify_the_pursuing_degree__c.getDescribe();
        response.pursuingDegreeValues = getSafePicklistValues(pursuingDegreeFieldResult);

        // Budget Heads: the Budget_Heads global value set. Apex reads a global value set through a field bound to it, and
        // Expense__c.Budget_Head__c is bound to it, so the values here are the value set's (active ones, in its order).
        Schema.DescribeFieldResult budgetHeadFieldResult = Expense__c.Budget_Head__c.getDescribe();
        response.budgetHeadValues = getSafePicklistValues(budgetHeadFieldResult);

        // Expense: Payment Mode
        Schema.DescribeFieldResult expensePaymentModeFieldResult = Expense__c.Payment_Mode__c.getDescribe();
        response.expensePaymentModeValues = getSafePicklistValues(expensePaymentModeFieldResult);

        // Expense: Category
        Schema.DescribeFieldResult expenseCategoryFieldResult = Expense__c.Expense_Category__c.getDescribe();
        response.expenseCategoryValues = getSafePicklistValues(expenseCategoryFieldResult);

        // Expense: Transaction Type
        Schema.DescribeFieldResult expenseTransactionTypeFieldResult = Expense__c.Transaction_Type__c.getDescribe();
        response.expenseTransactionTypeValues = getSafePicklistValues(expenseTransactionTypeFieldResult);

        // Expense:  Paid by
        Schema.DescribeFieldResult expensePaidByFieldResult = Expense__c.Paid_By__c.getDescribe();
        response.expensePaidByValues = getSafePicklistValues(expensePaidByFieldResult);

        // Service Request: Request Type
        Schema.DescribeFieldResult requestTypeFieldResult = Service_Request__c.Request_Type__c.getDescribe();
        response.requestTypeValues = getSafePicklistValues(requestTypeFieldResult);

        // Service Request: From Budget Head
        Schema.DescribeFieldResult fromBudgetHeadFieldResult = Service_Request__c.FromBudgetHead__c.getDescribe();
        response.fromBudgetHeadValues = getSafePicklistValues(fromBudgetHeadFieldResult);

        // Patent: Status
        Schema.DescribeFieldResult patentStatusFieldResult = Patents__c.Status__c.getDescribe();
        response.patentStatusValues = getSafePicklistValues(patentStatusFieldResult);

        // HostAccounts
        Map<String, String> accountMap = new Map<String, String>();
        for (Account acc : [SELECT Id, Name FROM Account WHERE Organization_Status__c = 'Listed' ORDER BY Name]) {
            accountMap.put(acc.Id, acc.Name);
        }
        response.accounts = accountMap;

        //OrganiZation Accounts
        Map<String, String> organizationMap = new Map<String, String>();
        for (Account acc1 : [SELECT Id, Name FROM Account  ORDER BY Name]) {
            organizationMap.put(acc1.Id, acc1.Name);
        }
        response.organizations = organizationMap;


        return response;
    }

    // Default method (No exclusions)
    private static FieldResult getSafePicklistValues(
        Schema.DescribeFieldResult fieldDescribe
    ) {
        return getSafePicklistValues(fieldDescribe, new Set<String>());
    }

    // Overloaded method (Supports exclusions)
    private static FieldResult getSafePicklistValues(
        Schema.DescribeFieldResult fieldDescribe,
        Set<String> excludedValues
    ) {

        FieldResult result = new FieldResult();

        try {
            List<String> activeValues = new List<String>();

            for (Schema.PicklistEntry pickListVal : fieldDescribe.getPicklistValues()) {

                if (pickListVal.isActive()
                    && !excludedValues.contains(pickListVal.getValue())) {

                    // Use getLabel() if you want labels in the response
                    activeValues.add(pickListVal.getLabel());

                    // Or use getValue() if API values are required
                    // activeValues.add(pickListVal.getValue());
                }
            }

            result.status = 'Success';
            result.values = activeValues;

        } catch (Exception ex) {
            result.status = 'Error';
            result.errorMessage = 'Error fetching picklist values: ' + ex.getMessage();
        }

        return result;
    }

    global class ResponseWrapper {
        public FieldResult nationalityValues;
        public FieldResult institutionalCategoriesValues;
        public FieldResult titleFieldResultValues;
        public FieldResult genderFieldResultValues;
        public FieldResult wohiCollaborationTitleValues;
        public FieldResult jobTitleFieldResultValues;
        public FieldResult yearFieldResultResultValues;
        public FieldResult rolesValues;
        public FieldResult countryValues;
        public FieldResult decisionOnPreviousApplicationValues;
        public FieldResult pursuingDegreeValues;
        public FieldResult budgetHeadValues;
        public FieldResult expensePaymentModeValues;
        public FieldResult expenseCategoryValues;
        public FieldResult expenseTransactionTypeValues;
        public FieldResult expensePaidByValues;
        public FieldResult requestTypeValues;
        public FieldResult fromBudgetHeadValues;
        public Map<String, String> accounts;
        public Map<String, String> organizations;
        public FieldResult patentStatusValues;
    }

    global class FieldResult {
        public String status;
        public String errorMessage;
        public List<String> values;
    }
}









// @RestResource(urlMapping='/getGlobalPicklistValues')
// global without sharing class GlobalPicklistValues {
	
//     @HttpGet
//     global static ResponseWrapper getPicklistValues(){
        
//         ResponseWrapper response = new ResponseWrapper();
        
//         Contact.Nationality__c.getDescribe();
        
//         Schema.DescribeFieldResult nationalityFieldResult = Contact.Nationality__c.getDescribe();
//         response.nationalityValues = getSafePicklistValues(nationalityFieldResult);
        
//         Schema.DescribeFieldResult institutionCategoriesFieldResult = Account.Institution_Categories__c.getDescribe();
// 		response.institutionalCategoriesValues = getSafePicklistValues(institutionCategoriesFieldResult);

//         Schema.DescribeFieldResult titleFieldResult = Contact.Title__c.getDescribe();
//         response.titleFieldResultValues = getSafePicklistValues(titleFieldResult);

//         Schema.DescribeFieldResult rolesFieldResult = Proposal_Participant_Association__c.Roles__c.getDescribe();
//         response.rolesValues = getSafePicklistValues(rolesFieldResult);

//         Schema.DescribeFieldResult decisionOnPreviousApplicationFieldResult = Applicant_Proposal_Association__c.Decision_on_previous_application__c.getDescribe();
//         response.decisionOnPreviousApplicationValues = getSafePicklistValues(decisionOnPreviousApplicationFieldResult);


//         Map<String, String> accountMap = new Map<String, String>();
//         for (Account acc : [ SELECT Id, Name FROM Account Where Organization_Status__c='Listed'
//                              ORDER BY Name]) {
//             accountMap.put(acc.Id, acc.Name);
//         }
//         response.accounts = accountMap;

//         return response;
//     }
    
    
//     private static FieldResult getSafePicklistValues(Schema.DescribeFieldResult fieldDescribe){
        
//         FieldResult result = new FieldResult();
        
//         try{    
//             List<String> activeValues = new List<String>();

//             List<Schema.PicklistEntry> nList = fieldDescribe.getPicklistValues();
//             for (Schema.PicklistEntry pickListVal : nList) {
//                 if (pickListVal.isActive()) {
//                     activeValues.add(pickListVal.getLabel()); // Use getValue() for API names
//                 }
//             }
            
//             result.status = 'Success';
//             result.values = activeValues;
            
//         }catch(Exception ex){
//             result.status = 'Error';
//             result.errorMessage = 'Error fetching picklist values: ' + ex.getMessage();
//         }
        
//         return result;
//     }
    
//     global class ResponseWrapper {
//         public FieldResult nationalityValues;
//         public FieldResult institutionalCategoriesValues;
//         public FieldResult titleFieldResultValues;
//         public FieldResult rolesValues;
//         public FieldResult decisionOnPreviousApplicationValues;
//         public Map<String, String> accounts;
//     }
    
//     global class FieldResult {
//         public String status;
//         public String errorMessage;
//         public List<String> values;
//     }   
// }