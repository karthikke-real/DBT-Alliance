public with sharing class AddRCQuestionItemsController {

    @AuraEnabled
    public static Yearly_Schemes__c getYearlySchemeInfo(Id recordId) {
        List<Yearly_Schemes__c> results = [SELECT Id, Name, Scheme_Items__c, Scheme_Items__r.Name FROM Yearly_Schemes__c WHERE Id = :recordId];
        if (results.isEmpty()) {
            throw new AuraHandledException('Yearly Scheme not found for Id: ' + recordId);
        }
        return results[0];
    }

    // Active Peer Reviewer & Committee Questions tied to the Sub-Scheme on this Yearly Scheme.
    @AuraEnabled
    public static List<Peer_Reviewers_Committee_Questions__c> getQuestionsBySchemeItem(Id schemeItemId) {
        if (schemeItemId == null) {
            return new List<Peer_Reviewers_Committee_Questions__c>();
        }
        return [
            SELECT Id, Name, Question__c, Required__c, Section_Name__c, Section_Number__c, Status__c, Type__c, Sub_Scheme__c
            FROM Peer_Reviewers_Committee_Questions__c
            WHERE Sub_Scheme__c = :schemeItemId AND Status__c = 'Active'
            ORDER BY Section_Number__c, Section_Name__c
        ];
    }

    @AuraEnabled
    public static Integer saveQuestionItems(List<Peer_Reviewer_Committee_Question_Items__c> questionItemRecords) {
        try {
            if (questionItemRecords == null || questionItemRecords.isEmpty()) {
                throw new AuraHandledException('No questions were selected.');
            }

            List<Peer_Reviewer_Committee_Question_Items__c> newRecords = new List<Peer_Reviewer_Committee_Question_Items__c>();
            for (Peer_Reviewer_Committee_Question_Items__c src : questionItemRecords) {
                Peer_Reviewer_Committee_Question_Items__c rec = new Peer_Reviewer_Committee_Question_Items__c();
                rec.Name = src.Name;
                rec.Question__c = src.Question__c;
                rec.Required__c = src.Required__c;
                rec.Section_Name__c = src.Section_Name__c;
                rec.Section_Number__c = src.Section_Number__c;
                rec.Status__c = src.Status__c;
                rec.Type__c = src.Type__c;
                rec.Sub_Scheme__c = src.Sub_Scheme__c;
                newRecords.add(rec);
            }
            insert newRecords;
            return newRecords.size();
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            throw new AuraHandledException('Unable to save Peer Reviewer & Committee Question Items. Please contact your administrator if the problem persists.');
        }
    }
}