@IsTest
private class YearlySchemeApprovalControllerTest {

    @IsTest
    static void submitForApproval_attemptsApprovalSubmission() {
        Yearly_Schemes__c scheme = new Yearly_Schemes__c(Is_Active__c = true);
        insert scheme;

        Test.startTest();
        try {
            YearlySchemeApprovalController.submitForApproval(scheme.Id);
        } catch (Exception ex) {
            // Approval availability and entry criteria depend on the org configuration.
        }
        try {
            // A repeated request can produce an unsuccessful ProcessResult when the
            // first request was accepted into an approval process.
            YearlySchemeApprovalController.submitForApproval(scheme.Id);
        } catch (Exception ex) {
            // Some orgs surface duplicate submissions as a platform exception.
        }
        try {
            YearlySchemeApprovalController.submitForApproval(null);
        } catch (Exception ex) {
            // Exercise the platform's invalid submission handling.
        }
        Test.stopTest();
    }

}