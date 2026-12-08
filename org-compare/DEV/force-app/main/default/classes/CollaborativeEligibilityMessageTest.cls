@IsTest
private class CollaborativeEligibilityMessageTest {
    private static Eligibility_Question__c question(String kind, String message) {
        Yearly_Schemes__c year = new Yearly_Schemes__c(Deactivation_Reason__c='Isolated eligibility message test');
        insert year;
        Eligibility_Question__c row = new Eligibility_Question__c(
            Yearly_Scheme__c=year.Id, Question_Text__c='Configured requirement',
            Applies_To_Role__c='All PIs', Data_Type__c=kind, Eligibility_Error_Message__c=message
        );
        if (kind == 'Number') { row.Minimum_Value__c=5; row.Maximum_Value__c=10; }
        if (kind == 'Date') { row.Reference_Date__c=Date.newInstance(2028,1,31); row.Offset_Months__c=1; }
        if (kind == 'Picklist') { row.Picklist_Values__c='PhD\nMD\nOther'; row.Allowed_Values__c='PhD\nMD'; }
        insert row;
        return row;
    }
    private static List<Eligibility_Response__c> evaluate(Eligibility_Question__c row, String value, String role) {
        CollaborativeEligibilityValidator.Answer answer = new CollaborativeEligibilityValidator.Answer();
        answer.eligibilityQuestionId=String.valueOf(row.Id); answer.answer=value;
        return CollaborativeEligibilityValidator.evaluateForRole(row.Yearly_Scheme__c, new List<CollaborativeEligibilityValidator.Answer>{answer}, role);
    }
    private static void rejected(Eligibility_Question__c row, String value, String role, String expected) {
        try { evaluate(row,value,role); System.assert(false,'An ineligible answer must fail.'); }
        catch (CollaborativeEligibilityValidator.EligibilityException error) { System.assertEquals(expected,error.getMessage()); }
    }
    @IsTest static void numberLimitsAreDynamicForBothRoles() {
        Eligibility_Question__c row=question('Number','Experience must be between {{minimum}} and {{maximum}} years.');
        String expected='Experience must be between 5 and 10 years.';
        rejected(row,'4','Team Lead PI',expected);
        rejected(row,'11','Team PI',expected);
        System.assertEquals(1,evaluate(row,'5','Team PI').size());
        update new Eligibility_Question__c(Id=row.Id,Minimum_Value__c=6);
        rejected(row,'5','Team Lead PI','Experience must be between 6 and 10 years.');
    }
    @IsTest static void dateUsesCalendarMonthsAndUpdatedConfiguration() {
        Eligibility_Question__c row=question('Date','Employment must end after {{date}} ({{referenceDate}} plus {{offsetMonths}} months).');
        rejected(row,'2028-02-29','Team PI','Employment must end after 29/02/2028 (31/01/2028 plus 1 months).');
        System.assertEquals(1,evaluate(row,'2028-03-01','Team Lead PI').size());
        update new Eligibility_Question__c(Id=row.Id,Offset_Months__c=13);
        rejected(row,'2028-03-01','Team Lead PI','Employment must end after 28/02/2029 (31/01/2028 plus 13 months).');
    }
    @IsTest static void allowedChoicesAndBlankFallback() {
        Eligibility_Question__c row=question('Picklist','Required degree: {{allowedValues}}.');
        rejected(row,'Other','Team Lead PI','Required degree: PhD, MD.');
        update new Eligibility_Question__c(Id=row.Id,Eligibility_Error_Message__c=null);
        rejected(row,'Other','Team PI','Eligibility requirement not met: Configured requirement');
    }
    @IsTest static void standardFormatErrorsAndDateFallbackRemain() {
        Eligibility_Question__c row=question('Date','Custom date rule: {{date}}.');
        rejected(row,'not-a-date','Team PI','Eligibility requirement not met: Configured requirement');
        update new Eligibility_Question__c(Id=row.Id,Eligibility_Error_Message__c=null);
        rejected(row,'2028-02-29','Team Lead PI','Eligibility requirement not met: Configured requirement Date must be after 29/02/2028.');
    }
}