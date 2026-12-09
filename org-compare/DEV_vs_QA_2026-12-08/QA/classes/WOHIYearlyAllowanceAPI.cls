/*
 * WOHIYearlyAllowanceAPI
 * -----------------------------------------------------------------------
 * REST API: given a Proposal Id, works out how many days/months of WOHI
 * travel fall into each of the fellowship's 5 "Years", so the React Budget
 * page's WOHI Allowance tab can scale the Sustenance/Domestic monthly caps
 * correctly - instead of the old approach of relying on a manually-picked
 * Year__c picklist on each visit (which is no longer even shown in the UI).
 *
 * How "Year" is defined:
 *   - A "Financial Year" always runs from Start_Month__c/Start_Day__c of one
 *     calendar year to the day before the same Month/Day the next calendar
 *     year - e.g. Month=3, Day=1 -> 1 March to 28/29 February. This rule is
 *     stored in Financial_Year_Rule__mdt (Custom Metadata), NOT hardcoded,
 *     so it can be changed later without an Apex deploy.
 *   - "Year 1" of the fellowship = whichever Financial Year contains the
 *     Proposal's Yearly_Scheme__r.Round_Start_Date__c. Year 2/3/4/5 are the
 *     4 Financial Years that follow it.
 *
 * Data path (exactly as specified):
 *   Proposal__c
 *     -> Yearly_Scheme__r.Round_Start_Date__c / Round_End_Date__c (Year 1-5 boundaries)
 *     -> Applicant_Proposal_Association__c where Is_Coordinator__c = true (the Coordinator's APA)
 *        -> WOHI_Collaboration__c records (Applicant_Proposal_Association__c lookup)
 *           -> WOHI_Collaborator_Visit__c children (Start_Date__c / End_Date__c / Travel_type__c)
 *
 * A visit that spans across a Financial Year boundary is split: each portion
 * (day range) is counted against its own Financial Year only, using that
 * Financial Year's own days -> months conversion - never pooled across years.
 *
 * Call: GET /services/apexrest/WOHIYearlyAllowance/get/?proposalId=<Id>
 * -----------------------------------------------------------------------
 */
