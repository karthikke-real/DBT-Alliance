// Rolls Training_Budget__c.Total_Cost__c up to the parent Applicant_Proposal_Association__c, split by
// Training Type and Year of Grant:
//   Training_Type__c = 'Internship'       , Year_of_Grant__c = N  ->  Internship_Training_Cost_Year_N__c
//   Training_Type__c = 'Faculty Training' , Year_of_Grant__c = N  ->  Faculty_Training_Cost_Year_N__c
// (N = 1..5). Called from TrainingBudgetTrigger on every insert / update / delete / undelete, so the
// ten fields always equal the sum of the matching Training Budget rows (0 when there are none).
// The target fields are plain Currency fields (a Roll-Up Summary cannot be created over a Currency
// field of the same name), hence the trigger.
public without sharing class TrainingBudgetRollupHandler {

    private static final Map<String, String> FIELD_PREFIX_BY_TYPE = new Map<String, String>{
        'Internship' => 'Internship_Training_Cost_Year_',
        'Faculty Training' => 'Faculty_Training_Cost_Year_'
    };
    private static final List<String> YEARS = new List<String>{ '1', '2', '3', '4', '5' };

    // Entry point for the trigger: the parents of every row that was inserted, changed, deleted or undeleted.
    public static void recalculateFor(List<Training_Budget__c> newRows, List<Training_Budget__c> oldRows) {
        Set<Id> apaIds = new Set<Id>();
        for (List<Training_Budget__c> rows : new List<List<Training_Budget__c>>{ newRows, oldRows }) {
            if (rows == null) {
                continue;
            }
            for (Training_Budget__c row : rows) {
                if (row.Applicant_Proposal_Association__c != null) {
                    apaIds.add(row.Applicant_Proposal_Association__c);
                }
            }
        }
        recalculate(apaIds);
    }

    public static void recalculate(Set<Id> apaIds) {
        if (apaIds == null || apaIds.isEmpty()) {
            return;
        }

        // all ten totals start at 0 for every parent, then the matching rows are added in
        Map<Id, Map<String, Decimal>> totalsByApa = new Map<Id, Map<String, Decimal>>();
        for (Id apaId : apaIds) {
            Map<String, Decimal> totals = new Map<String, Decimal>();
            for (String prefix : FIELD_PREFIX_BY_TYPE.values()) {
                for (String year : YEARS) {
                    totals.put(prefix + year + '__c', 0);
                }
            }
            totalsByApa.put(apaId, totals);
        }
        for (Training_Budget__c row : [
            SELECT Applicant_Proposal_Association__c, Training_Type__c, Year_of_Grant__c, Total_Cost__c
            FROM Training_Budget__c
            WHERE Applicant_Proposal_Association__c IN :apaIds
        ]) {
            String prefix = FIELD_PREFIX_BY_TYPE.get(row.Training_Type__c);
            if (prefix == null || !YEARS.contains(row.Year_of_Grant__c) || row.Total_Cost__c == null) {
                continue; // no bucket for this type / year, or nothing to add
            }
            Map<String, Decimal> totals = totalsByApa.get(row.Applicant_Proposal_Association__c);
            String fieldName = prefix + row.Year_of_Grant__c + '__c';
            totals.put(fieldName, totals.get(fieldName) + row.Total_Cost__c);
        }

        // only touch the parents whose numbers actually changed
        Map<Id, Applicant_Proposal_Association__c> current = new Map<Id, Applicant_Proposal_Association__c>([
            SELECT Id,
                   Internship_Training_Cost_Year_1__c, Internship_Training_Cost_Year_2__c, Internship_Training_Cost_Year_3__c,
                   Internship_Training_Cost_Year_4__c, Internship_Training_Cost_Year_5__c,
                   Faculty_Training_Cost_Year_1__c, Faculty_Training_Cost_Year_2__c, Faculty_Training_Cost_Year_3__c,
                   Faculty_Training_Cost_Year_4__c, Faculty_Training_Cost_Year_5__c
            FROM Applicant_Proposal_Association__c
            WHERE Id IN :apaIds
        ]);
        List<Applicant_Proposal_Association__c> updates = new List<Applicant_Proposal_Association__c>();
        for (Id apaId : current.keySet()) {
            Applicant_Proposal_Association__c apa = current.get(apaId);
            Applicant_Proposal_Association__c change = new Applicant_Proposal_Association__c(Id = apaId);
            Boolean changed = false;
            for (String fieldName : totalsByApa.get(apaId).keySet()) {
                Decimal newValue = totalsByApa.get(apaId).get(fieldName);
                Decimal oldValue = (Decimal) apa.get(fieldName);
                if (oldValue == null || oldValue != newValue) {
                    change.put(fieldName, newValue);
                    changed = true;
                }
            }
            if (changed) {
                updates.add(change);
            }
        }
        if (!updates.isEmpty()) {
            update updates;
        }
    }
}