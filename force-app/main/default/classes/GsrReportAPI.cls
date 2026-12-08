/*
 * GsrReportAPI
 * -----------------------------------------------------------------------
 * REST API for the quarterly expense report workflow (see QuarterReportService).
 *
 * POST /services/apexrest/GsrReport/
 *   Body: { "action": "submit" | "approve" | "return", "quarterId": "<Quarter__c Id>", "comments": "..." }
 *     submit  - applicant submits the quarter's report (a nil report with no rows is fine); the expense rows lock.
 *     approve - Finance Manager approves a submitted report.
 *     return  - Finance Manager returns it for correction (comments required); the rows unlock.
 *   approve / return need the custom permission Finance_Manager_Report_Approval.
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/GsrReport/*')
global without sharing class GsrReportAPI {

    @HttpPost
    global static ReportResponse act() {
        ReportResponse response = new ReportResponse();
        try {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
                RestContext.request.requestBody.toString()
            );
            String action = body.get('action') == null ? null : String.valueOf(body.get('action')).toLowerCase();
            Id quarterId = body.get('quarterId') == null ? null : (Id) String.valueOf(body.get('quarterId'));
            String comments = body.get('comments') == null ? null : String.valueOf(body.get('comments'));

            if (action == 'submit') {
                QuarterReportService.submit(quarterId);
                response.message = 'Report submitted.';
            } else if (action == 'approve') {
                QuarterReportService.approve(quarterId, comments);
                response.message = 'Report approved.';
            } else if (action == 'return') {
                QuarterReportService.returnForCorrection(quarterId, comments);
                response.message = 'Report returned for correction.';
            } else {
                return fail(response, 400, 'action must be submit, approve or return.');
            }

            Quarter__c quarter = [
                SELECT Id, Report_Status__c, Report_Stage__c, Report_Submitted_On__c, Report_Decision_Date__c, Finance_Comments__c
                FROM Quarter__c WHERE Id = :quarterId
            ];
            response.success = true;
            response.quarterId = quarter.Id;
            response.reportStatus = quarter.Report_Status__c;
            response.reportStage = quarter.Report_Stage__c;
            response.submittedOn = quarter.Report_Submitted_On__c;
            response.decisionDate = quarter.Report_Decision_Date__c;
            response.financeComments = quarter.Finance_Comments__c;
        } catch (QuarterReportService.ReportException e) {
            return fail(response, 400, e.getMessage());
        } catch (Exception e) {
            return fail(response, 500, e.getMessage());
        }
        return response;
    }

    private static ReportResponse fail(ReportResponse response, Integer status, String message) {
        response.success = false;
        response.message = message;
        RestContext.response.statusCode = status;
        return response;
    }

    global class ReportResponse {
        global Boolean success;
        global String message;
        global Id quarterId;
        global String reportStatus;
        global String reportStage;
        global Datetime submittedOn;
        global Datetime decisionDate;
        global String financeComments;
    }
}