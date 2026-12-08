public with sharing class CollaborativeEligibilityValidator {
    public class EligibilityException extends Exception {}
    public class Assessment {
        public String assessmentId = EncodingUtil.convertToHex(Crypto.generateAesKey(128));
        public List<Eligibility_Response__c> responses = new List<Eligibility_Response__c>();
        public List<String> issues = new List<String>();
        public Boolean eligible = true;
    }
    public class Answer {
        public String eligibilityQuestionId;
        public String answer;
    }

    private static List<String> values(String text) {
        List<String> result = new List<String>();
        if (text != null) for (String line : text.split('\n')) if (!String.isBlank(line)) result.add(line.trim());
        return result;
    }
    private static void require(Boolean condition, String message) {
        if (!condition) throw new EligibilityException(message);
    }

    private static String displayDate(Date value) {
        return value == null ? '' : String.valueOf(value.day()).leftPad(2, '0') + '/' + String.valueOf(value.month()).leftPad(2, '0') + '/' + value.year();
    }
    private static String displayNumber(Decimal value) {
        if (value == null) return '';
        String result = String.valueOf(value);
        if (result.contains('.')) {
            while (result.endsWith('0')) result = result.substring(0, result.length() - 1);
            if (result.endsWith('.')) result = result.substring(0, result.length() - 1);
        }
        return result;
    }
    private static String eligibilityMessage(Eligibility_Question__c question, Date threshold, String fallback) {
        if (String.isBlank(question.Eligibility_Error_Message__c)) return fallback;
        String result = question.Eligibility_Error_Message__c.trim();
        return result.replace('{{minimum}}', displayNumber(question.Minimum_Value__c))
            .replace('{{maximum}}', displayNumber(question.Maximum_Value__c))
            .replace('{{date}}', displayDate(threshold))
            .replace('{{referenceDate}}', displayDate(question.Reference_Date__c))
            .replace('{{offsetMonths}}', displayNumber(question.Offset_Months__c == null ? 0 : question.Offset_Months__c))
            .replace('{{allowedValues}}', String.join(values(question.Allowed_Values__c), ', '));
    }

    // Always derive the PI role on the server; never accept an actor role or
    // Passed/configuration snapshot from the browser. New applicants are leads.
    public static List<Eligibility_Response__c> evaluate(Id yearlySchemeId, List<Answer> answers) {
        return evaluateForRole(yearlySchemeId, answers, 'Team Lead PI');
    }

    // Callers must derive the role from the saved APA, never the request body.
    public static List<Eligibility_Response__c> evaluateForRole(Id yearlySchemeId, List<Answer> answers, String role) {
        Assessment result = assessForRole(yearlySchemeId, answers, role);
        require(result.eligible, String.join(result.issues, ' '));
        return result.responses;
    }

    public static Assessment assessForRole(Id yearlySchemeId, List<Answer> answers, String role) {
        Assessment result = new Assessment();
        require(new Set<String>{'Team Lead PI', 'Team PI'}.contains(role), 'Unsupported investigator role.');
        require(answers != null, 'Complete the eligibility popup before starting the application.');
        List<Eligibility_Question__c> configured = [
            SELECT Id, Question_Text__c, Data_Type__c, Applies_To_Role__c, Eligibility_Error_Message__c,
                Minimum_Value__c, Maximum_Value__c, Allowed_Values__c, Picklist_Values__c,
                Reference_Date__c, Offset_Months__c, Display_Order__c
            FROM Eligibility_Question__c WHERE Yearly_Scheme__c = :yearlySchemeId
            ORDER BY Display_Order__c ASC NULLS LAST, Id ASC
        ];
        require(!configured.isEmpty(), 'No eligibility questions are configured for this grant round.');
        Map<Id, String> submitted = new Map<Id, String>();
        for (Answer item : answers) {
            require(item != null && !String.isBlank(item.eligibilityQuestionId), 'Every eligibility answer requires a question ID.');
            Id questionId;
            try { questionId = Id.valueOf(item.eligibilityQuestionId); }
            catch (Exception error) { throw new EligibilityException('Invalid eligibility question ID.'); }
            require(!submitted.containsKey(questionId), 'An eligibility question was answered more than once.');
            require(!String.isBlank(item.answer) && item.answer.length() <= 2000, 'Every eligibility answer is required and must fit within 2000 characters.');
            submitted.put(questionId, item.answer.trim());
        }
        List<Eligibility_Response__c> responses = result.responses;
        for (Eligibility_Question__c q : configured) {
            String appliesTo = String.isBlank(q.Applies_To_Role__c) ? 'All PIs' : q.Applies_To_Role__c;
            require(new Set<String>{'All PIs', 'Team Lead PI', 'Team PI'}.contains(appliesTo), 'An eligibility question has invalid role settings.');
            if (appliesTo != 'All PIs' && appliesTo != role) continue;
            require(!String.isBlank(q.Question_Text__c), 'An eligibility question has no question text.');
            String answer = submitted.get(q.Id);
            require(answer != null, 'Answer every applicable eligibility question before starting the application.');
            String failure = 'Eligibility requirement not met: ' + q.Question_Text__c;
            Boolean passed = true;
            String issue = failure;
            if (q.Data_Type__c == 'Number') {
                require(q.Minimum_Value__c != null || q.Maximum_Value__c != null, 'An eligibility number question has no limits.');
                require(q.Minimum_Value__c == null || q.Maximum_Value__c == null || q.Minimum_Value__c <= q.Maximum_Value__c, 'An eligibility question has invalid number limits.');
                require(Pattern.matches('^-?\\d+(\\.\\d{1,2})?$', answer), failure);
                Decimal numberValue;
                try { numberValue = Decimal.valueOf(answer); }
                catch (Exception error) { throw new EligibilityException(failure); }
                passed = (q.Minimum_Value__c == null || numberValue >= q.Minimum_Value__c)
                    && (q.Maximum_Value__c == null || numberValue <= q.Maximum_Value__c);
                issue = eligibilityMessage(q, null, failure);
            } else if (q.Data_Type__c == 'Date') {
                require(q.Reference_Date__c != null, 'An eligibility date question has no reference date.');
                Decimal offset = q.Offset_Months__c == null ? 0 : q.Offset_Months__c;
                require(offset == offset.setScale(0) && offset.abs() <= 99999, 'An eligibility question has an invalid month offset.');
                Date threshold;
                try { threshold = q.Reference_Date__c.addMonths(offset.intValue()); }
                catch (Exception error) { throw new EligibilityException('Eligibility date configuration is outside the supported range.'); }
                require(Pattern.matches('^\\d{4}-\\d{2}-\\d{2}$', answer), failure);
                Date entered;
                try { entered = Date.valueOf(answer); }
                catch (Exception error) { throw new EligibilityException(failure); }
                String day = String.valueOf(threshold.day()).leftPad(2, '0');
                String month = String.valueOf(threshold.month()).leftPad(2, '0');
                passed = entered > threshold;
                issue = eligibilityMessage(q, threshold, failure + ' Date must be after ' + day + '/' + month + '/' + threshold.year() + '.');
            } else if (q.Data_Type__c == 'Picklist' || q.Data_Type__c == 'Boolean') {
                List<String> choices = q.Data_Type__c == 'Boolean' ? new List<String>{'Yes', 'No'} : values(q.Picklist_Values__c);
                List<String> allowed = values(q.Allowed_Values__c);
                require(!choices.isEmpty() && !allowed.isEmpty() && new Set<String>(choices).size() == choices.size(), 'An eligibility question has invalid answer choices.');
                for (String value : allowed) require(choices.contains(value), 'An eligibility question has invalid accepted answers.');
                require(choices.contains(answer), 'Select an available eligibility answer.');
                passed = allowed.contains(answer);
                issue = eligibilityMessage(q, null, failure);
            } else {
                throw new EligibilityException('An eligibility question has an unsupported data type.');
            }
            if (!passed) { result.eligible = false; result.issues.add(issue); }
            String snapshot = JSON.serialize(new Map<String, Object>{
                'assessmentId' => result.assessmentId,
                'questionId' => q.Id, 'questionText' => q.Question_Text__c,
                'dataType' => q.Data_Type__c, 'appliesToRole' => appliesTo,
                'evaluatedRole' => role, 'minimumValue' => q.Minimum_Value__c,
                'maximumValue' => q.Maximum_Value__c, 'allowedValues' => q.Allowed_Values__c,
                'referenceDate' => q.Reference_Date__c, 'offsetMonths' => q.Offset_Months__c,
                'eligibilityErrorMessage' => q.Eligibility_Error_Message__c,
                'displayOrder' => q.Display_Order__c
            });
            require(snapshot.length() <= 5000, 'An eligibility configuration snapshot exceeds 5000 characters. Please shorten its question text or accepted values.');
            responses.add(new Eligibility_Response__c(
                Eligibility_Question__c = q.Id, Answer__c = answer, Passed__c = passed,
                Evaluated_At__c = System.now(), Configuration_Snapshot__c = snapshot
            ));
        }
        require(submitted.size() == responses.size(), 'Submit answers for the current applicable eligibility questions only.');
        return result;
    }
}