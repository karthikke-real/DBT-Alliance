/**
 * Validates the Quarter__c tagged on an Expense__c (GSR row), whichever way the row is saved:
 *   - the Quarter must exist,
 *   - it must belong to the same Proposal as the expense,
 *   - it must be Active (Status__c = 'Active'), so only the Active quarter can be reported. No date is checked.
 *     Old rule: it must have started (Period_Start_Date__c <= today).
 *
 * On update only rows whose Quarter__c or Proposal__c changed are checked, so older rows with
 * no quarter (or an earlier quarter) can still be edited.
 */
public without sharing class ExpenseQuarterValidator {

    public static void validate(List<Expense__c> expenses, Map<Id, Expense__c> oldMap) {
        List<Expense__c> toCheck = new List<Expense__c>();
        Set<Id> quarterIds = new Set<Id>();
        for (Expense__c exp : expenses) {
            if (exp.Quarter__c == null) {
                continue;
            }
            Expense__c oldExp = oldMap == null ? null : oldMap.get(exp.Id);
            if (oldExp != null && oldExp.Quarter__c == exp.Quarter__c && oldExp.Proposal__c == exp.Proposal__c) {
                continue;
            }
            toCheck.add(exp);
            quarterIds.add(exp.Quarter__c);
        }
        if (toCheck.isEmpty()) {
            return;
        }

        Map<Id, Quarter__c> quarters = new Map<Id, Quarter__c>([
            SELECT Id, Proposal__c, Period_Start_Date__c, In_Grant_Period__c, Status__c FROM Quarter__c WHERE Id IN :quarterIds
        ]);
        Date today = Date.today();
        for (Expense__c exp : toCheck) {
            Quarter__c q = quarters.get(exp.Quarter__c);
            if (q == null) {
                exp.Quarter__c.addError('The selected Quarter does not exist.');
            } else if (exp.Proposal__c == null || q.Proposal__c != exp.Proposal__c) {
                exp.Quarter__c.addError('The selected Quarter does not belong to this Proposal.');
            } else if (q.In_Grant_Period__c == false) {
                exp.Quarter__c.addError('The selected Quarter is outside the grant period.');
            // Old rule: } else if (q.Period_Start_Date__c != null && q.Period_Start_Date__c > today) {
            //     exp.Quarter__c.addError('The selected Quarter has not started yet, so expenses cannot be reported against it.');
            } else if (q.Status__c != 'Active') {
                exp.Quarter__c.addError('The selected Quarter is not Active, so expenses cannot be reported against it.');
            }
        }
    }

    // One-time scripts (e.g. the Yearly Installment backfill) set this to true to update expenses of a quarter whose
    // report is already Submitted/Approved. Never set by normal code paths.
    public static Boolean skipReportLock = false;

    // Before insert / update: an expense's Yearly Installment is always the one its Quarter belongs to.
    public static void setYearlyInstallment(List<Expense__c> expenses) {
        Set<Id> quarterIds = new Set<Id>();
        for (Expense__c exp : expenses) {
            if (exp.Quarter__c != null) {
                quarterIds.add(exp.Quarter__c);
            }
        }
        if (quarterIds.isEmpty()) {
            return;
        }
        Map<Id, Quarter__c> quarters = new Map<Id, Quarter__c>([
            SELECT Id, Yearly_Installment__c FROM Quarter__c WHERE Id IN :quarterIds
        ]);
        for (Expense__c exp : expenses) {
            Quarter__c quarter = exp.Quarter__c == null ? null : quarters.get(exp.Quarter__c);
            if (quarter != null) {
                exp.Yearly_Installment__c = quarter.Yearly_Installment__c;
            }
        }
    }

    // Host report lock of a quarter: its own Host report, or any quarter of the same Yearly Installment.
    private static Boolean isHostLocked(Quarter__c quarter, Set<Id> hostLockedInstallments) {
        return QuarterReportService.isLocked(quarter.Report_Status_Host__c)
            || (quarter.Yearly_Installment__c != null && hostLockedInstallments.contains(quarter.Yearly_Installment__c));
    }

    // Report lock: the expense rows of a quarter whose report is Submitted or Approved cannot be added, changed,
    // moved or deleted (a Returned report is open again). Also enforces the parked "report window" rule when
    // QuarterReportService.ENFORCE_REPORT_WINDOW is switched on (a quarter can be reported only after it ends).
    // records = Trigger.new (Trigger.old on delete); oldMap = Trigger.oldMap on update, null otherwise.
    public static void validateReportState(List<Expense__c> records, Map<Id, Expense__c> oldMap, Boolean isDelete) {
        if (skipReportLock) {
            return;
        }
        Set<Id> quarterIds = new Set<Id>();
        for (Expense__c exp : records) {
            if (exp.Quarter__c != null) {
                quarterIds.add(exp.Quarter__c);
            }
            Expense__c oldExp = oldMap == null ? null : oldMap.get(exp.Id);
            if (oldExp != null && oldExp.Quarter__c != null) {
                quarterIds.add(oldExp.Quarter__c);
            }
        }
        if (quarterIds.isEmpty()) {
            return;
        }
        Map<Id, Quarter__c> quarters = new Map<Id, Quarter__c>([
            SELECT Id, Report_Status__c, Report_Status_Host__c, Period_End_Date__c, Yearly_Installment__c
            FROM Quarter__c WHERE Id IN :quarterIds
        ]);
        // Host report lock is per Yearly Installment: the installments where any quarter's Host report is
        // Submitted or Approved.
        Set<Id> installmentIds = new Set<Id>();
        for (Quarter__c q : quarters.values()) {
            if (q.Yearly_Installment__c != null) {
                installmentIds.add(q.Yearly_Installment__c);
            }
        }
        Set<Id> hostLockedInstallments = QuarterReportService.hostLockedInstallments(installmentIds);
        for (Expense__c exp : records) {
            Expense__c oldExp = oldMap == null ? null : oldMap.get(exp.Id);
            Quarter__c current = exp.Quarter__c == null ? null : quarters.get(exp.Quarter__c);
            Quarter__c previous = oldExp == null || oldExp.Quarter__c == null ? null : quarters.get(oldExp.Quarter__c);
            // Host expenses (Type__c = 'Host') lock with the Host report of the Yearly Installment; every other row
            // with the applicant report of its quarter.
            Boolean isHost = exp.Type__c == 'Host' || (oldExp != null && oldExp.Type__c == 'Host');
            if (isHost) {
                if ((current != null && isHostLocked(current, hostLockedInstallments))
                    || (previous != null && isHostLocked(previous, hostLockedInstallments))) {
                    exp.addError('The Host report for this Yearly Installment has been submitted, so its expenses can no longer be changed.');
                    continue;
                }
            } else if ((current != null && QuarterReportService.isLocked(current.Report_Status__c))
                || (previous != null && QuarterReportService.isLocked(previous.Report_Status__c))) {
                exp.addError('The report for this quarter has been submitted, so its expenses can no longer be changed.');
                continue;
            }
            if (!isDelete && current != null && !QuarterReportService.isWindowOpen(current)) {
                exp.addError('Expenses can be reported for this quarter only after it ends.');
            }
        }
    }
}