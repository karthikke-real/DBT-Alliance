/**
 * Read backing for the "All Interviews" popup (Committee Pack sub-tab, Fellowship and Collaborative) -
 * lists every Interview__c scheduled for a proposal, most recent first, so a reschedule history
 * stays visible instead of only the latest row.
 */
public with sharing class InterviewHistoryController {

    // Not cacheable: the popup re-reads this straight after a reschedule or cancel.
    @AuraEnabled
    public static List<InterviewRowWrapper> getInterviews(Id proposalId) {
        List<InterviewRowWrapper> rows = new List<InterviewRowWrapper>();
        if (proposalId == null) {
            return rows;
        }

        for (Interview__c interview : [
            SELECT Id, Status__c, Start_Date_Time__c, End_Date_Time__c, Venue__c, Online__c,
                   Street__c, City__c, State__c, Postal_Code__c, Country__c
            FROM Interview__c
            WHERE Proposal__c = :proposalId
            ORDER BY CreatedDate DESC
        ]) {
            InterviewRowWrapper w = new InterviewRowWrapper();
            w.id = interview.Id;
            w.status = interview.Status__c;
            w.startDateTime = interview.Start_Date_Time__c;
            w.endDateTime = interview.End_Date_Time__c;
            w.venue = interview.Venue__c;
            w.online = interview.Online__c;
            w.street = interview.Street__c;
            w.city = interview.City__c;
            w.state = interview.State__c;
            w.postalCode = interview.Postal_Code__c;
            w.country = interview.Country__c;
            rows.add(w);
        }
        return rows;
    }

    public class InterviewRowWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String status;
        @AuraEnabled public Datetime startDateTime;
        @AuraEnabled public Datetime endDateTime;
        @AuraEnabled public String venue;
        @AuraEnabled public Boolean online;
        @AuraEnabled public String street;
        @AuraEnabled public String city;
        @AuraEnabled public String state;
        @AuraEnabled public String postalCode;
        @AuraEnabled public String country;
    }
}