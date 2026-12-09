/**
 * Creates the Yearly_Installments__c / Installment__c / Quartarley_Master__c schedule for a Proposal once it is
 * awarded: Proposal_Status__c = 'Award' and Total_Approved_Amount__c is filled.
 *
 * Driven by the Proposal's Yearly Scheme:
 *   - Installment_Type__c 'Cyclic' uses Cycle_Type__c; 'Non Cyclic' creates 1 installment per year.
 *   - Scheme_Items__r.Duration__c   -> number of Yearly_Installments__c records.
 *   - Cycle_Type__c                 -> number of Installment__c per year
 *                                      (Monthly 12, Quarterly 4, Half Yearly 2, Annually 1).
 *   - First_Installment_After__c    -> days from today to the first Yearly_Installment_Start_Date__c.
 *   - DaysAfterFirstInstallment__mdt -> days between two installments; the record is matched on
 *                                      MasterLabel / DeveloperName = Cycle_Type__c ('Annually' -> 'Yearly').
 * Next_Installment_Date__c of an installment is its Installment_Date__c + that gap; the next
 * installment (or the next Yearly Installment start) begins on it.
 */
public class ProposalInstallmentHandler {

    private static final String STATUS_AWARD = 'Award';
    private static final String TYPE_CYCLIC = 'Cyclic';
    private static final String TYPE_NON_CYCLIC = 'Non Cyclic';

