public class InterviewInvitationQueueable implements Queueable, Database.AllowsCallouts {
    private List<EmailData> emailDataList;

    public InterviewInvitationQueueable(List<EmailData> emailDataList) {
        this.emailDataList = emailDataList;
    }

    public void execute(QueueableContext context) {
        if (emailDataList == null || emailDataList.isEmpty()) {
            return;
        }

        for (EmailData data : emailDataList) {
            if (data == null || String.isBlank(data.email)) {
                continue;
            }

            Map<String, String> mergeValues = new Map<String, String>{
                'Applicant_Last_Name' => data.applicantLastName,
                'Application_ID' => data.applicationId,
                'Scheme_Name' => data.schemeName,
                'Project_Title' => data.projectTitle,
                'Interview_Date' => data.interviewDate,
                'Interview_Location' => data.interviewLocation,
                'Interview_Date_Range' => data.interviewDateRange,
                'Acknowledgement_Valid_Till' => data.acknowledgementValidTill,
                'Sender_Name' => data.senderName
            };
                
                System.debug('mergeValues '+mergeValues);

            try {
                SESService.sendEmail(data.email, 'X30InterviewInvitation', mergeValues);
                System.debug('Method Called');
            } catch (Exception ex) {
                System.debug('Interview invitation email failed. Email: ' + data.email + ' | Line: ' + ex.getLineNumber() + ' | Error: ' + ex.getMessage());
            }
        }
    }

    public class EmailData {
        public String email;
        public String applicantLastName;
        public String applicationId;
        public String schemeName;
        public String projectTitle;
        public String interviewDate;
        // 'in-person in <Venue>' / 'online' - and 'between <start> and <end>' / 'on <date>'
        public String interviewLocation;
        public String interviewDateRange;
        // Interview__c.Interview_Acknowledgement_Valid_Till__c, e.g. '21 October 2026'
        public String acknowledgementValidTill;
        public String senderName;
    }
}