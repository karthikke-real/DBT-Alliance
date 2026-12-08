/**
 * Inserts the finance workflow Tasks without duplicates: a Task is skipped when the same owner already has an OPEN Task with
 * the same Subject on the same record, so a repeated save (or a second batch of installments) does not pile up Tasks.
 * Used by ProposalAwardFinanceHandler and YearlyInstallmentFinanceHandler.
 */
public without sharing class FinanceTaskHelper {

    // days from the status change until the Task is due
    public static final Integer DUE_DAYS = 3;

    public static void insertIfNotOpen(List<Task> tasks) {
        if (tasks == null || tasks.isEmpty()) {
            return;
        }
        Set<Id> whatIds = new Set<Id>();
        Set<Id> ownerIds = new Set<Id>();
        Set<String> subjects = new Set<String>();
        for (Task t : tasks) {
            whatIds.add(t.WhatId);
            ownerIds.add(t.OwnerId);
            subjects.add(t.Subject);
        }
        Set<String> openKeys = new Set<String>();
        for (Task open : [
            SELECT WhatId, OwnerId, Subject
            FROM Task
            WHERE WhatId IN :whatIds AND OwnerId IN :ownerIds AND Subject IN :subjects AND IsClosed = false
        ]) {
            openKeys.add(key(open));
        }
        List<Task> toInsert = new List<Task>();
        for (Task t : tasks) {
            if (openKeys.add(key(t))) { // also drops duplicates inside this batch
                toInsert.add(t);
            }
        }
        if (!toInsert.isEmpty()) {
            insert toInsert;
        }
    }

    private static String key(Task t) {
        return t.WhatId + '|' + t.OwnerId + '|' + t.Subject;
    }
}