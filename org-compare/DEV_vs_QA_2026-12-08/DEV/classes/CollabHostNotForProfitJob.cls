// Fills Applicant_Host_Association__c.Is_the_Host_Instituition_not_for_profit__c for the host associations
// created by CollaborativeHostAssociationCreator, from the Answer__c of the Team Lead PI's
// Eligibility_Response__c whose question is "Is the Host Institution not-for-profit?".
// Runs as a queueable because the responses are inserted just after the Applicant Proposal Association
// (same request) - by the time this runs they exist. No answer -> the field stays blank.
public without sharing class CollabHostNotForProfitJob implements Queueable {
    private static final String QUESTION_TEXT = 'Is the Host Institution not-for-profit?';

    // Applicant_Proposal_Association__c Id -> the Applicant_Host_Association__c created for it
    private Map<Id, Id> hostAssociationByApa;

    public CollabHostNotForProfitJob(Map<Id, Id> hostAssociationByApa) {
        this.hostAssociationByApa = hostAssociationByApa;
    }

    public void execute(QueueableContext context) {
        if (hostAssociationByApa == null || hostAssociationByApa.isEmpty()) {
            return;
        }

        // Question_Text__c and Answer__c are long-text fields, which SOQL cannot filter on - read the
        // responses of these associations and match the question text here.
        Map<Id, String> answerByApa = new Map<Id, String>();
        for (Eligibility_Response__c response : [
            SELECT Applicant_Proposal_Association__c, Answer__c, Eligibility_Question__r.Question_Text__c
            FROM Eligibility_Response__c
            WHERE Applicant_Proposal_Association__c IN :hostAssociationByApa.keySet()
            ORDER BY CreatedDate ASC
        ]) {
            String question = response.Eligibility_Question__r == null ? null : response.Eligibility_Question__r.Question_Text__c;
            if (question != null && question.trim().equalsIgnoreCase(QUESTION_TEXT) && String.isNotBlank(response.Answer__c)) {
                answerByApa.put(response.Applicant_Proposal_Association__c, response.Answer__c.trim());
            }
        }

        List<Applicant_Host_Association__c> updates = new List<Applicant_Host_Association__c>();
        for (Id apaId : answerByApa.keySet()) {
            String answer = answerByApa.get(apaId);
            // The field is a Yes / No picklist - only a Yes / No answer can be stored.
            String value = answer.equalsIgnoreCase('Yes') ? 'Yes' : (answer.equalsIgnoreCase('No') ? 'No' : null);
            if (value != null) {
                updates.add(new Applicant_Host_Association__c(
                    Id = hostAssociationByApa.get(apaId),
                    Is_the_Host_Instituition_not_for_profit__c = value
                ));
            }
        }
        if (!updates.isEmpty()) {
            update updates;
        }
    }
}