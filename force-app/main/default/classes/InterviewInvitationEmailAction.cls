public with sharing class InterviewInvitationEmailAction {

    public class Request {

        @InvocableVariable(required=true)
        public Id recipientId;

        @InvocableVariable(required=true)
        public String emailTemplateDeveloperName;

        @InvocableVariable
        public String applicantLastName;

        @InvocableVariable
        public String applicationId;

        @InvocableVariable
        public String schemeName;

        @InvocableVariable
        public String projectTitle;

        @InvocableVariable
        public String interviewDate;

    }

    @InvocableMethod(
        label='Send Interview Invitation Email'
        description='Sends an HTML interview invitation email and replaces custom placeholders with Flow values.'
    )
    public static void sendEmail(List<Request> requests) {

        if (requests == null || requests.isEmpty()) {
            return;
        }

        Set<String> templateNames = new Set<String>();

        for (Request req : requests) {
            if (req != null &&
                !String.isBlank(req.emailTemplateDeveloperName)) {

                templateNames.add(req.emailTemplateDeveloperName);
            }
        }

        if (templateNames.isEmpty()) {
            return;
        }

        /*
         * Get Email Templates
         */
        Map<String, EmailTemplate> templatesByDeveloperName =
            new Map<String, EmailTemplate>();
        
        User currentUser = [
                SELECT Name
                FROM User
                WHERE Id = :UserInfo.getUserId()
            ];

        for (EmailTemplate template : [
            SELECT Id,
                   DeveloperName,
                   Name,
                   Subject,
                   HtmlValue,
                   Body
            FROM EmailTemplate
            WHERE DeveloperName IN :templateNames
        ]) {
            templatesByDeveloperName.put(
                template.DeveloperName,
                template
            );
        }

        List<Messaging.SingleEmailMessage> emails =
            new List<Messaging.SingleEmailMessage>();

        for (Request req : requests) {

            if (req == null || req.recipientId == null) {
                continue;
            }

            EmailTemplate template =
                templatesByDeveloperName.get(
                    req.emailTemplateDeveloperName
                );

            if (template == null) {
                throw new AuraHandledException(
                    'Email Template not found: ' +
                    req.emailTemplateDeveloperName
                );
            }

            String htmlBody = template.HtmlValue;

            /*
             * Fallback to plain body if HtmlValue is empty.
             */
            if (String.isBlank(htmlBody)) {
                htmlBody = template.Body;
            }

            /*
             * Replace custom placeholders
             */
            htmlBody = replaceValue(
                htmlBody,
                '{{Applicant_Last_Name}}',
                req.applicantLastName
            );

            htmlBody = replaceValue(
                htmlBody,
                '{{Application_ID}}',
                req.applicationId
            );

            htmlBody = replaceValue(
                htmlBody,
                '{{Scheme_Name}}',
                req.schemeName
            );

            htmlBody = replaceValue(
                htmlBody,
                '{{Project_Title}}',
                req.projectTitle
            );

            htmlBody = replaceValue(
                htmlBody,
                '{{Interview_Date}}',
                req.interviewDate
            );
            htmlBody = replaceValue(
            htmlBody,
            '{Senders’ Name and Designation}',
            currentUser.Name
        );

            /*
             * Create email
             */
            Messaging.SingleEmailMessage email =
                new Messaging.SingleEmailMessage();

            email.setTargetObjectId(req.recipientId);

            email.setSubject(
                replaceValue(
                    template.Subject,
                    '{{Application_ID}}',
                    req.applicationId
                )
            );

            email.setHtmlBody(htmlBody);
            /*
             * Prevent Salesforce from creating an Activity
             * if you don't want one.
             */
            email.setSaveAsActivity(false);

            emails.add(email);
        }

        /*
         * Send in bulk
         */
        if (!emails.isEmpty()) {
            Messaging.sendEmail(emails);
        }
    }

    private static String replaceValue(
        String body,
        String placeholder,
        String value
    ) {
        if (body == null) {
            return null;
        }

        if (value == null) {
            value = '';
        }

        return body.replace(
            placeholder,
            value
        );
    }
}