@RestResource(urlMapping='/WOHIYearlyAllowance/get/*')
global without sharing class WOHIYearlyAllowanceAPI {

    // How many fellowship "Years" the allowance grid has (Year 1 .. Year 5).
    private static final Integer NUMBER_OF_YEARS = 5;

    @HttpGet
    global static WOHIYearlyAllowanceResponse getYearlyAllowance() {
        WOHIYearlyAllowanceResponse response = new WOHIYearlyAllowanceResponse();

        try {
            RestRequest req = RestContext.request;
            String proposalId = req.params.get('proposalId');

            if (String.isBlank(proposalId)) {
                response.success = false;
                response.message = 'proposalId is required.';
                return response;
            }

            // Optional: ?travelType=Domestic or ?travelType=International restricts the
            // calculation to just that Travel_type__c - only visits of that type are queried,
            // so the OTHER type's days/months/allowance simply come back as 0 in every year
            // (the response shape is unchanged either way). Omitting it (the default) returns
            // both types, exactly as before this parameter existed.
            String travelTypeFilter = req.params.get('travelType');
            if (String.isNotBlank(travelTypeFilter)
                && travelTypeFilter != 'Domestic'
                && travelTypeFilter != 'International') {
                response.success = false;
                response.message = 'travelType, if provided, must be either "Domestic" or "International".';
                return response;
            }

            // -----------------------------------------------------------
            // STEP 1: Proposal -> Yearly Scheme -> Round Start/End Date.
            // These two dates anchor Year 1 (and sanity-bound Year 5).
            // -----------------------------------------------------------
            List<Proposal__c> proposals = [
                SELECT Id, Yearly_Scheme__c,
                       Yearly_Scheme__r.Round_Start_Date__c,
                       Yearly_Scheme__r.Round_End_Date__c,
                       Yearly_Scheme__r.Domestic_WOHI_Allowance__c,
                       Yearly_Scheme__r.Sustenance_WOHI_Allowance__c
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];
            if (proposals.isEmpty()) {
                response.success = false;
                response.message = 'Proposal not found for the given proposalId.';
                return response;
            }
            Proposal__c proposal = proposals[0];

            if (proposal.Yearly_Scheme__c == null || proposal.Yearly_Scheme__r.Round_Start_Date__c == null) {
                response.success = false;
                response.message = 'Proposal has no Yearly Scheme, or that Yearly Scheme has no Round Start Date - cannot anchor Year 1.';
                return response;
            }
            Date roundStartDate = proposal.Yearly_Scheme__r.Round_Start_Date__c.date();
            Date roundEndDate = proposal.Yearly_Scheme__r.Round_End_Date__c != null
                ? proposal.Yearly_Scheme__r.Round_End_Date__c.date()
                : null;

            // Monthly rates for this Scheme - ₹ per month, applied as (months × rate). A scheme
            // with no rate configured yet gets 0 (no allowance computed), rather than erroring out.
            Decimal domesticMonthlyRate = proposal.Yearly_Scheme__r.Domestic_WOHI_Allowance__c != null
                ? proposal.Yearly_Scheme__r.Domestic_WOHI_Allowance__c
                : 0;
            Decimal internationalMonthlyRate = proposal.Yearly_Scheme__r.Sustenance_WOHI_Allowance__c != null
                ? proposal.Yearly_Scheme__r.Sustenance_WOHI_Allowance__c
                : 0;

            // -----------------------------------------------------------
            // STEP 2: Financial Year Rule (Custom Metadata) - which month/day
            // a Financial Year starts on, and the days -> months divisor.
            // Only one active record is expected; take the first if several.
            // -----------------------------------------------------------
            List<Financial_Year_Rule__mdt> rules = [
                SELECT Start_Month__c, Start_Day__c, Days_Per_Month__c
                FROM Financial_Year_Rule__mdt
                LIMIT 1
            ];
            if (rules.isEmpty()) {
                response.success = false;
                response.message = 'Financial_Year_Rule__mdt is not configured.';
                return response;
            }
            Integer fyStartMonth = Integer.valueOf(rules[0].Start_Month__c);
            Integer fyStartDay = Integer.valueOf(rules[0].Start_Day__c);
            Decimal daysPerMonth = rules[0].Days_Per_Month__c;

            // -----------------------------------------------------------
            // STEP 3: Work out the 5 Financial Year windows (Year 1 .. Year 5),
            // Year 1 being the Financial Year that contains Round_Start_Date__c.
            // -----------------------------------------------------------
            List<FinancialYearWindow> yearWindows = buildYearWindows(roundStartDate, fyStartMonth, fyStartDay);

            // -----------------------------------------------------------
            // STEP 4: The Coordinator's Applicant_Proposal_Association__c on
            // this Proposal (Is_Coordinator__c = true).
            // -----------------------------------------------------------
            List<Applicant_Proposal_Association__c> coordinatorApas = [
                SELECT Id
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c = :proposalId
                AND Is_Coordinator__c = true
                LIMIT 1
            ];
            if (coordinatorApas.isEmpty()) {
                response.success = false;
                response.message = 'No Coordinator (Is_Coordinator__c = true) Applicant Proposal Association found for this Proposal.';
                return response;
            }
            Id coordinatorApaId = coordinatorApas[0].Id;
            response.apaId = coordinatorApaId;
            response.travelTypeFilter = travelTypeFilter;

            // -----------------------------------------------------------
            // STEP 5: WOHI_Collaboration__c records under that APA.
            // -----------------------------------------------------------
            Set<Id> wohiCollaborationIds = new Set<Id>();
            for (WOHI_Collaboration__c collab : [
                SELECT Id
                FROM WOHI_Collaboration__c
                WHERE Applicant_Proposal_Association__c = :coordinatorApaId
            ]) {
                wohiCollaborationIds.add(collab.Id);
            }
            if (wohiCollaborationIds.isEmpty()) {
                response.success = true;
                response.message = 'No WOHI-Collaboration records found for this Proposal - returning empty (zeroed) years.';
                response.financialYearWindows = toWindowWrappers(yearWindows);
                response.yearlyBreakdown = emptyYearlyBreakdown(yearWindows, domesticMonthlyRate, internationalMonthlyRate);
                return response;
            }

            // -----------------------------------------------------------
            // STEP 6: WOHI_Collaborator_Visit__c children (the actual visit
            // date ranges) of every WOHI_Collaboration__c found above - optionally
            // restricted to a single Travel_type__c via the ?travelType= param.
            // -----------------------------------------------------------
            List<WOHI_Collaborator_Visit__c> visits;
            if (String.isNotBlank(travelTypeFilter)) {
                visits = [
                    SELECT Id, Start_Date__c, End_Date__c, Travel_type__c
                    FROM WOHI_Collaborator_Visit__c
                    WHERE WOHI_Collaboration__c IN :wohiCollaborationIds
                    AND Start_Date__c != null
                    AND End_Date__c != null
                    AND Travel_type__c = :travelTypeFilter
                ];
            } else {
                visits = [
                    SELECT Id, Start_Date__c, End_Date__c, Travel_type__c
                    FROM WOHI_Collaborator_Visit__c
                    WHERE WOHI_Collaboration__c IN :wohiCollaborationIds
                    AND Start_Date__c != null
                    AND End_Date__c != null
                ];
            }

            // -----------------------------------------------------------
            // STEP 7: Split every visit's day range across the Financial Year
            // windows it touches, and accumulate days/months per Year, kept
            // separate by Travel_type__c (Domestic vs International) since
            // each has its own monthly cap on the Budget page. A visit whose
            // date range falls outside Year 1-5 entirely (before Year 1
            // starts, or after Year 5 ends) is clamped into the nearest edge
            // Year rather than silently dropped, and flagged in the response.
            // -----------------------------------------------------------
            List<YearTotal> yearTotals = new List<YearTotal>();
            for (Integer i = 0; i < NUMBER_OF_YEARS; i++) {
                yearTotals.add(new YearTotal(i + 1));
            }
            List<String> warnings = new List<String>();

            for (WOHI_Collaborator_Visit__c visit : visits) {
                if (visit.End_Date__c < visit.Start_Date__c) {
                    warnings.add('Skipped visit ' + visit.Id + ' - End_Date__c is before Start_Date__c.');
                    continue;
                }
                splitVisitAcrossYears(visit, yearWindows, yearTotals, daysPerMonth, warnings);
            }

            // -----------------------------------------------------------
            // STEP 8: Build the response.
            // -----------------------------------------------------------
            response.success = true;
            response.message = 'OK';
            response.proposalId = proposalId;
            response.roundStartDate = roundStartDate;
            response.roundEndDate = roundEndDate;
            response.financialYearWindows = toWindowWrappers(yearWindows);
            response.yearlyBreakdown = new List<YearlyBreakdownWrapper>();
            for (YearTotal yt : yearTotals) {
                response.yearlyBreakdown.add(yt.toWrapper(domesticMonthlyRate, internationalMonthlyRate));
            }
            response.warnings = warnings;

        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error calculating WOHI yearly allowance: ' + ex.getMessage();
        }

        return response;
    }

    // =================================================================
    // Builds the 5 Financial Year windows. Year 1's window is the
    // Financial Year that CONTAINS roundStartDate - which is the window
    // [fyStart, fyStart.addYears(1) - 1 day] where fyStart is either the
    // Start_Month__c/Start_Day__c date in roundStartDate's own calendar
    // year (if roundStartDate falls on/after it), or that same Month/Day
    // one calendar year earlier (if roundStartDate falls before it).
    // Year 2 = the window right after Year 1, and so on through Year 5.
    // =================================================================
    private static List<FinancialYearWindow> buildYearWindows(Date roundStartDate, Integer fyStartMonth, Integer fyStartDay) {
        Date candidateFyStartSameYear = Date.newInstance(roundStartDate.year(), fyStartMonth, fyStartDay);
        Date year1Start = (roundStartDate >= candidateFyStartSameYear)
            ? candidateFyStartSameYear
            : candidateFyStartSameYear.addYears(-1);

        List<FinancialYearWindow> windows = new List<FinancialYearWindow>();
        for (Integer i = 0; i < NUMBER_OF_YEARS; i++) {
            Date yearStart = year1Start.addYears(i);
            Date yearEnd = year1Start.addYears(i + 1).addDays(-1); // inclusive end
            windows.add(new FinancialYearWindow(i + 1, yearStart, yearEnd));
        }
        return windows;
    }

    // =================================================================
    // Splits one visit's [Start_Date__c, End_Date__c] range across however
    // many of the 5 Financial Year windows it overlaps, adding the day
    // count (and its days/daysPerMonth month equivalent) of each overlapping
    // segment into that Year's running total for the visit's Travel_type__c.
    // A visit entirely before Year 1 or entirely after Year 5 is clamped
    // into Year 1 / Year 5 respectively (and flagged in `warnings`) so its
    // days are never silently lost from the total.
    // =================================================================
    private static void splitVisitAcrossYears(
        WOHI_Collaborator_Visit__c visit,
        List<FinancialYearWindow> yearWindows,
        List<YearTotal> yearTotals,
        Decimal daysPerMonth,
        List<String> warnings
    ) {
        Date visitStart = visit.Start_Date__c;
        Date visitEnd = visit.End_Date__c;
        Boolean isDomestic = visit.Travel_type__c == 'Domestic';

        FinancialYearWindow firstWindow = yearWindows[0];
        FinancialYearWindow lastWindow = yearWindows[yearWindows.size() - 1];

        if (visitEnd < firstWindow.startDate) {
            warnings.add('Visit ' + visit.Id + ' ends before Year 1 starts - clamped entirely into Year 1.');
            addSegment(yearTotals, 1, isDomestic, daysBetweenInclusive(visitStart, visitEnd), daysPerMonth);
            return;
        }
        if (visitStart > lastWindow.endDate) {
            warnings.add('Visit ' + visit.Id + ' starts after Year 5 ends - clamped entirely into Year 5.');
            addSegment(yearTotals, 5, isDomestic, daysBetweenInclusive(visitStart, visitEnd), daysPerMonth);
            return;
        }

        // Walk the visit's range one Financial Year window at a time, clipping
        // the visit's own [start, end] to each window it overlaps.
        for (FinancialYearWindow window : yearWindows) {
            Date segmentStart = (visitStart > window.startDate) ? visitStart : window.startDate;
            Date segmentEnd = (visitEnd < window.endDate) ? visitEnd : window.endDate;
            if (segmentStart > segmentEnd) {
                continue; // this visit does not touch this particular Year's window
            }
            Integer days = daysBetweenInclusive(segmentStart, segmentEnd);
            addSegment(yearTotals, window.yearNumber, isDomestic, days, daysPerMonth);
        }
    }

    private static void addSegment(List<YearTotal> yearTotals, Integer yearNumber, Boolean isDomestic, Integer days, Decimal daysPerMonth) {
        YearTotal yt = yearTotals[yearNumber - 1];
        Decimal months = Decimal.valueOf(days) / daysPerMonth;
        if (isDomestic) {
            yt.domesticDays += days;
            yt.domesticMonths += months;
        } else {
            yt.internationalDays += days;
            yt.internationalMonths += months;
        }
    }

    // Inclusive day count between two dates (e.g. 1 Mar - 31 Mar = 31 days).
    private static Integer daysBetweenInclusive(Date startDate, Date endDate) {
        return startDate.daysBetween(endDate) + 1;
    }

    private static List<FinancialYearWindowWrapper> toWindowWrappers(List<FinancialYearWindow> windows) {
        List<FinancialYearWindowWrapper> wrappers = new List<FinancialYearWindowWrapper>();
        for (FinancialYearWindow w : windows) {
            wrappers.add(new FinancialYearWindowWrapper(w));
        }
        return wrappers;
    }

    private static List<YearlyBreakdownWrapper> emptyYearlyBreakdown(List<FinancialYearWindow> windows, Decimal domesticMonthlyRate, Decimal internationalMonthlyRate) {
        List<YearlyBreakdownWrapper> result = new List<YearlyBreakdownWrapper>();
        for (FinancialYearWindow w : windows) {
            result.add(new YearTotal(w.yearNumber).toWrapper(domesticMonthlyRate, internationalMonthlyRate));
        }
        return result;
    }

    // =================================================================
    // Internal (non-@AuraEnabled/non-serialized) working classes.
    // =================================================================

    private class FinancialYearWindow {
        Integer yearNumber;
        Date startDate;
        Date endDate;
        FinancialYearWindow(Integer yearNumber, Date startDate, Date endDate) {
            this.yearNumber = yearNumber;
            this.startDate = startDate;
            this.endDate = endDate;
        }
    }

    // Running totals for one Year, split by Travel_type__c.
    private class YearTotal {
        Integer yearNumber;
        Integer domesticDays = 0;
        Integer internationalDays = 0;
        Decimal domesticMonths = 0;
        Decimal internationalMonths = 0;

        YearTotal(Integer yearNumber) {
            this.yearNumber = yearNumber;
        }

        // Converts the raw day/month totals into the response shape: one entry per
        // Travel_type__c (Domestic, International - always both, even when a type has no days
        // this Year, so the caller can rely on a consistent 2-entry array), each carrying its
        // own ₹ allowance as (months × that type's Scheme-level monthly rate) - the SAME months
        // figure shown alongside it, so allowance always equals months × monthlyRate exactly.
        YearlyBreakdownWrapper toWrapper(Decimal domesticMonthlyRate, Decimal internationalMonthlyRate) {
            YearlyBreakdownWrapper wrapper = new YearlyBreakdownWrapper();
            wrapper.year = yearNumber;

            TravelTypeBreakdownWrapper domesticEntry = new TravelTypeBreakdownWrapper();
            domesticEntry.travelType = 'Domestic';
            domesticEntry.days = domesticDays;
            domesticEntry.months = domesticMonths.setScale(2);
            domesticEntry.allowance = (domesticMonths * domesticMonthlyRate).setScale(2);

            TravelTypeBreakdownWrapper internationalEntry = new TravelTypeBreakdownWrapper();
            internationalEntry.travelType = 'International';
            internationalEntry.days = internationalDays;
            internationalEntry.months = internationalMonths.setScale(2);
            internationalEntry.allowance = (internationalMonths * internationalMonthlyRate).setScale(2);

            wrapper.breakdown = new List<TravelTypeBreakdownWrapper>{ domesticEntry, internationalEntry };
            wrapper.totalAllowance = (domesticEntry.allowance + internationalEntry.allowance).setScale(2);
            return wrapper;
        }
    }

    // =================================================================
    // Response wrappers (serialized to JSON for the Postman caller).
    // =================================================================

    global class WOHIYearlyAllowanceResponse {
        global Boolean success;
        global String message;
        global Id proposalId;
        global Id apaId;
        // Echoes the ?travelType= param back (null when it was omitted, meaning "both types").
        global String travelTypeFilter;
        global Date roundStartDate;
        global Date roundEndDate;
        global List<FinancialYearWindowWrapper> financialYearWindows;
        global List<YearlyBreakdownWrapper> yearlyBreakdown;
        global List<String> warnings;
    }

    global class FinancialYearWindowWrapper {
        global Integer year;
        global Date startDate;
        global Date endDate;
        FinancialYearWindowWrapper(FinancialYearWindow window) {
            this.year = window.yearNumber;
            this.startDate = window.startDate;
            this.endDate = window.endDate;
        }
    }

    // One year's full breakdown: a `breakdown` entry per Travel_type__c (Domestic uses
    // Yearly_Scheme__r.Domestic_WOHI_Allowance__c as its ₹/month rate, International uses
    // Sustenance_WOHI_Allowance__c), plus totalAllowance = the sum across both entries - all
    // ready to render directly on the Budget UI, no further math needed there.
    global class YearlyBreakdownWrapper {
        global Integer year;
        global List<TravelTypeBreakdownWrapper> breakdown;
        global Decimal totalAllowance;
    }

    // One Travel_type__c's figures for a Year: travelType carries the literal
    // WOHI_Collaborator_Visit__c.Travel_type__c value ("Domestic" or "International") this
    // entry represents, so the caller can tell the two entries apart without relying on array
    // order. allowance = months × that type's Scheme-level monthly rate.
    global class TravelTypeBreakdownWrapper {
        global String travelType;
        global Integer days;
        global Decimal months;
        global Decimal allowance;
    }
}