    /* ON HOLD (replaced by the Quarter model below; kept for reference). Old Installment__c schedule:
    // monthly/quarterly/half-yearly/annual installments built from day counts and Quarterly_Master__c.
    private static final Map<String, Integer> INSTALLMENTS_PER_YEAR = new Map<String, Integer>{
        'Monthly' => 12,
        'Quarterly' => 4,
        'Half Yearly' => 2,
        'Annually' => 1
    };

    // Used only when no DaysAfterFirstInstallment__mdt record exists for the cycle type.
    private static final Map<String, Integer> DEFAULT_DAYS = new Map<String, Integer>{
        'Monthly' => 30,
        'Quarterly' => 90,
        'Half Yearly' => 182,
        'Annually' => 365
    };

    private static final List<String> MONTH_NAMES = new List<String>{
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December'
    };

    public static void createInstallmentsOnAward(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        if (oldMap == null) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c prop : newProposals) {
            Proposal__c oldProp = oldMap.get(prop.Id);
            if (oldProp == null || prop.Proposal_Status__c != STATUS_AWARD || prop.Total_Approved_Amount__c == null) {
                continue;
            }
            Boolean becameAward = oldProp.Proposal_Status__c != STATUS_AWARD;
            Boolean amountFilled = oldProp.Total_Approved_Amount__c == null;
            if (becameAward || amountFilled) {
                proposalIds.add(prop.Id);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        // Never build a second schedule for a proposal that already has one.
        for (Yearly_Installments__c existing : [
            SELECT Proposal__c FROM Yearly_Installments__c WHERE Proposal__c IN :proposalIds
        ]) {
            proposalIds.remove(existing.Proposal__c);
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        Map<String, Integer> daysByCycle = loadDaysByCycle();

        List<Yearly_Installments__c> yearlyToInsert = new List<Yearly_Installments__c>();
        // Parallel to yearlyToInsert.
        List<Integer> countPerYear = new List<Integer>();
        List<Integer> stepPerYear = new List<Integer>();

        for (Proposal__c prop : [
            SELECT Id, Total_Approved_Amount__c,
                   Yearly_Scheme__r.Cycle_Type__c,
                   Yearly_Scheme__r.Installment_Type__c,
                   Yearly_Scheme__r.First_Installment_After__c,
                   Yearly_Scheme__r.Scheme_Items__r.Duration__c
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ]) {
            Yearly_Schemes__c ys = prop.Yearly_Scheme__r;
            if (ys == null || ys.Scheme_Items__r == null) {
                continue;
            }
            Boolean isNonCyclic = ys.Installment_Type__c == TYPE_NON_CYCLIC;
            if (ys.Installment_Type__c != TYPE_CYCLIC && !isNonCyclic) {
                continue;
            }
            // Non Cyclic: one installment per year, spaced one year apart (the 'Annually' gap).
            // Cyclic: unchanged - driven by Cycle_Type__c.
            String cycleKey = isNonCyclic ? 'Annually' : ys.Cycle_Type__c;
            Integer perYear = isNonCyclic ? 1 : INSTALLMENTS_PER_YEAR.get(ys.Cycle_Type__c);
            Integer years = ys.Scheme_Items__r.Duration__c == null ? 0 : ys.Scheme_Items__r.Duration__c.intValue();
            if (perYear == null || years < 1) {
                continue;
            }
            Integer stepDays = daysByCycle.get(cycleKey);
            Integer firstAfter = ys.First_Installment_After__c == null ? 0 : ys.First_Installment_After__c.intValue();

            Decimal yearlyAmount = (prop.Total_Approved_Amount__c / years).setScale(2);
            Date yearStart = Date.today().addDays(firstAfter);

            for (Integer y = 1; y <= years; y++) {
                yearlyToInsert.add(new Yearly_Installments__c(
                    Proposal__c = prop.Id,
                    Year_Number__c = y,
                    Amount_Approved__c = yearlyAmount,
                    Yearly_Installment_Start_Date__c = yearStart
                ));
                countPerYear.add(perYear);
                stepPerYear.add(stepDays);
                // The next year starts at the last installment's Next_Installment_Date__c.
                yearStart = yearStart.addDays(stepDays * perYear);
            }
        }
        if (yearlyToInsert.isEmpty()) {
            return;
        }

        insert yearlyToInsert;

        Map<String, Id> quarterByMonth = loadQuarterByMonth();

        List<Installment__c> installments = new List<Installment__c>();
        for (Integer idx = 0; idx < yearlyToInsert.size(); idx++) {
            Yearly_Installments__c yi = yearlyToInsert[idx];
            Integer count = countPerYear[idx];
            Integer step = stepPerYear[idx];
            Decimal each = (yi.Amount_Approved__c / count).setScale(2);
            Decimal allocated = 0;
            Date installmentDate = yi.Yearly_Installment_Start_Date__c;
            for (Integer i = 0; i < count; i++) {
                // Last installment absorbs any rounding remainder so the year adds up exactly.
                Decimal amount = (i == count - 1) ? yi.Amount_Approved__c - allocated : each;
                allocated += amount;
                Date nextDate = installmentDate.addDays(step);
                installments.add(new Installment__c(
                    Yearly_Installment__c = yi.Id,
                    Installment_Amount__c = amount,
                    Installment_Date__c = installmentDate,
                    Next_Installment_Date__c = nextDate,
                    Quarterly_Master__c = quarterByMonth.get(MONTH_NAMES[installmentDate.month() - 1])
                ));
                installmentDate = nextDate;
            }
        }
        insert installments;
    }

    // Month name -> Quarterly_Master__c whose Quaterly_Month__c (multi-select) contains that month.
    private static Map<String, Id> loadQuarterByMonth() {
        Map<String, Id> result = new Map<String, Id>();
        for (Quarterly_Master__c qm : [SELECT Id, Quaterly_Month__c FROM Quarterly_Master__c WHERE Quaterly_Month__c != null]) {
            for (String month : qm.Quaterly_Month__c.split(';')) {
                result.put(month.trim(), qm.Id);
            }
        }
        return result;
    }

    private static Map<String, Integer> loadDaysByCycle() {
        Map<String, Integer> result = new Map<String, Integer>(DEFAULT_DAYS);
        for (DaysAfterFirstInstallment__mdt rec : [
            SELECT MasterLabel, DeveloperName, Days__c FROM DaysAfterFirstInstallment__mdt
        ]) {
            if (rec.Days__c == null) {
                continue;
            }
            for (String cycle : INSTALLMENTS_PER_YEAR.keySet()) {
                // The 'Annually' cycle is stored in the metadata under the label 'Yearly'.
                String metadataName = cycle == 'Annually' ? 'Yearly' : cycle;
                if (rec.MasterLabel == metadataName || rec.DeveloperName == metadataName.replace(' ', '_')) {
                    result.put(cycle, rec.Days__c.intValue());
                }
            }
        }
        return result;
    }
    */

    // ------------------------------------------------------------------------------------------
    // Quarter model: Proposal -> Yearly_Installments__c -> Quarter__c.
    //
    // Runs from ProposalTrigger and replaces the old createInstallmentsOnAward (commented out above). It builds the Yearly + Quarter
    // schedule; createInstallmentsOnAward then finds the Yearly records already present and
    // skips (its existing "never build a second schedule" guard), so that code is left intact.
    //
    //   - Financial year start comes from Grant_Financial_Year_Rule__mdt (April = 4), kept
    //     separate from Financial_Year_Rule__mdt, which WOHI uses (March).
    //   - Year 1 starts on the 1st of the FY start month of the Financial Year that contains
    //     (today + First_Installment_After__c); later years follow back to back.
    //   - Cyclic: 4 Quarter__c per year (Q1..Q4). Non Cyclic: 1 Quarter__c per year (Annual).
    //   - Duration__c years, Total_Approved_Amount__c split across years, then across the
    //     quarters; the last year / last quarter absorbs the rounding remainder.
    // ------------------------------------------------------------------------------------------
    private static final Integer DEFAULT_GRANT_FY_START_MONTH = 4;
    // Releases (payments) a year for each Cycle_Type__c; anything else is treated as Quarterly.
    private static final Map<String, Integer> RELEASES_PER_YEAR = new Map<String, Integer>{
        'Monthly' => 12, 'Quarterly' => 4, 'Half Yearly' => 2, 'Annually' => 1
    };
    private static final Integer QUARTERS_PER_YEAR = 4;

