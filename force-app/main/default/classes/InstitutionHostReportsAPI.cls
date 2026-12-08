/**
 * @description REST API for the Institution "Reports" (Host GSR) page: summary cards + one row per Yearly Installment
 *              of the current Financial Year (1 Apr - 31 Mar).
 *
 *              Contact.AccountId (Host) -> Applicant_Host_Association__c -> Proposal__c -> Yearly_Installments__c.
 *              The Host report is captured once a year, so each Yearly Installment shows the one of its Quarters that
 *              carries a Host report status (Report_Status_Host__c); when none has, the row is Pending.
 *
 * GET /services/apexrest/InstitutionHostReportsAPI/?contactId=<Contact Id>
 */
@RestResource(urlMapping='/InstitutionHostReportsAPI/*')
global without sharing class InstitutionHostReportsAPI {

    private static final String STATUS_PENDING = 'Pending';

    @HttpGet
    global static ResponseWrapper getHostReports() {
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
            Map<Id, String> proposalToHostStatus = new Map<Id, String>();
            for (Applicant_Host_Association__c aha : [
                SELECT Proposal__c, Status__c
                FROM Applicant_Host_Association__c
                WHERE Host__c = :hostId
                AND Proposal__c != null
                ORDER BY CreatedDate ASC
            ]) {
                proposalIds.add(aha.Proposal__c);
                // First AHA row of the proposal wins.
                if (!proposalToHostStatus.containsKey(aha.Proposal__c)) {
                    proposalToHostStatus.put(aha.Proposal__c, aha.Status__c);
                }
            }

            Date fyStart = getFinancialYearStart(Date.today());
            Date fyEnd   = fyStart.addYears(1).addDays(-1);

            ReportCards cards = new ReportCards();
            cards.totalReports   = 0;
            cards.totalSubmitted = 0;
            cards.totalApproved  = 0;
            cards.totalPending   = 0;
            cards.totalReturned  = 0;
            List<ReportItem> reports = new List<ReportItem>();

            if (!proposalIds.isEmpty()) {
                // Step 3: Yearly Installments of the current Financial Year (overlapping 1 Apr - 31 Mar).
                List<Yearly_Installments__c> installments = [
                    SELECT Id, Name__c, Proposal__c, Proposal__r.Proposal_Id__c, Year_Number__c,
                           Yearly_Installment_Start_Date__c, Yearly_Installment_End_Date__c
                    FROM Yearly_Installments__c
                    WHERE Proposal__c IN :proposalIds
                    AND Yearly_Installment_Start_Date__c <= :fyEnd
                    AND Yearly_Installment_End_Date__c >= :fyStart
                    ORDER BY Proposal__r.Proposal_Id__c ASC, Year_Number__c ASC
                ];

                if (!installments.isEmpty()) {
                    // Step 4: coordinator contact per proposal (APA.Is_Coordinator__c).
                    Map<Id, String> proposalToCoordinator = new Map<Id, String>();
                    for (Applicant_Proposal_Association__c apa : [
                        SELECT Proposal__c, Contact__r.Name
                        FROM Applicant_Proposal_Association__c
                        WHERE Proposal__c IN :proposalIds
                        AND Is_Coordinator__c = true
                        ORDER BY CreatedDate ASC
                    ]) {
                        if (!proposalToCoordinator.containsKey(apa.Proposal__c)) {
                            proposalToCoordinator.put(apa.Proposal__c, apa.Contact__r.Name);
                        }
                    }

                    // Step 5: the quarter of each installment that holds the Host report (only one has a status).
                    Map<Id, Quarter__c> installmentToReportQuarter = new Map<Id, Quarter__c>();
                    for (Quarter__c q : [
                        SELECT Id, Yearly_Installment__c, Report_Status_Host__c, Report_Submitted_On_Host__c
                        FROM Quarter__c
                        WHERE Yearly_Installment__c IN :installments
                        AND Report_Status_Host__c != null
                        ORDER BY Report_Submitted_On_Host__c DESC NULLS LAST, Quarter_Number__c DESC
                    ]) {
                        if (!installmentToReportQuarter.containsKey(q.Yearly_Installment__c)) {
                            installmentToReportQuarter.put(q.Yearly_Installment__c, q);
                        }
                    }

                    for (Yearly_Installments__c yi : installments) {
                        Quarter__c q = installmentToReportQuarter.get(yi.Id);
                        String reportStatus = q == null ? null : q.Report_Status_Host__c;

                        ReportItem item = new ReportItem();
                        item.applicantName       = proposalToCoordinator.get(yi.Proposal__c);
                        item.applicationId       = yi.Proposal__r.Proposal_Id__c;
                        item.proposalRecordId    = yi.Proposal__c;
                        item.yearlyInstallmentId = yi.Id;
                        item.reportDetails       = yi.Name__c;
                        item.reportingPeriodStart = yi.Yearly_Installment_Start_Date__c;
                        item.reportingPeriodEnd   = yi.Yearly_Installment_End_Date__c;
                        item.reportingPeriod     = buildPeriod(yi.Yearly_Installment_Start_Date__c, yi.Yearly_Installment_End_Date__c);
                        item.quarterId           = q == null ? null : q.Id;
                        item.submittedOn         = q == null ? null : q.Report_Submitted_On_Host__c;
                        item.reportStatus        = reportStatus;
                        item.status              = String.isBlank(reportStatus) ? STATUS_PENDING : reportStatus;
                        item.hostActiveStatus    = proposalToHostStatus.get(yi.Proposal__c);
                        reports.add(item);

                        cards.totalReports++;
                        if (reportStatus == 'Submitted') {
                            cards.totalSubmitted++;
                        } else if (reportStatus == 'Approved') {
                            cards.totalApproved++;
                        } else if (reportStatus == 'Returned') {
                            cards.totalReturned++;
                        } else {
                            cards.totalPending++;
                        }
                    }
                }
            }

            ReportsData data = new ReportsData();
            data.financialYear = fyStart.year() + '-' + String.valueOf(fyStart.year() + 1).right(2);
            data.cards         = cards;
            data.reports       = reports;

            response.success = true;
            response.message = 'Host reports retrieved successfully.';
            response.data    = data;
            return response;

        } catch (Exception e) {
            response.success = false;
            response.message = 'Error: ' + e.getMessage();
            return response;
        }
    }

    // Indian Financial Year starts on 1 April.
    private static Date getFinancialYearStart(Date d) {
        Integer startYear = d.month() >= 4 ? d.year() : d.year() - 1;
        return Date.newInstance(startYear, 4, 1);
    }

    // e.g. "Apr 2026 - Mar 2027"
    private static String buildPeriod(Date startDate, Date endDate) {
        if (startDate == null || endDate == null) {
            return null;
        }
        return formatMonth(startDate) + ' - ' + formatMonth(endDate);
    }

    private static String formatMonth(Date d) {
        return Datetime.newInstance(d, Time.newInstance(0, 0, 0, 0)).format('MMM yyyy');
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global ReportsData data;
    }

    global class ReportsData {
        global String financialYear;      // e.g. 2026-27
        global ReportCards cards;
        global List<ReportItem> reports;
    }

    // Counts over the rows of the table (current Financial Year).
    global class ReportCards {
        global Integer totalReports;
        global Integer totalSubmitted;
        global Integer totalApproved;
        global Integer totalPending;      // no Host report status yet
        global Integer totalReturned;
    }

    // Table: one row per Yearly Installment of the current Financial Year.
    global class ReportItem {
        global String applicantName;
        global String applicationId;
        global String proposalRecordId;
        global String yearlyInstallmentId;
        global String reportDetails;       // Yearly_Installments__c.Name__c
        global String reportingPeriod;     // "Apr 2026 - Mar 2027"
        global Date reportingPeriodStart;
        global Date reportingPeriodEnd;
        global String quarterId;           // the quarter that holds the Host report, null while Pending
        global Datetime submittedOn;       // Quarter__c.Report_Submitted_On_Host__c
        global String reportStatus;        // Quarter__c.Report_Status_Host__c (null while Pending)
        global String status;              // Submitted / Approved / Returned / Pending
        global String hostActiveStatus;    // Applicant_Host_Association__c.Status__c
    }
}