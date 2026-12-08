/**
 * Quarterly expense report workflow. The report for a quarter is the set of head-wise Expense__c rows tagged to
 * that Quarter__c; the Quarter carries the report state:
 *
 *   Report_Status__c   blank (not submitted) -> Submitted -> Approved, or Returned (back to the applicant, who can
 *                      change the rows and submit again)
 *   Report_Submitted_On__c / Report_Decision_By__c / Report_Decision_Date__c / Finance_Comments__c
 *   Report_Stage__c    formula for display: N/A, Open, Submitted, Approved, Returned
 *
 * Rules today: any in-grant quarter that has started can be reported at any time; a nil report (no rows) can be
 * submitted; spending is not limited by what was released.
 *
 * ENFORCE_REPORT_WINDOW is the single switch for the rule that is parked until testing is done: when true, a
 * quarter can only be reported after it has ended (the Q3 report opens on 1 Jan) and is due REPORT_DUE_DAYS later.
 * Turning it on is the only change needed here; ExpenseQuarterValidator uses the same switch.
 *
 * Who may approve / return is NOT restricted yet (ENFORCE_APPROVER_CHECK is off). Later this is to be limited by
 * profile or role; requireApprover() below is the single place to put that rule.
 */
public without sharing class QuarterReportService {

    public static final Boolean ENFORCE_REPORT_WINDOW = false;
    public static final Integer REPORT_DUE_DAYS = 30;

    public static final String SUBMITTED = 'Submitted';
    public static final String APPROVED = 'Approved';
    public static final String RETURNED = 'Returned';
    // Off for now: any caller can approve / return. Switch on once the profile / role rule is written.
    public static final Boolean ENFORCE_APPROVER_CHECK = false;

    public class ReportException extends Exception {}

    // Submitted or Approved: the expense rows of the quarter can no longer be added, changed or deleted.
    public static Boolean isLocked(String reportStatus) {
        return reportStatus == SUBMITTED || reportStatus == APPROVED;
    }

    // Host report lock is per Yearly Installment: the ids (of those given) where any quarter's Host report is
    // Submitted or Approved.
    public static Set<Id> hostLockedInstallments(Set<Id> installmentIds) {
        Set<Id> locked = new Set<Id>();
        if (installmentIds == null || installmentIds.isEmpty()) {
            return locked;
        }
        for (AggregateResult ar : [
            SELECT Yearly_Installment__c installment
            FROM Quarter__c
            WHERE Yearly_Installment__c IN :installmentIds
              AND Report_Status_Host__c IN (:SUBMITTED, :APPROVED)
            GROUP BY Yearly_Installment__c
        ]) {
            locked.add((Id) ar.get('installment'));
        }
        return locked;
    }

    // True when the quarter's own Host report, or the Host report of any quarter under the same Yearly Installment,
    // is Submitted or Approved.
    public static Boolean isHostReportLocked(Quarter__c quarter) {
        if (isLocked(quarter.Report_Status_Host__c)) {
            return true;
        }
        return quarter.Yearly_Installment__c != null
            && hostLockedInstallments(new Set<Id>{ quarter.Yearly_Installment__c }).contains(quarter.Yearly_Installment__c);
    }

    // The window rule (off by default): true once the quarter has ended.
    public static Boolean isWindowOpen(Quarter__c quarter) {
        return !ENFORCE_REPORT_WINDOW
            || (quarter.Period_End_Date__c != null && quarter.Period_End_Date__c < Date.today());
    }

    public static Quarter__c submit(Id quarterId) {
        Quarter__c quarter = load(quarterId);
        if (quarter.In_Grant_Period__c == false) {
            throw new ReportException('This quarter is outside the grant period, so there is nothing to report.');
        }
        // Old rule: if (quarter.Period_Start_Date__c != null && quarter.Period_Start_Date__c > Date.today()) {
        //     throw new ReportException('This quarter has not started yet.');
        // }
        if (quarter.Status__c != 'Active') {
            throw new ReportException('This quarter is not Active, so its report cannot be submitted.');
        }
        if (!isWindowOpen(quarter)) {
            throw new ReportException('The report for this quarter can be submitted only after the quarter ends.');
        }
        if (isLocked(quarter.Report_Status__c)) {
            throw new ReportException('The report for this quarter is already ' + quarter.Report_Status__c.toLowerCase() + '.');
        }
        quarter.Report_Status__c = SUBMITTED;
        quarter.Report_Submitted_On__c = Datetime.now();
        update quarter;
        return quarter;
    }

    // Host Finance team submits its own report (Report_Status_Host__c). Same rules as submit(), except the Host
    // report is effectively yearly: once any quarter of a Yearly Installment is Submitted/Approved, no other quarter
    // of that installment can be submitted. It locks only the Host expense rows (Type__c = 'Host') of the whole
    // installment (see ExpenseQuarterValidator).
    public static Quarter__c submitHost(Id quarterId) {
        Quarter__c quarter = load(quarterId);
        if (quarter.In_Grant_Period__c == false) {
            throw new ReportException('This quarter is outside the grant period, so there is nothing to report.');
        }
        if (quarter.Status__c != 'Active') {
            throw new ReportException('This quarter is not Active, so its report cannot be submitted.');
        }
        if (!isWindowOpen(quarter)) {
            throw new ReportException('The report for this quarter can be submitted only after the quarter ends.');
        }
        if (isLocked(quarter.Report_Status_Host__c)) {
            throw new ReportException('The host report for this quarter is already ' + quarter.Report_Status_Host__c.toLowerCase() + '.');
        }
        if (isHostReportLocked(quarter)) {
            throw new ReportException('The host report for this Yearly Installment has already been submitted.');
        }
        quarter.Report_Status_Host__c = SUBMITTED;
        quarter.Report_Submitted_On_Host__c = Datetime.now();
        update quarter;
        return quarter;
    }

    public static Quarter__c approve(Id quarterId, String comments) {
        requireApprover();
        Quarter__c quarter = load(quarterId);
        requireSubmitted(quarter);
        quarter.Report_Status__c = APPROVED;
        decide(quarter, comments);
        return quarter;
    }

    public static Quarter__c returnForCorrection(Id quarterId, String comments) {
        requireApprover();
        if (String.isBlank(comments)) {
            throw new ReportException('Enter a comment so the applicant knows what to correct.');
        }
        Quarter__c quarter = load(quarterId);
        requireSubmitted(quarter);
        quarter.Report_Status__c = RETURNED;
        decide(quarter, comments);
        return quarter;
    }

    private static void decide(Quarter__c quarter, String comments) {
        quarter.Report_Decision_By__c = UserInfo.getUserId();
        quarter.Report_Decision_Date__c = Datetime.now();
        quarter.Finance_Comments__c = String.isBlank(comments) ? null : comments.trim();
        update quarter;
    }

    private static void requireApprover() {
        if (!ENFORCE_APPROVER_CHECK) {
            return;
        }
        // TODO (later): allow only the Finance Manager profile / role, e.g. compare UserInfo.getProfileId() or the
        // user's role, and throw ReportException('Only a Finance Manager can approve or return a report.') otherwise.
        throw new ReportException('Only a Finance Manager can approve or return a report.');
    }

    private static void requireSubmitted(Quarter__c quarter) {
        if (quarter.Report_Status__c != SUBMITTED) {
            throw new ReportException('Only a submitted report can be approved or returned.');
        }
    }

    private static Quarter__c load(Id quarterId) {
        if (quarterId == null) {
            throw new ReportException('quarterId is required.');
        }
        List<Quarter__c> found = [
            SELECT Id, In_Grant_Period__c, Period_Start_Date__c, Period_End_Date__c, Report_Status__c, Report_Status_Host__c, Status__c,
                   Yearly_Installment__c
            FROM Quarter__c WHERE Id = :quarterId LIMIT 1
        ];
        if (found.isEmpty()) {
            throw new ReportException('Quarter not found.');
        }
        return found[0];
    }
}