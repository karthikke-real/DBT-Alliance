// GsrYearlyQuarterAPI: years with their quarters, using the same quarter conditions as GsrQuarterAPI.
@IsTest
private class GsrYearlyQuarterAPITest {

    private static Proposal__c createProposal() {
        Proposal__c proposal = new Proposal__c(
            RecordTypeId = Proposal__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Early_Career_Fellowship_Basic_ECF').getRecordTypeId(),
            Project_Title__c = 'Yearly quarter API test');
        insert proposal;
        return proposal;
    }

    private static Yearly_Installments__c year(Id proposalId, Integer position) {
        return new Yearly_Installments__c(Proposal__c = proposalId, Year_Number__c = position,
            Yearly_Installment_Start_Date__c = Date.newInstance(2025 + position, 4, 1),
            Yearly_Installment_End_Date__c = Date.newInstance(2026 + position, 3, 31),
            Revised_Amount__c = 1000 * position, Carried_Forward_Amount__c = 10, Previous_Year_s_Interest_Amount__c = 5);
    }

    private static Quarter__c quarter(Yearly_Installments__c installment, Integer position, String status, String reportStatus) {
        return new Quarter__c(Yearly_Installment__c = installment.Id, Proposal__c = installment.Proposal__c,
            Quarter_Number__c = position, Status__c = status, Report_Status__c = reportStatus,
            Period_Start_Date__c = Date.newInstance(2026, 4, 1), Period_End_Date__c = Date.newInstance(2026, 6, 30));
    }

    private static GsrYearlyQuarterAPI.YearListResponse call(String proposalId) {
        RestRequest request = new RestRequest();
        if (proposalId != null) {
            request.params.put('proposalId', proposalId);
        }
        RestContext.request = request;
        RestContext.response = new RestResponse();
        return GsrYearlyQuarterAPI.getYearlyQuarters();
    }

    @IsTest static void onlyYearsWithMatchingQuartersAreReturnedInOrder() {
        Proposal__c proposal = createProposal();
        Yearly_Installments__c second = year(proposal.Id, 2);
        Yearly_Installments__c first = year(proposal.Id, 1);
        Yearly_Installments__c third = year(proposal.Id, 3);
        Yearly_Installments__c fourth = year(proposal.Id, 4);
        insert new List<Yearly_Installments__c>{ second, first, third, fourth };
        insert new List<Quarter__c>{
            quarter(first, 2, 'Active', null),
            quarter(first, 1, null, 'Approved'),
            quarter(first, 3, null, null),              // neither Active nor reported
            quarter(second, 1, null, 'Returned'),
            quarter(third, 1, null, null)               // year 3 has no matching quarter; year 4 has none at all
        };
        // the grant-period flag decides too, so read back what the org stored
        Integer matching = [
            SELECT COUNT() FROM Quarter__c WHERE Proposal__c = :proposal.Id AND In_Grant_Period__c = true
            AND (Status__c = 'Active' OR Report_Status__c IN ('Submitted', 'Approved', 'Returned'))
        ];

        GsrYearlyQuarterAPI.YearListResponse result = call(proposal.Id);

        System.assertEquals(true, result.success, result.message);
        System.assertEquals(3, matching, 'The test quarters should be inside the grant period.');
        System.assertEquals(2, result.yearlyInstallments.size());
        GsrYearlyQuarterAPI.YearWrapper yearOne = result.yearlyInstallments[0];
        System.assertEquals(1, yearOne.yearNumber);
        System.assertEquals('YI- 2026-2027', yearOne.name);
        System.assertEquals(Date.newInstance(2026, 4, 1), yearOne.yearlyInstallmentStartDate);
        System.assertEquals(1000, yearOne.revisedAmount);
        System.assertEquals(10, yearOne.carriedForwardAmount);
        System.assertEquals(5, yearOne.previousYearInterestAmount);
        System.assertEquals(2, yearOne.quarters.size());
        System.assertEquals('Approved', yearOne.quarters[0].reportStatus);
        System.assertEquals(false, yearOne.quarters[0].canEdit);
        System.assertEquals(true, yearOne.quarters[1].isCurrent);
        System.assertEquals(yearOne.quarters[1].id, result.defaultQuarterId);
        System.assertEquals(2, result.yearlyInstallments[1].yearNumber);
        System.assertEquals(1, result.yearlyInstallments[1].quarters.size());
    }

    @IsTest static void withoutAnActiveQuarterTheLastOneIsTheDefault() {
        Proposal__c proposal = createProposal();
        Yearly_Installments__c first = year(proposal.Id, 1);
        insert first;
        insert new List<Quarter__c>{ quarter(first, 1, null, 'Approved'), quarter(first, 2, null, 'Submitted') };

        GsrYearlyQuarterAPI.YearListResponse result = call(proposal.Id);

        System.assertEquals(result.yearlyInstallments[0].quarters[1].id, result.defaultQuarterId);
    }

    @IsTest static void emptyAndBadRequests() {
        GsrYearlyQuarterAPI.YearListResponse none = call(createProposal().Id);
        System.assertEquals(true, none.success);
        System.assertEquals(0, none.yearlyInstallments.size());
        System.assertEquals(null, none.defaultQuarterId);
        System.assertEquals('proposalId is required.', call(null).message);
        // an Id that matches nothing returns no years, as in GsrQuarterAPI
        System.assertEquals(0, call('not-an-id').yearlyInstallments.size());
    }
}