    // Previous schedule (a Yearly Installment from the start-of-financial-year, 4 quarters or 1 Annual record per year).
    // Still used for Non Cyclic schemes, which are parked until decided. Called by createQuartersOnAward below.
    public static void createQuartersOnAwardLegacy(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        if (oldMap == null) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c prop : newProposals) {
            Proposal__c oldProp = oldMap.get(prop.Id);
            if (oldProp == null || prop.Proposal_Status__c != STATUS_AWARD || prop.Total_Approved_Amount__c == null) {
                continue;
            }
            Boolean becameAward = oldProp.Proposal_Status__c != STATUS_AWARD;
            Boolean amountFilled = oldProp.Total_Approved_Amount__c == null;
            if (becameAward || amountFilled) {
                proposalIds.add(prop.Id);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        // Never build a second schedule for a proposal that already has one.
        for (Yearly_Installments__c existing : [
            SELECT Proposal__c FROM Yearly_Installments__c WHERE Proposal__c IN :proposalIds
        ]) {
            proposalIds.remove(existing.Proposal__c);
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        Integer fyStartMonth = loadGrantFyStartMonth();

        List<Yearly_Installments__c> yearlyToInsert = new List<Yearly_Installments__c>();
        // Parallel to yearlyToInsert: true when the year gets a single Annual record.
        List<Boolean> annualPerYear = new List<Boolean>();

        for (Proposal__c prop : [
            SELECT Id, Total_Approved_Amount__c,
                   Yearly_Scheme__r.Installment_Type__c,
                   Yearly_Scheme__r.First_Installment_After__c,
                   Yearly_Scheme__r.Scheme_Items__r.Duration__c
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ]) {
            Yearly_Schemes__c ys = prop.Yearly_Scheme__r;
            if (ys == null || ys.Scheme_Items__r == null) {
                continue;
            }
            Boolean isNonCyclic = ys.Installment_Type__c == TYPE_NON_CYCLIC;
            if (ys.Installment_Type__c != TYPE_CYCLIC && !isNonCyclic) {
                continue;
            }
            Integer years = ys.Scheme_Items__r.Duration__c == null ? 0 : ys.Scheme_Items__r.Duration__c.intValue();
            if (years < 1) {
                continue;
            }
            Integer firstAfter = ys.First_Installment_After__c == null ? 0 : ys.First_Installment_After__c.intValue();

            Decimal yearlyAmount = (prop.Total_Approved_Amount__c / years).setScale(2);
            Decimal allocated = 0;
            Date firstYearStart = financialYearStart(Date.today().addDays(firstAfter), fyStartMonth);

            for (Integer y = 1; y <= years; y++) {
                Date yearStart = firstYearStart.addYears(y - 1);
                // Last year absorbs any rounding remainder so the proposal adds up exactly.
                Decimal amount = (y == years) ? prop.Total_Approved_Amount__c - allocated : yearlyAmount;
                allocated += amount;
                yearlyToInsert.add(new Yearly_Installments__c(
                    Proposal__c = prop.Id,
                    Year_Number__c = y,
                    Amount_Approved__c = amount,
                    Yearly_Installment_Start_Date__c = yearStart,
                    Yearly_Installment_End_Date__c = yearStart.addYears(1).addDays(-1),
                    // the first year is the Active year at award (payments are allowed only for the Active year)
                    Active_Status__c = y == 1
                ));
                annualPerYear.add(isNonCyclic);
            }
        }
        if (yearlyToInsert.isEmpty()) {
            return;
        }

        // Head Wise Yearly Installment Amount: total of Approved Year N over all Expense Detail Budget Heads (additional, nothing else changes)
        HeadWiseInstallmentService.applyTo(yearlyToInsert);
        insert yearlyToInsert;

        List<Quarter__c> quarters = new List<Quarter__c>();
        for (Integer idx = 0; idx < yearlyToInsert.size(); idx++) {
            quarters.addAll(buildQuarters(yearlyToInsert[idx], annualPerYear[idx], fyStartMonth));
        }
        insert quarters;
        // Old: Payments__c needed an Installment__c parent, so each Quarter got one thin Installment.
        // insert buildInstallmentsForQuarters(quarters);
    }

    // Quarter__c rows for one Yearly Installment (which must already have an Id).
    @TestVisible
    private static List<Quarter__c> buildQuarters(Yearly_Installments__c yi, Boolean annual, Integer fyStartMonth) {
        List<Quarter__c> result = new List<Quarter__c>();
        Integer count = annual ? 1 : QUARTERS_PER_YEAR;
        Integer monthsEach = 12 / count;
        Decimal each = (yi.Amount_Approved__c / count).setScale(2);
        Decimal allocated = 0;
        String fyLabel = financialYearLabel(yi.Yearly_Installment_Start_Date__c, fyStartMonth);
        for (Integer i = 0; i < count; i++) {
            // Last quarter absorbs any rounding remainder so the year adds up exactly.
            Decimal amount = (i == count - 1) ? yi.Amount_Approved__c - allocated : each;
            allocated += amount;
            Date start = yi.Yearly_Installment_Start_Date__c.addMonths(i * monthsEach);
            result.add(new Quarter__c(
                Yearly_Installment__c = yi.Id,
                Proposal__c = yi.Proposal__c,
                Quarter_Number__c = i + 1,
                FY_Quarter__c = annual ? 'Annual' : 'Q' + (i + 1),
                Financial_Year__c = fyLabel,
                Period_Start_Date__c = start,
                Period_End_Date__c = start.addMonths(monthsEach).addDays(-1),
                Approved_Amount__c = amount,
                Scheduled_Release_Amount__c = amount,
                Release_Due_Date__c = start
            ));
        }
        return result;
    }

    // First day of the Financial Year (starting in fyStartMonth) that contains d.
    @TestVisible
    private static Date financialYearStart(Date d, Integer fyStartMonth) {
        Integer year = d.month() >= fyStartMonth ? d.year() : d.year() - 1;
        return Date.newInstance(year, fyStartMonth, 1);
    }

    // e.g. 2026-27 for a year starting 1 Apr 2026; just 2026 when the year is the calendar year.
    @TestVisible
    private static String financialYearLabel(Date yearStart, Integer fyStartMonth) {
        if (fyStartMonth == 1) {
            return String.valueOf(yearStart.year());
        }
        String endYear = String.valueOf(yearStart.year() + 1);
        return yearStart.year() + '-' + endYear.substring(endYear.length() - 2);
    }

    private static Integer loadGrantFyStartMonth() {
        for (Grant_Financial_Year_Rule__mdt rule : [
            SELECT Start_Month__c FROM Grant_Financial_Year_Rule__mdt LIMIT 1
        ]) {
            if (rule.Start_Month__c != null) {
                Integer month = rule.Start_Month__c.intValue();
                if (month >= 1 && month <= 12) {
                    return month;
                }
            }
        }
        return DEFAULT_GRANT_FY_START_MONTH;
    }

    /* ON HOLD (Installment__c is gone; Payments__c is a child of Quarter__c):
    // One Installment__c per Quarter__c (quarters must already have Ids). Payments__c is a master-detail
    // child of Installment__c, so finance pays against the Installment; the Quarter is carried on it and
    // PaymentsQuarterTagTrigger copies it onto each Payment.
    @TestVisible
    private static List<Installment__c> buildInstallmentsForQuarters(List<Quarter__c> quarters) {
        List<Installment__c> result = new List<Installment__c>();
        for (Quarter__c q : quarters) {
            result.add(new Installment__c(
                // Old: Yearly_Installment__c = q.Yearly_Installment__c, (Quarter__c is the parent now)
                Quarter__c = q.Id,
                Installment_Amount__c = q.Approved_Amount__c,
                Installment_Date__c = q.Period_Start_Date__c,
                Next_Installment_Date__c = q.Period_End_Date__c == null ? null : q.Period_End_Date__c.addDays(1)
            ));
        }
        return result;
    }
    */

    // ------------------------------------------------------------------------------------------
    // Financial-year schedule (Cyclic schemes).
    //
    //   - Yearly_Installments__c = a FINANCIAL year (April start, Grant_Financial_Year_Rule__mdt). The first
    //     one is the financial year that contains the grant start, so it can be a part-year.
    //   - Every financial year gets all 4 global quarters (Apr-Jun, Jul-Sep, Oct-Dec, Jan-Mar), so the
    //     quarters mean the same dates for every proposal.
    //   - Grant start = Award_Date__c (today if blank) + the scheme's First_Installment_After__c days.
    //     The quarter that contains it is the first quarter of the grant; the grant runs 4 x Duration quarters.
    //     Quarters outside that span have In_Grant_Period__c = false, no amount and no installment.
    //   - Approved_Amount__c per grant quarter = Total_Approved_Amount__c / (4 x years) (a partly covered first
    //     quarter counts as a full quarter; the last quarter takes the rounding remainder). A Yearly Installment's
    //     amount is the sum of its grant quarters.
    //   - No Installment records any more: each grant quarter carries what Installment used to hold -
    //     Scheduled_Release_Amount__c and Release_Due_Date__c - from the scheme's Cycle_Type__c (Monthly 12, Quarterly 4,
    //     Half Yearly 2, Annually 1 releases a year, counted from the grant start in calendar steps). A release lands
    //     in the quarter its date falls in; the quarter's due date is its first release date. Payments__c is a
    //     child of the Quarter.
    //   - Non Cyclic schemes are not handled here; createQuartersOnAwardLegacy still deals with them.
    // ------------------------------------------------------------------------------------------
    private class QuarterPlan {
        Integer position;          // 1-4 within the financial year
        Boolean inGrant;
        Decimal amount;
        Decimal headWiseAmount;    // the quarter's share of the Head Wise Yearly Installment Amount (what Quarter__c.Approved_Amount__c gets)
        Date installmentDate;      // old: null for a quarter outside the grant (no longer used)
        Decimal scheduled;         // amount scheduled to be released in this quarter
        Date dueDate;              // date of the first release in this quarter
    }

    // BEFORE UPDATE (ProposalTrigger): records, once, at Award, what the coordinator's APA holds for Equipment, Travel to Meeting
    // and WOHI Allowance, and the Installment Base Amount = Total Approved Amount - (those three). Same moment the schedule below is
    // built (the proposal becomes Award with a Total Approved Amount, or the amount is filled on an Award proposal), so only new
    // awards are touched. Record only for now: the yearly installments are still built from Total_Approved_Amount__c. A proposal
    // without a coordinator APA records 0 for the three; a negative base is allowed (nothing is stopped).
    public static void recordInstallmentBaseOnAward(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        if (oldMap == null) {
            return;
        }
        List<Proposal__c> targets = new List<Proposal__c>();
        for (Proposal__c prop : newProposals) {
            Proposal__c oldProp = oldMap.get(prop.Id);
            if (oldProp == null || prop.Proposal_Status__c != STATUS_AWARD || prop.Total_Approved_Amount__c == null) {
                continue;
            }
            Boolean becameAward = oldProp.Proposal_Status__c != STATUS_AWARD;
            Boolean amountFilled = oldProp.Total_Approved_Amount__c == null;
            if (becameAward || amountFilled) {
                targets.add(prop);
            }
        }
        if (targets.isEmpty()) {
            return;
        }
        Set<Id> proposalIds = new Map<Id, Proposal__c>(targets).keySet();
        // Old: the (first) coordinator APA's Equipment_Total__c / Travel_to_Meeting_Cost_Total__c / WOHI_Allowance_Total__c.
        // Now: the Approved Year 1..5 amounts of the proposal's Equipment, Travel to Meeting and WOHI Allowance Expense Details.
        Map<Id, Map<String, List<Decimal>>> headsByProposal = HeadWiseInstallmentService.extraHeadsByProposal(proposalIds);
        for (Proposal__c prop : targets) {
            Map<String, List<Decimal>> heads = headsByProposal.get(prop.Id);
            Decimal equipment = HeadWiseInstallmentService.headTotal(heads, HeadWiseInstallmentService.HEAD_EQUIPMENT);
            Decimal travel = HeadWiseInstallmentService.headTotal(heads, HeadWiseInstallmentService.HEAD_TRAVEL);
            Decimal wohi = HeadWiseInstallmentService.headTotal(heads, HeadWiseInstallmentService.HEAD_WOHI);
            prop.APA_Equipment_Total__c = equipment;
            prop.APA_Travel_to_Meeting_Cost_Total__c = travel;
            prop.WOHI_Allowance_Total__c = wohi;
            prop.APA_Equipment_Travel_WOHI_Total__c = equipment + travel + wohi;
            // Old: prop.Installment_Base_Amount__c = prop.Total_Approved_Amount__c - (equipment + travel + wohi);
            prop.Installment_Base_Amount__c = prop.Total_Approved_Amount__c - prop.APA_Equipment_Travel_WOHI_Total__c;
        }
    }
    public static void createQuartersOnAward(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        createFinancialYearSchedule(newProposals, oldMap);
        // Non Cyclic proposals (and any proposal not scheduled above) keep the previous behaviour; a proposal
        // that already got its Yearly Installments here is skipped by the legacy method's own guard.
        createQuartersOnAwardLegacy(newProposals, oldMap);
    }

// The coordinator APA's value for year N of one of its year-wise fields (e.g. 'Equipment_Year' + 3 -> Equipment_Year3__c); 0 when there
    // is no coordinator, the year is beyond the APA's five years, or the value is blank.
    private static Decimal apaYearAmount(Applicant_Proposal_Association__c apa, String fieldPrefix, Integer yearNumber) {
        if (apa == null || yearNumber < 1 || yearNumber > 5) {
            return 0;
        }
        Object value = apa.get(fieldPrefix + yearNumber + '__c');
        return value == null ? 0 : (Decimal) value;
    }

    private static void createFinancialYearSchedule(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldMap) {
        if (oldMap == null) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c prop : newProposals) {
            Proposal__c oldProp = oldMap.get(prop.Id);
            if (oldProp == null || prop.Proposal_Status__c != STATUS_AWARD || prop.Total_Approved_Amount__c == null) {
                continue;
            }
            Boolean becameAward = oldProp.Proposal_Status__c != STATUS_AWARD;
            Boolean amountFilled = oldProp.Total_Approved_Amount__c == null;
            if (becameAward || amountFilled) {
                proposalIds.add(prop.Id);
            }
        }
        if (proposalIds.isEmpty()) {
            return;
        }
        // Never build a second schedule for a proposal that already has one.
        for (Yearly_Installments__c existing : [
            SELECT Proposal__c FROM Yearly_Installments__c WHERE Proposal__c IN :proposalIds
        ]) {
            proposalIds.remove(existing.Proposal__c);
        }
        if (proposalIds.isEmpty()) {
            return;
        }

        Integer fyStartMonth = loadGrantFyStartMonth();
        List<Yearly_Installments__c> yearlyToInsert = new List<Yearly_Installments__c>();
        // Parallel to yearlyToInsert: the four quarters of that financial year.
        List<List<QuarterPlan>> plansPerYear = new List<List<QuarterPlan>>();

        // The coordinator's year-wise Equipment / Travel to Meeting / WOHI Allowance amounts: APA Year N is added to Yearly Installment
        // Year N (a proposal without a coordinator APA adds nothing).
        // Old: the coordinator APA's Equipment_Year N / Travel_to_Meeting_Cost_Year N / WOHI_Allowance_Year N (requested values).
        // Now: the Approved Year N amounts of the proposal's Equipment, Travel to Meeting and WOHI Allowance Expense Details.
        Map<Id, Map<String, List<Decimal>>> headsByProposal = HeadWiseInstallmentService.extraHeadsByProposal(proposalIds);
        // Quarter distribution: the Approved Year N amount over ALL Budget Heads (the Head Wise Yearly Installment Amount source).
        Map<Id, List<Decimal>> yearTotalsByProposal = HeadWiseInstallmentService.yearTotalsByProposal(proposalIds);

        for (Proposal__c prop : [
            SELECT Id, Total_Approved_Amount__c, Installment_Base_Amount__c, Award_Date__c,
                   Yearly_Scheme__r.Installment_Type__c,
                   Yearly_Scheme__r.Cycle_Type__c,
                   Yearly_Scheme__r.First_Installment_After__c,
                   Yearly_Scheme__r.Scheme_Items__r.Duration__c
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ]) {
            Yearly_Schemes__c ys = prop.Yearly_Scheme__r;
            if (ys == null || ys.Scheme_Items__r == null || ys.Installment_Type__c != TYPE_CYCLIC) {
                continue;
            }
            Integer years = ys.Scheme_Items__r.Duration__c == null ? 0 : ys.Scheme_Items__r.Duration__c.intValue();
            if (years < 1) {
                continue;
            }
            Integer firstAfter = ys.First_Installment_After__c == null ? 0 : ys.First_Installment_After__c.intValue();
            Date awardDate = prop.Award_Date__c == null ? Date.today() : prop.Award_Date__c;
            Date grantStart = awardDate.addDays(firstAfter);

            Date firstYearStart = financialYearStart(grantStart, fyStartMonth);
            Integer monthsIntoYear = (grantStart.year() - firstYearStart.year()) * 12 + grantStart.month() - firstYearStart.month();
            Integer firstQuarterIndex = (Integer) Math.floor(monthsIntoYear / 3.0);          // 0-3: quarter of the first FY
            Integer grantQuarters = QUARTERS_PER_YEAR * years;
            Integer lastQuarterIndex = firstQuarterIndex + grantQuarters - 1;
            Integer yearCount = (Integer) Math.floor(lastQuarterIndex / 4.0) + 1;

            // The quarters (and so the years) are split from the Installment Base Amount; the year's Equipment / Travel / WOHI amounts are
            // added on top below. A proposal without a recorded base falls back to the Total Approved Amount.
            Decimal baseAmount = prop.Installment_Base_Amount__c == null ? prop.Total_Approved_Amount__c : prop.Installment_Base_Amount__c;
            // Old: Decimal perQuarter = (prop.Total_Approved_Amount__c / grantQuarters).setScale(2);
            Decimal perQuarter = (baseAmount / grantQuarters).setScale(2);
            Decimal allocated = 0;
            Map<String, List<Decimal>> extraHeads = headsByProposal.get(prop.Id);
            // Head Wise Yearly Installment Amount of Year N = Expense Detail Approved Year N over all Budget Heads (Years 1 to 5; Year 6 = 0).
            // Each quarter of the year gets an equal share of it over the year's in-grant quarters (the last takes the rounding remainder).
            List<Decimal> headWiseYears = yearTotalsByProposal.get(prop.Id);

            // Release schedule from the Cycle Type: N releases a year for the whole grant, counted from the grant start.
            Integer perYear = RELEASES_PER_YEAR.containsKey(ys.Cycle_Type__c) ? RELEASES_PER_YEAR.get(ys.Cycle_Type__c) : QUARTERS_PER_YEAR;
            Integer releaseCount = perYear * years;
            Integer stepMonths = 12 / perYear;
            Decimal perRelease = (prop.Total_Approved_Amount__c / releaseCount).setScale(2);
            Decimal scheduledSoFar = 0;
            Map<Integer, Decimal> scheduledByQuarter = new Map<Integer, Decimal>();
            Map<Integer, Date> dueByQuarter = new Map<Integer, Date>();
            for (Integer k = 0; k < releaseCount; k++) {
                Date releaseDate = grantStart.addMonths(k * stepMonths);
                // The last release takes the rounding remainder.
                Decimal releaseAmount = k == releaseCount - 1 ? prop.Total_Approved_Amount__c - scheduledSoFar : perRelease;
                scheduledSoFar += releaseAmount;
                Integer monthsFromYearStart = (releaseDate.year() - firstYearStart.year()) * 12 + releaseDate.month() - firstYearStart.month();
                Integer quarterIndex = (Integer) Math.floor(monthsFromYearStart / 3.0);
                quarterIndex = Math.min(Math.max(quarterIndex, firstQuarterIndex), lastQuarterIndex);
                scheduledByQuarter.put(quarterIndex, (scheduledByQuarter.containsKey(quarterIndex) ? scheduledByQuarter.get(quarterIndex) : 0) + releaseAmount);
                if (!dueByQuarter.containsKey(quarterIndex)) {
                    dueByQuarter.put(quarterIndex, releaseDate);
                }
            }

            for (Integer f = 0; f < yearCount; f++) {
                Date yearStart = firstYearStart.addYears(f);
                List<QuarterPlan> plans = new List<QuarterPlan>();
                Decimal yearAmount = 0;
                Decimal yearBase = 0;
                Decimal yearHeadWise = HeadWiseInstallmentService.yearAmount(headWiseYears, f + 1);
                Decimal headWiseAllocated = 0;
                // APA Year N goes to Yearly Installment Year N (N = f + 1; the APA has Years 1 to 5, later years add nothing).
                Integer yearNumber = f + 1;
                // Old: apaYearAmount(coordinator, 'Equipment_Year' / 'Travel_to_Meeting_Cost_Year' / 'WOHI_Allowance_Year', yearNumber)
                Decimal yearEquipment = HeadWiseInstallmentService.headYearAmount(extraHeads, HeadWiseInstallmentService.HEAD_EQUIPMENT, yearNumber);
                Decimal yearTravel = HeadWiseInstallmentService.headYearAmount(extraHeads, HeadWiseInstallmentService.HEAD_TRAVEL, yearNumber);
                Decimal yearWohi = HeadWiseInstallmentService.headYearAmount(extraHeads, HeadWiseInstallmentService.HEAD_WOHI, yearNumber);
                Decimal yearExtra = yearEquipment + yearTravel + yearWohi;
                // The year's extra is spread equally over its in-grant quarters; the last one takes the rounding remainder.
                Integer grantQuartersInYear = 0;
                for (Integer i = 0; i < QUARTERS_PER_YEAR; i++) {
                    Integer position = f * QUARTERS_PER_YEAR + i;
                    if (position >= firstQuarterIndex && position <= lastQuarterIndex) {
                        grantQuartersInYear++;
                    }
                }
                Decimal extraPerQuarter = grantQuartersInYear == 0 ? 0 : (yearExtra / grantQuartersInYear).setScale(2);
                Decimal extraAllocated = 0;
                Integer grantQuartersSeen = 0;
                for (Integer i = 0; i < QUARTERS_PER_YEAR; i++) {
                    Integer index = f * QUARTERS_PER_YEAR + i;
                    QuarterPlan plan = new QuarterPlan();
                    plan.position = i + 1;
                    plan.inGrant = index >= firstQuarterIndex && index <= lastQuarterIndex;
                    plan.amount = 0;
                    plan.headWiseAmount = 0;
                    if (plan.inGrant) {
                        // New quarter amount: this quarter's share of the year's Head Wise amount over the year's in-grant quarters.
                        Integer inGrantSoFar = grantQuartersSeen + 1;
                        plan.headWiseAmount = inGrantSoFar == grantQuartersInYear
                            ? yearHeadWise - headWiseAllocated
                            : (yearHeadWise / grantQuartersInYear).setScale(2);
                        headWiseAllocated += plan.headWiseAmount;
                        // Last quarter of the grant absorbs the rounding remainder.
                        // Old: plan.amount = index == lastQuarterIndex ? prop.Total_Approved_Amount__c - allocated : perQuarter;
                        plan.amount = index == lastQuarterIndex ? baseAmount - allocated : perQuarter;
                        allocated += plan.amount;
                        yearBase += plan.amount;
                        grantQuartersSeen++;
                        Decimal extraShare = grantQuartersSeen == grantQuartersInYear ? yearExtra - extraAllocated : extraPerQuarter;
                        extraAllocated += extraShare;
                        plan.amount += extraShare;
                        yearAmount += plan.amount;
                        plan.installmentDate = index == firstQuarterIndex ? grantStart : yearStart.addMonths(3 * i);
                        plan.scheduled = scheduledByQuarter.containsKey(index) ? scheduledByQuarter.get(index) : 0;
                        plan.dueDate = dueByQuarter.get(index);
                    }
                    plans.add(plan);
                }
                yearlyToInsert.add(new Yearly_Installments__c(
                    Proposal__c = prop.Id,
                    Year_Number__c = f + 1,
                    Amount_Approved__c = yearAmount,
                    Base_Installment_Amount__c = yearBase,
                    Equipment_Amount__c = yearEquipment,
                    Travel_to_Meeting_Amount__c = yearTravel,
                    WOHI_Allowance_Amount__c = yearWohi,
                    Head_Wise_Yearly_Installment_Amount__c = yearHeadWise,
                    Yearly_Installment_Start_Date__c = yearStart,
                    Yearly_Installment_End_Date__c = yearStart.addYears(1).addDays(-1),
                    // The first year is the Active year at award (it holds the Active quarter); it moves on when the year's last
                    // quarter is approved (ProposalExpenseReportController).
                    Active_Status__c = f == 0
                ));
                plansPerYear.add(plans);
            }
        }
        if (yearlyToInsert.isEmpty()) {
            return;
        }
        // Head Wise Yearly Installment Amount: total of Approved Year N over all Expense Detail Budget Heads (additional, nothing else changes)
        HeadWiseInstallmentService.applyTo(yearlyToInsert);
        insert yearlyToInsert;

        List<Quarter__c> quarters = new List<Quarter__c>();
        // Parallel to quarters: the installment date, null when the quarter is outside the grant.
        List<Date> installmentDates = new List<Date>();
        for (Integer idx = 0; idx < yearlyToInsert.size(); idx++) {
            Yearly_Installments__c yi = yearlyToInsert[idx];
            String fyLabel = financialYearLabel(yi.Yearly_Installment_Start_Date__c, fyStartMonth);
            for (QuarterPlan plan : plansPerYear[idx]) {
                Date periodStart = yi.Yearly_Installment_Start_Date__c.addMonths(3 * (plan.position - 1));
                quarters.add(new Quarter__c(
                    Yearly_Installment__c = yi.Id,
                    Proposal__c = yi.Proposal__c,
                    Quarter_Number__c = plan.position,
                    FY_Quarter__c = 'Q' + plan.position,
                    Financial_Year__c = fyLabel,
                    Period_Start_Date__c = periodStart,
                    Period_End_Date__c = periodStart.addMonths(3).addDays(-1),
                    // Old: Approved_Amount__c = plan.amount,  (Installment Base Amount per quarter + the year's Equipment / Travel / WOHI share)
                    Approved_Amount__c = plan.headWiseAmount,
                    Scheduled_Release_Amount__c = plan.inGrant ? plan.scheduled : null,
                    Release_Due_Date__c = plan.dueDate,
                    In_Grant_Period__c = plan.inGrant,
                    // Active = the quarter that contains today (the current quarter at award); every other quarter is
                    // De-Active. Nothing flips it afterwards: it is maintained by hand.
                    Status__c = plan.inGrant && periodStart <= Date.today() && periodStart.addMonths(3).addDays(-1) >= Date.today()
                        ? 'Active' : 'De-Active'
                ));
                installmentDates.add(plan.installmentDate);
            }
        }
        insert quarters;

        // No Installment__c records any more (Payments__c is a child of Quarter__c). Old code kept for reference:
        /*
        List<Installment__c> installments = new List<Installment__c>();
        for (Integer i = 0; i < quarters.size(); i++) {
            if (installmentDates[i] == null) {
                continue;
            }
            installments.add(new Installment__c(
                Quarter__c = quarters[i].Id,
                Installment_Amount__c = quarters[i].Approved_Amount__c,
                Installment_Date__c = installmentDates[i],
                Next_Installment_Date__c = quarters[i].Period_End_Date__c.addDays(1)
            ));
        }
        insert installments;
        */
    }
}