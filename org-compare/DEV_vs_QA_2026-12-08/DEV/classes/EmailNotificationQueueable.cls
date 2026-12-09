public without sharing class EmailNotificationQueueable implements Queueable, Database.AllowsCallouts {

    private static final String JOB_WOHI_COLLABORATION  = 'WOHI_COLLABORATION';
    private static final String JOB_REFEREE             = 'REFEREE';
    private static final String REFEREE_CON				= 'CONREFEREE';
    private static final String JOB_CONTACT_WELCOME     = 'CONTACT_WELCOME';
    private static final String JOB_OTP_VERIFICATION    = 'OTP_VERIFICATION';
    private static final String JOB_REVIEWER_ASSIGNMENT = 'REVIEWER_ASSIGNMENT';
    private static final String JOB_PROPOSAL_PARTICIPANT_HOST = 'PROPOSAL_PARTICIPANT_HOST';
    private static final String JOB_FULL_APPLICATION_ELIGIBLE = 'FULL_APPLICATION_ELIGIBLE';
    private static final String JOB_REVIEWER_MAPPING_APPROVED = 'REVIEWER_MAPPING_APPROVED';
    private static final String JOB_PPA_DOCUMENT_SUBMITTED = 'PPA_DOCUMENT_SUBMITTED';
    private static final String JOB_SUPERVISOR_FULL_SUBMISSION = 'SUPERVISOR_FULL_SUBMISSION';
    private static final String JOB_SUPERVISOR_FINAL_SUBMIT_REQUEST = 'SUPERVISOR_FINAL_SUBMIT_REQUEST';
    private static final String JOB_NOMINEE_CV_COMPLETED = 'NOMINEE_CV_COMPLETED';
    private static final String JOB_NOMINEE_INVITATION = 'NOMINEE_INVITATION';
    private static final String JOB_REVIEWER_MAPPING_REJECTED = 'REVIEWER_MAPPING_REJECTED';
    private static final String JOB_INTERVIEW_INVITATION = 'INTERVIEW_INVITATION';
    // Interview tab -> Pre-Interview sub-tab "Send Email": tells the applicant the proposal is
    // now Eligible for Post-Interview/Pre-Award. recordIds = Proposal__c Ids.
    private static final String JOB_POST_INTERVIEW_ELIGIBLE = 'POST_INTERVIEW_ELIGIBLE';
    // Pre-Interview Details popup (collaborativePreInterviewDocs) -> Return / Verified buttons.
    // recordIds = Proposal__c Ids.
    private static final String JOB_PRE_INTERVIEW_DOCS_RETURNED = 'PRE_INTERVIEW_DOCS_RETURNED';
    private static final String JOB_PRE_INTERVIEW_DOCS_VERIFIED = 'PRE_INTERVIEW_DOCS_VERIFIED';
    // Pre-Award tab -> Move to Award: tells the applicant the Pre-Award documents are verified and the proposal is now at Award.
    private static final String JOB_PRE_AWARD_DOCS_VERIFIED = 'PRE_AWARD_DOCS_VERIFIED';
    // Pre-Award Declaration pop-up -> Return: tells the applicant the declaration came back, with the Grants Team's latest comment (commentByRecord).
    private static final String JOB_PRE_AWARD_DOCS_RETURNED = 'PRE_AWARD_DOCS_RETURNED';
    // Finance workflow emails (recordIds = Proposal Ids for the award mail, Yearly_Installments__c Ids for the other two)
    private static final String JOB_FINANCE_PROPOSAL_AWARD = 'FINANCE_PROPOSAL_AWARD';
    private static final String JOB_FINANCE_INSTALLMENT_REVIEWED = 'FINANCE_INSTALLMENT_REVIEWED';
    private static final String JOB_FINANCE_INSTALLMENT_REEVALUATE = 'FINANCE_INSTALLMENT_REEVALUATE';
    // Finance Manager approved the yearly installments: mail to the Finance Officer and to the Applicant(s) of the proposal
    private static final String JOB_FINANCE_INSTALLMENT_APPROVED = 'FINANCE_INSTALLMENT_APPROVED';
    private static final String JOB_APPLICANT_INSTALLMENT_APPROVED = 'APPLICANT_INSTALLMENT_APPROVED';
    private static final String JOB_PROPOSAL_SUBMISSION_CONFIRMATION ='PROPOSAL_SUBMISSION_CONFIRMATION';
    // FA Eligibility tab -> bulk "Assign Reviewers" (MyEligibilityChecksController). recordIds =
    // Reviewer_Mapping__c Ids for the whole batch; one email per Reviewer__c listing every
    // proposal in the batch they're mapped to.
    private static final String JOB_PEER_REVIEWER_BULK_ASSIGNMENT = 'PEER_REVIEWER_BULK_ASSIGNMENT';


    // Literal placeholder token the New_Proposal_Assignment template's "Proceed to Portal"
    // link uses (both HTML href and plain-text fallback) - matching this fixed token, rather
    // than reconstructing the literal URL the template happens to hardcode, keeps this working
    // regardless of what URL_s__mdt.React_Site_Link resolves to or whether the template's own
    // hardcoded domain drifts out of sync with it (exactly what caused the link to go out
    // unreplaced/dataless before this fix).
    private static final String REVIEWER_REGISTER_URL_PLACEHOLDER = '{!templateUrl}';

    private String jobType;
    private String templateDeveloperName;

    private List<Id> recordIds;
    private Map<Id, String> invitationLinks;
    // Proposal Id -> comment merged into the email as {{Comment}} (PRE_AWARD_DOCS_RETURNED)
    private Map<Id, String> commentByRecord;

    public EmailNotificationQueueable(
        String jobType,
        List<Id> recordIds,
        Map<Id, String> invitationLinks,
        String templateDeveloperName
    ) {
        this.jobType = jobType;
        this.recordIds = recordIds;
        this.invitationLinks = invitationLinks;
        this.templateDeveloperName = templateDeveloperName;
    }

    public EmailNotificationQueueable(
        String jobType,
        List<Id> recordIds,
        Map<Id, String> invitationLinks,
        String templateDeveloperName,
        Map<Id, String> commentByRecord
    ) {
        this(jobType, recordIds, invitationLinks, templateDeveloperName);
        this.commentByRecord = commentByRecord;
    }

    public EmailNotificationQueueable(
        String jobType,
        List<Id> recordIds
    ) {
        this.jobType = jobType;
        this.recordIds = recordIds;
        this.invitationLinks = new Map<Id, String>();
        this.templateDeveloperName = null;
    }

    /*
     * ============================================================
     * Constructor for Contact Welcome Email
     * ============================================================
     */
    public EmailNotificationQueueable(
        String jobType,
        List<Id> contactIds,
        String templateDeveloperName
    ) {
        this.jobType = jobType;
        this.recordIds = contactIds;
        this.templateDeveloperName = templateDeveloperName;
        this.invitationLinks = new Map<Id, String>();
    }

    /*
     * ============================================================
     * EXECUTE
     * ============================================================
     */
    // These jobs email every applicant association of each proposal (Collaborative Grants have several),
    // so only a few proposals are handled per run to stay inside the 100 callout limit.
    @TestVisible private static final Integer APPLICANT_JOB_PROPOSALS = 5;
    private static final Set<String> APPLICANT_JOBS = new Set<String>{
        JOB_INTERVIEW_INVITATION, JOB_POST_INTERVIEW_ELIGIBLE, JOB_PRE_INTERVIEW_DOCS_RETURNED, JOB_PRE_INTERVIEW_DOCS_VERIFIED,
        JOB_PRE_AWARD_DOCS_VERIFIED, JOB_PRE_AWARD_DOCS_RETURNED
    };

    // Keeps the first group in this run and returns the proposals left for the next one.
    @TestVisible
    private List<Id> takeFirstProposals() {
        List<Id> later = new List<Id>();
        if (!APPLICANT_JOBS.contains(jobType) || recordIds.size() <= APPLICANT_JOB_PROPOSALS) {
            return later;
        }
        List<Id> now = new List<Id>();
        for (Id recordId : recordIds) {
            if (now.size() < APPLICANT_JOB_PROPOSALS) {
                now.add(recordId);
            } else {
                later.add(recordId);
            }
        }
        recordIds = now;
        return later;
    }

    public void execute(QueueableContext context) {

        if (recordIds == null || recordIds.isEmpty()) {
            return;
        }

        List<Id> laterProposals = takeFirstProposals();
        if (!laterProposals.isEmpty() && !Test.isRunningTest()) {
            EmailNotificationQueueable next = new EmailNotificationQueueable(jobType, laterProposals, invitationLinks, templateDeveloperName);
            next.commentByRecord = commentByRecord;
            System.enqueueJob(next);
        }

        if (jobType == JOB_WOHI_COLLABORATION) {
            processWOHICollaboration();
        } else if (jobType == JOB_REFEREE) {
            processReferee();
        } else if (jobType == JOB_CONTACT_WELCOME) {
            processContactWelcome();
        } else if (jobType == JOB_OTP_VERIFICATION) {
            processOTPVerification();
        } else if (jobType == JOB_REVIEWER_ASSIGNMENT) {
            processReviewerAssignment();
        } else if (jobType == REFEREE_CON) {
           processContactReferee();

        } else if (jobType == JOB_PROPOSAL_PARTICIPANT_HOST) {
            processProposalParticipantHost();
        } else if (jobType == JOB_FULL_APPLICATION_ELIGIBLE) {
            processFullApplicationEligible();
        } else if (jobType == JOB_REVIEWER_MAPPING_APPROVED) {
            processReviewerMappingApproved();
        } else if (jobType == JOB_PPA_DOCUMENT_SUBMITTED) {
            processProposalParticipantDocumentSubmitted();
        } else if (jobType == JOB_SUPERVISOR_FULL_SUBMISSION) {
            processSupervisorFullSubmission();
        } else if (jobType == JOB_SUPERVISOR_FINAL_SUBMIT_REQUEST) {
            processSupervisorFinalSubmitRequest();
        } else if (jobType == JOB_NOMINEE_CV_COMPLETED) {
            processNomineeCVCompleted();
        } else if (jobType == JOB_NOMINEE_INVITATION) {
            processNomineeInvitation();
        } else if(jobType == JOB_REVIEWER_MAPPING_REJECTED){
            processReviewerMappingRejected();
        } else if (jobType == JOB_INTERVIEW_INVITATION) {
   		   processInterviewInvitation();
        } else if (jobType == JOB_POST_INTERVIEW_ELIGIBLE) {
            processPostInterviewEligible();
        } else if (jobType == JOB_PRE_INTERVIEW_DOCS_RETURNED) {
            processPreInterviewDocsReturned();
        } else if (jobType == JOB_PRE_INTERVIEW_DOCS_VERIFIED) {
            processPreInterviewDocsVerified();
        } else if (jobType == JOB_PRE_AWARD_DOCS_VERIFIED) {
            sendPreInterviewDocsEmail('Proposal_Pre_Award_Docs_Verified', 'Pre-Award docs verified');
        } else if (jobType == JOB_PRE_AWARD_DOCS_RETURNED) {
            sendPreInterviewDocsEmail('Proposal_Pre_Award_Docs_Returned', 'Pre-Award docs returned');
        } else if (jobType == JOB_FINANCE_PROPOSAL_AWARD
            || jobType == JOB_FINANCE_INSTALLMENT_REVIEWED
            || jobType == JOB_FINANCE_INSTALLMENT_REEVALUATE
            || jobType == JOB_FINANCE_INSTALLMENT_APPROVED) {
            processFinanceTeamEmail();
        } else if (jobType == JOB_APPLICANT_INSTALLMENT_APPROVED) {
            processApplicantInstallmentApproved();
        } else if (jobType == JOB_PROPOSAL_SUBMISSION_CONFIRMATION) {
   		    processProposalSubmissionConfirmation();
        } else if (jobType == JOB_PEER_REVIEWER_BULK_ASSIGNMENT) {
            processPeerReviewerBulkAssignment();
        }
        else {
            System.debug('Unknown EmailNotificationQueueable Job Type: ' + jobType);
        }
    }

    /*
     * ============================================================
     * WOHI COLLABORATION
     * ============================================================
     */
		 /*
     * ============================================================
     * PROPOSAL SUBMISSION CONFIRMATION
     * ============================================================
     * recordIds = Proposal__c Ids
     * Template = Proposal_Submission_Confirmation
     * Sending through AWS SES
     */
    // Proposal__c Id -> plain-text answer of the Proposal_Questionnaire__c row whose question
    // (rich text) starts with "Title of the proposed work". Question__c is a long text field, so it
    // cannot be filtered in SOQL - matched here after stripping the HTML.
    private static Map<Id, String> questionnaireProjectTitles(Set<Id> proposalIds) {
        Map<Id, String> titles = new Map<Id, String>();
        if (proposalIds.isEmpty()) {
            return titles;
        }
        for (Proposal_Questionnaire__c q : [
            SELECT Proposal__c, Question__c, Answer__c
            FROM Proposal_Questionnaire__c
            WHERE Proposal__c IN :proposalIds
        ]) {
            if (titles.containsKey(q.Proposal__c) || q.Question__c == null || q.Answer__c == null) {
                continue;
            }
            if (plainText(q.Question__c).toLowerCase().startsWith('title of the proposed work')) {
                String answer = plainText(q.Answer__c);
                if (String.isNotBlank(answer)) {
                    titles.put(q.Proposal__c, answer);
                }
            }
        }
        return titles;
    }

    private static String plainText(String html) {
        return html.replaceAll('<[^>]+>', ' ').unescapeHtml4().replaceAll('\\s+', ' ').trim();
    }

    private void processProposalSubmissionConfirmation() {
        List<Applicant_Proposal_Association__c> associations = [
            SELECT Id, Proposal__c, Contact__c, Contact__r.Name, Contact__r.Email,
                   Proposal__r.Proposal_Id__c, Proposal__r.Project_Title__c,
                   Proposal__r.RecordType.DeveloperName
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :recordIds
            AND Contact__c != null
            AND Contact__r.Email != null
        ];
        // RMG and RMTB proposals have no Project_Title__c; their title is the questionnaire answer for
        // "Title of the proposed work [25 words]". Other record types are unchanged.
        Set<Id> proposalsWithoutTitle = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : associations) {
            if (String.isBlank(apa.Proposal__r.Project_Title__c)
                && (apa.Proposal__r.RecordType.DeveloperName == 'RM_Grants_RMG'
                    || apa.Proposal__r.RecordType.DeveloperName == 'RM_Travel_Bursaries_RMTB')) {
                proposalsWithoutTitle.add(apa.Proposal__c);
            }
        }
        Map<Id, String> questionnaireTitles = questionnaireProjectTitles(proposalsWithoutTitle);
        for (Applicant_Proposal_Association__c apa : associations) {
            try {
                String projectTitle = String.isNotBlank(apa.Proposal__r.Project_Title__c)
                    ? apa.Proposal__r.Project_Title__c
                    : questionnaireTitles.get(apa.Proposal__c);
                Map<String, String> mergeValues = new Map<String, String>{
                        'ApplicantName' => apa.Contact__r.Name,
                        'ProposalId' => apa.Proposal__r.Proposal_Id__c,
                        'ProjectTitle' => projectTitle == null ? '' : projectTitle
                    };
                System.debug( 'Proposal Submission Confirmation Merge Values ==> ' + mergeValues);    
                HttpResponse response = SESService.sendEmail(apa.Contact__r.Email,'Proposal_Submission_Confirmation',mergeValues);
                if (
                    response != null &&
                    response.getStatusCode() >= 200 &&
                    response.getStatusCode() < 300
                ) {
    
                    System.debug(
                        'Proposal Submission Confirmation sent successfully. ' +
                        'Proposal Id: ' + apa.Proposal__c +
                        ', Email: ' + apa.Contact__r.Email
                    );
    
                } else {
    
                    System.debug(
                        'Proposal Submission Confirmation failed. ' +
                        'APA Id: ' + apa.Id +
                        ', Status: ' +
                        (response == null
                            ? 'NULL'
                            : String.valueOf(response.getStatusCode())) +
                        ', Response: ' +
                        (response == null ? '' : response.getBody())
                    );
                }
    
            } catch (Exception ex) {
    
                System.debug(
                    'Proposal Submission Confirmation Exception. ' +
                    'APA Id: ' + apa.Id +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }

    private void processWOHICollaboration() {

        List<WOHI_Collaboration__c> records = [
            SELECT Id,
                   Title__c,
                   FirstName__c,
                   Applicant_Proposal_Association__r.Proposal__r.Proposal_Id__c,
                   Applicant_Proposal_Association__r.Yearly_Scheme__r.Scheme__c,
                   Applicant_Proposal_Association__r.Contact__r.Title,
                   Applicant_Proposal_Association__r.Contact__r.FirstName,
                   Applicant_Proposal_Association__r.Contact__r.LastName,
                   Applicant_Proposal_Association__r.Contact__c,
                   Last_Name__c,
                   Organisation__c,
                   Email__c,
                   Type__c,
                   First_Email_Sent_Date_and_Time__c
            FROM WOHI_Collaboration__c
            WHERE Id IN :recordIds
        ];
        List<Notification__c>notificationCon = new List<Notification__c>();
        

        List<WOHI_Collaboration__c> recordsToUpdate = new List<WOHI_Collaboration__c>();

        for (WOHI_Collaboration__c wc : records) {

            if (String.isBlank(wc.Email__c)) {
                continue;
            }
            // Notification__c creation for WOHI/Collaborator assignment disabled per request.
            // Notification__c nc = new Notification__c();
            // String title = String.isBlank(wc.Title__c) ? '' : wc.Title__c + ' ';
            // String firstName = String.isBlank(wc.FirstName__c) ? '' : wc.FirstName__c + ' ';
            // String lastName = String.isBlank(wc.Last_Name__c) ? '' : wc.Last_Name__c + ' ';
            // String type = String.isBlank(wc.Type__c) ? '' : wc.Type__c + ' ';
            // nc.Title__c = type +' Assigned';
            // nc.Description__c = title + firstName + lastName +' '+ type + ' Assigned';
            // nc.Expiry_Date__c = system.today().addDays(10);
            // nc.Contact__c = wc.Applicant_Proposal_Association__r.Contact__c;
            // notificationCon.add(nc);


            String invitationLink = invitationLinks.get(wc.Id);

            Map<String, String> mergeValues = new Map<String, String>{
                'Title'          => wc.Title__c,
                'FirstName'      => wc.FirstName__c,
                'LastName'       => wc.Last_Name__c,
                'Type'           => String.isNotBlank(wc.Type__c) ? wc.Type__c : '',
                'ConTitle'       => wc.Applicant_Proposal_Association__r.Contact__r.Title,
                'ConFirstName'   => wc.Applicant_Proposal_Association__r.Contact__r.FirstName,
                'ConLastName'    => wc.Applicant_Proposal_Association__r.Contact__r.LastName,
                'SchemeName'     => wc.Applicant_Proposal_Association__r.Yearly_Scheme__r.Scheme__c,
                'ProposalId'     => wc.Applicant_Proposal_Association__r.Proposal__r.Proposal_Id__c,
                'Organisation'   => wc.Organisation__c,
                'Email'          => wc.Email__c,
                'InvitationLink' => invitationLink
            };

            System.debug('WOHI Merge Values ==> ' + mergeValues);

            Boolean emailSent = false;

            try {
                HttpResponse response = SESService.sendEmail(wc.Email__c, templateDeveloperName, mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    emailSent = true;
                    System.debug(
                        'WOHI invitation email sent successfully. ' +
                        'Record Id: ' + wc.Id +
                        ', Email: ' + wc.Email__c +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'WOHI invitation email failed. ' +
                        'Record Id: ' + wc.Id +
                        ', Email: ' + wc.Email__c +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'WOHI invitation email exception. ' +
                    'Record Id: ' + wc.Id +
                    ', Email: ' + wc.Email__c +
                    ', Error: ' + ex.getMessage()
                );
            }

            WOHI_Collaboration__c savedWc = new WOHI_Collaboration__c(
                Id = wc.Id,
                Invitation_Link__c = invitationLink,
                Notified__c = emailSent
            );
            // stamp the first successful send only; re-sends keep the original date and time
            if (emailSent && wc.First_Email_Sent_Date_and_Time__c == null) {
                savedWc.First_Email_Sent_Date_and_Time__c = System.now();
            }
            recordsToUpdate.add(savedWc);
        }

        if (!recordsToUpdate.isEmpty()) {
            update recordsToUpdate;
        }
        // if(!notificationCon.isEmpty()){
        //     insert notificationCon;
        // }
    }

    /*
     * ============================================================
     * REFEREE
     * ============================================================
     */
    private void processReferee() {

        List<Additional_Partcipant__c> records = [
            SELECT Id,
                   Title__c,
                   First_Name__c,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Yearly_Scheme__r.Scheme__c,
                   Last_Name__c,
                   Organisation__c,
                   Email__c,
                   Roles__c,
                   Email_Sent__c
            FROM Additional_Partcipant__c
            WHERE Id IN :recordIds
        ];

        List<Additional_Partcipant__c> recordsToUpdate = new List<Additional_Partcipant__c>();
         Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
        Set<Id> proposalIds = new Set<Id>();
        for (Additional_Partcipant__c referee : records) {
            if (referee.Proposal__c != null) {
                proposalIds.add(referee.Proposal__c);
            }
        }
        if (!proposalIds.isEmpty()) {
            for (Applicant_Proposal_Association__c apa : [
                SELECT Id,
                       Proposal__c,
                       Contact__c,
                       Contact__r.Title__c,
                       Contact__r.Salutation,
                       Contact__r.FirstName,
                       Contact__r.LastName,
                       Contact__r.Email
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds
            ]) {
                if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                    applicantByProposal.put(
                        apa.Proposal__c,
                        apa
                    );
                }
            }
        }
        
        
        // List<Notification__c> notiContact = new List<Notification__c>();
        // Notification__c creation for Referee/Mentor disabled per request.
        // for (Additional_Partcipant__c referee : records) {
        //      Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(referee.Proposal__c);
        //      Contact contact = applicantAssociation.Contact__r;
        //     String title = String.isBlank(referee.Title__c) ? '' : referee.Title__c + ' ';
        //     String firstName = String.isBlank(referee.First_Name__c) ? '' : referee.First_Name__c + ' ';
        //     String lastName = String.isBlank(referee.Last_Name__c) ? '' : referee.Last_Name__c + ' ';
        //     Notification__c nc = new Notification__c();
        //     nc.Contact__c = applicantAssociation.Contact__c;
        //     nc.Expiry_Date__c = system.today().addDays(10);
        //     nc.Title__c ='Participant Assigned';
        //     nc.Description__c =title + firstName + lastName+ ' ' +referee.Roles__c +' has been assigned to you.';
        //     notiContact.add(nc);

        // }
       
                

        for (Additional_Partcipant__c ap : records) {

            if (String.isBlank(ap.Email__c)) {
                continue;
            }
            

            String invitationLink = invitationLinks.get(ap.Id);

            Map<String, String> mergeValues = new Map<String, String>{
                'Title'          => ap.Title__c,
                'FirstName'      => ap.First_Name__c,
                'LastName'       => ap.Last_Name__c,
                'SchemeName'     => ap.Proposal__r.Yearly_Scheme__r.Scheme__c,
                'ProposalId'     => ap.Proposal__r.Proposal_Id__c,
                'Organisation'   => ap.Organisation__c,
                'Email'          => ap.Email__c,
                'InvitationLink' => invitationLink
            };

            System.debug('Referee Merge Values ==> ' + mergeValues);

            Boolean emailSent = false;

            try {
                HttpResponse response = SESService.sendEmail(ap.Email__c, templateDeveloperName, mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    emailSent = true;
                    System.debug(
                        'Referee invitation email sent successfully. ' +
                        'Record Id: ' + ap.Id +
                        ', Email: ' + ap.Email__c +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Referee invitation email failed. ' +
                        'Record Id: ' + ap.Id +
                        ', Email: ' + ap.Email__c +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Referee invitation email exception. ' +
                    'Record Id: ' + ap.Id +
                    ', Email: ' + ap.Email__c +
                    ', Error: ' + ex.getMessage()
                );
            }

            recordsToUpdate.add(
                new Additional_Partcipant__c(
                    Id = ap.Id,
                    Email_Sent__c = emailSent,
                    Invitation_Link__c = invitationLink
                )
            );
        }

        if (!recordsToUpdate.isEmpty()) {
            update recordsToUpdate;
        }
        // if(!notiContact.isEmpty()){
        //     Insert notiContact;
        // }
    }

    /*
     * ============================================================
     * CONTACT WELCOME EMAIL
     * ============================================================
     */
    private void processInterviewInvitation() {
    
        List<Applicant_Proposal_Association__c> associations = [
            SELECT Id,
                   Proposal__c,
                   Contact__c,
                   Contact__r.Email,
                   Contact__r.Title__c,
                   Contact__r.Salutation,
                   Contact__r.FirstName,
                   Contact__r.LastName,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Project_Title__c,
                   Proposal__r.Yearly_Scheme__r.Scheme__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :recordIds
              AND Contact__c != null
              AND Contact__r.Email != null
        ];
    
        for (Applicant_Proposal_Association__c apa : associations) {
    
            Contact applicant = apa.Contact__r;
    
            List<String> nameParts = new List<String>();
    
            if (String.isNotBlank(applicant.Title__c)) {
                nameParts.add(applicant.Title__c);
            } else if (String.isNotBlank(applicant.Salutation)) {
                nameParts.add(applicant.Salutation);
            }
    
            if (String.isNotBlank(applicant.FirstName)) {
                nameParts.add(applicant.FirstName);
            }
    
            if (String.isNotBlank(applicant.LastName)) {
                nameParts.add(applicant.LastName);
            }
    
            String applicantName = String.join(nameParts, ' ');
    
            String proposalNumber =
                apa.Proposal__r.Proposal_Id__c == null
                ? ''
                : apa.Proposal__r.Proposal_Id__c;
    
            String projectTitle =
                apa.Proposal__r.Project_Title__c == null
                ? ''
                : apa.Proposal__r.Project_Title__c;
    
            String schemeName =
                apa.Proposal__r.Yearly_Scheme__r == null
                ? ''
                : apa.Proposal__r.Yearly_Scheme__r.Scheme__c;
             String invitationLink = invitationLinks.get(apa.Proposal__c);
    
            Map<String, String> mergeValues = new Map<String, String>{
                'ApplicantName' => applicantName,
                'FirstName'     => applicant.FirstName == null
                                   ? '' : applicant.FirstName,
                'LastName'      => applicant.LastName == null
                                   ? '' : applicant.LastName,
                'Email'         => applicant.Email,
                'ProposalId'    => proposalNumber,
                'ProjectTitle'  => projectTitle,
                'SchemeName'    => schemeName,
				'LoginLink'     => invitationLink                                  
            };
    
            try {
                HttpResponse response = SESService.sendEmail(
                    applicant.Email,
                    'Proposal_Invited',
                    mergeValues
                );
    
                if (response != null &&
                    response.getStatusCode() >= 200 &&
                    response.getStatusCode() < 300) {
    
                    System.debug(
                        'Interview invitation email sent successfully. ' +
                        'Proposal Id: ' + apa.Proposal__c +
                        ', Email: ' + applicant.Email
                    );
    
                } else {
                    System.debug(
                        'Interview invitation email failed. ' +
                        'APA Id: ' + apa.Id +
                        ', Status: ' +
                        (response == null
                            ? 'NULL'
                            : String.valueOf(response.getStatusCode())) +
                        ', Response: ' +
                        (response == null ? '' : response.getBody())
                    );
                }
    
            } catch (Exception ex) {
                System.debug(
                    'Interview invitation email exception. ' +
                    'APA Id: ' + apa.Id +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }
    /*
     * ============================================================
     * POST-INTERVIEW ELIGIBILITY (Pre-Interview sub-tab "Send Email")
     * ============================================================
     * recordIds = Proposal__c Ids. Interview_Stage__c = 'Post-Interview' and
     * Invited_For_Post_Interview_Award__c = true are already set by
     * MyEligibilityChecksController.sendPostInterviewEligibilityEmails before this job was
     * enqueued - this job only sends the SES email itself.
     * Template = Proposal_Eligible_For_Post_Interview
     */
    private void processPostInterviewEligible() {

        List<Applicant_Proposal_Association__c> associations = [
            SELECT Id,
                   Proposal__c,
                   Contact__c,
                   Contact__r.Email,
                   Contact__r.Title__c,
                   Contact__r.Salutation,
                   Contact__r.FirstName,
                   Contact__r.LastName,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Project_Title__c,
                   Proposal__r.Yearly_Scheme__r.Scheme__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :recordIds
              AND Contact__c != null
              AND Contact__r.Email != null
        ];

        for (Applicant_Proposal_Association__c apa : associations) {

            Contact applicant = apa.Contact__r;

            List<String> nameParts = new List<String>();

            if (String.isNotBlank(applicant.Title__c)) {
                nameParts.add(applicant.Title__c);
            } else if (String.isNotBlank(applicant.Salutation)) {
                nameParts.add(applicant.Salutation);
            }

            if (String.isNotBlank(applicant.FirstName)) {
                nameParts.add(applicant.FirstName);
            }

            if (String.isNotBlank(applicant.LastName)) {
                nameParts.add(applicant.LastName);
            }

            String applicantName = String.join(nameParts, ' ');

            String proposalNumber =
                apa.Proposal__r.Proposal_Id__c == null
                ? ''
                : apa.Proposal__r.Proposal_Id__c;

            String projectTitle =
                apa.Proposal__r.Project_Title__c == null
                ? ''
                : apa.Proposal__r.Project_Title__c;

            String schemeName =
                apa.Proposal__r.Yearly_Scheme__r == null
                ? ''
                : apa.Proposal__r.Yearly_Scheme__r.Scheme__c;
            String loginLink = invitationLinks.get(apa.Proposal__c);

            Map<String, String> mergeValues = new Map<String, String>{
                'ApplicantName' => applicantName,
                'ProposalId'    => proposalNumber,
                'ProjectTitle'  => projectTitle,
                'SchemeName'    => schemeName,
                'LoginLink'     => loginLink
            };

            try {
                HttpResponse response = SESService.sendEmail(
                    applicant.Email,
                    'Proposal_Eligible_For_Post_Interview',
                    mergeValues
                );

                if (response != null &&
                    response.getStatusCode() >= 200 &&
                    response.getStatusCode() < 300) {

                    System.debug(
                        'Post-Interview eligibility email sent successfully. ' +
                        'Proposal Id: ' + apa.Proposal__c +
                        ', Email: ' + applicant.Email
                    );

                } else {
                    System.debug(
                        'Post-Interview eligibility email failed. ' +
                        'APA Id: ' + apa.Id +
                        ', Status: ' +
                        (response == null
                            ? 'NULL'
                            : String.valueOf(response.getStatusCode())) +
                        ', Response: ' +
                        (response == null ? '' : response.getBody())
                    );
                }

            } catch (Exception ex) {
                System.debug(
                    'Post-Interview eligibility email exception. ' +
                    'APA Id: ' + apa.Id +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }

    private void processPreInterviewDocsReturned() {
        sendPreInterviewDocsEmail('Proposal_Pre_Interview_Docs_Returned', 'Pre-Interview docs returned');
    }

    private void processPreInterviewDocsVerified() {
        sendPreInterviewDocsEmail('Proposal_Pre_Interview_Docs_Verified', 'Pre-Interview docs verified');
    }

    // Shared by processPreInterviewDocsReturned / processPreInterviewDocsVerified - same
    // ApplicantName/ProposalId/ProjectTitle/SchemeName/LoginLink merge shape as
    // processPostInterviewEligible, just a different template per outcome.
    private void sendPreInterviewDocsEmail(String templateDeveloperName, String logLabel) {

        List<Applicant_Proposal_Association__c> associations = [
            SELECT Id,
                   Proposal__c,
                   Contact__c,
                   Contact__r.Email,
                   Contact__r.Title__c,
                   Contact__r.Salutation,
                   Contact__r.FirstName,
                   Contact__r.LastName,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Project_Title__c,
                   Proposal__r.Yearly_Scheme__r.Scheme__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :recordIds
              AND Contact__c != null
              AND Contact__r.Email != null
        ];

        for (Applicant_Proposal_Association__c apa : associations) {

            Contact applicant = apa.Contact__r;

            List<String> nameParts = new List<String>();

            if (String.isNotBlank(applicant.Title__c)) {
                nameParts.add(applicant.Title__c);
            } else if (String.isNotBlank(applicant.Salutation)) {
                nameParts.add(applicant.Salutation);
            }

            if (String.isNotBlank(applicant.FirstName)) {
                nameParts.add(applicant.FirstName);
            }

            if (String.isNotBlank(applicant.LastName)) {
                nameParts.add(applicant.LastName);
            }

            String applicantName = String.join(nameParts, ' ');

            String proposalNumber =
                apa.Proposal__r.Proposal_Id__c == null
                ? ''
                : apa.Proposal__r.Proposal_Id__c;

            String projectTitle =
                apa.Proposal__r.Project_Title__c == null
                ? ''
                : apa.Proposal__r.Project_Title__c;

            String schemeName =
                apa.Proposal__r.Yearly_Scheme__r == null
                ? ''
                : apa.Proposal__r.Yearly_Scheme__r.Scheme__c;
            String loginLink = invitationLinks.get(apa.Proposal__c);

            Map<String, String> mergeValues = new Map<String, String>{
                'ApplicantName' => applicantName,
                'ProposalId'    => proposalNumber,
                'ProjectTitle'  => projectTitle,
                'SchemeName'    => schemeName,
                'LoginLink'     => loginLink,
                'Comment'       => (commentByRecord == null || commentByRecord.get(apa.Proposal__c) == null) ? '' : commentByRecord.get(apa.Proposal__c)
            };

            try {
                HttpResponse response = SESService.sendEmail(
                    applicant.Email,
                    templateDeveloperName,
                    mergeValues
                );

                if (response != null &&
                    response.getStatusCode() >= 200 &&
                    response.getStatusCode() < 300) {

                    System.debug(
                        logLabel + ' email sent successfully. ' +
                        'Proposal Id: ' + apa.Proposal__c +
                        ', Email: ' + applicant.Email
                    );

                } else {
                    System.debug(
                        logLabel + ' email failed. ' +
                        'APA Id: ' + apa.Id +
                        ', Status: ' +
                        (response == null
                            ? 'NULL'
                            : String.valueOf(response.getStatusCode())) +
                        ', Response: ' +
                        (response == null ? '' : response.getBody())
                    );
                }

            } catch (Exception ex) {
                System.debug(
                    logLabel + ' email exception. ' +
                    'APA Id: ' + apa.Id +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }

    private void processContactWelcome() {

        List<Contact> contacts = [
            SELECT Id,
                   Salutation,
                   Title__c,
                   FirstName,
                   LastName,
                   Email
            FROM Contact
            WHERE Id IN :recordIds
        ];

        for (Contact con : contacts) {

            if (String.isBlank(con.Email)) {
                continue;
            }

            Map<String, String> mergeValues = new Map<String, String>{
                'Applicant_Name'  => buildApplicantName(con),
                'Applicant_Email' => con.Email
            };

            System.debug('Contact Welcome Merge Values ==> ' + mergeValues);

            try {
                HttpResponse response = SESService.sendEmail(con.Email, templateDeveloperName, mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug(
                        'Contact welcome email sent successfully. ' +
                        'Contact Id: ' + con.Id +
                        ', Email: ' + con.Email +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Contact welcome email failed. ' +
                        'Contact Id: ' + con.Id +
                        ', Email: ' + con.Email +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Contact welcome email exception. ' +
                    'Contact Id: ' + con.Id +
                    ', Email: ' + con.Email +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }

    /*
     * ============================================================
     * BUILD CONTACT/APPLICANT NAME
     * ============================================================
     */
    private static String buildApplicantName(Contact con) {

        List<String> nameParts = new List<String>();

        String titleValue;

        if (String.isNotBlank(con.Salutation)) {
            titleValue = con.Salutation;
        } else if (String.isNotBlank(con.Title__c)) {
            titleValue = con.Title__c;
        }

        if (String.isNotBlank(titleValue)) {
            nameParts.add(titleValue);
        }

        if (String.isNotBlank(con.FirstName)) {
            nameParts.add(con.FirstName);
        }

        if (String.isNotBlank(con.LastName)) {
            nameParts.add(con.LastName);
        }

        return String.join(nameParts, ' ');
    }

    /*
     * ============================================================
     * OTP VERIFICATION
     * ============================================================
     */
    private void processOTPVerification() {

        List<OTP_Verification__c> otpRecords = [
            SELECT Id,
                   OTP__c,
                   Valid__c,
                   Email__c
            FROM OTP_Verification__c
            WHERE Id IN :recordIds
        ];

        for (OTP_Verification__c otpRec : otpRecords) {

            if (String.isBlank(otpRec.Email__c)) {
                continue;
            }

            Map<String, String> mergeValues = new Map<String, String>{
                'otpVerification' => String.valueOf(otpRec.OTP__c)
            };

            System.debug('OTP Email Merge Values ==> ' + mergeValues);

            try {
                HttpResponse response = SESService.sendEmail(otpRec.Email__c, templateDeveloperName, mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug(
                        'OTP email sent successfully. ' +
                        'OTP Verification Id: ' + otpRec.Id +
                        ', Email: ' + otpRec.Email__c +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'OTP email failed. ' +
                        'OTP Verification Id: ' + otpRec.Id +
                        ', Email: ' + otpRec.Email__c +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'OTP email exception. ' +
                    'OTP Verification Id: ' + otpRec.Id +
                    ', Email: ' + otpRec.Email__c +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }

    /*
     * ============================================================
     * REVIEWER ASSIGNMENT
     * ============================================================
     */
    private void processReviewerAssignment() {

        /*
         * --------------------------------------------------------
         * GET URLS
         * --------------------------------------------------------
         */

        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');

        String reactBaseUrl =
            (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c))
                ? reactSiteLink.URL_Value__c
                : '';

        if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
            reactBaseUrl += '/';
        }

        String baseURL     = reactBaseUrl + 'reviewer_register_verifyemail';
        String loginURL    = reactBaseUrl + 'login';
        String templateUrl = reactBaseUrl + 'reviewer_register';

        /*
         * --------------------------------------------------------
         * GET REVIEWER MAPPINGS
         * --------------------------------------------------------
         */

        List<Reviewer_Mapping__c> mappings = [
            SELECT Id,
                   Reviewer__c,
                   Reviewer__r.Id,
                   Reviewer__r.Email_Address__c,
                   Reviewer__r.Title__c,
                   Reviewer__r.First_Name__c,
                   Reviewer__r.Last_Name__c,
                   Reviewer__r.Firebase_UID__c,
                   Reviewer__r.Reviewer_Type__c,
                   Proposal__c,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Application_Stages__c,
                   Proposal__r.Project_Title__c,
                   Proposal__r.Abstract_of_proposed_work__c,
                   Proposal__r.Proposed_Research_highlighting_Elements__c, 
                   Scheme_Name__c,
                   Reviewer_Type__c,
                   Deadline_Date__c
            FROM Reviewer_Mapping__c
            WHERE Id IN :recordIds
        ];

        if (mappings.isEmpty()) {
            return;
        }

        /*
         * --------------------------------------------------------
         * COLLECT PROPOSAL IDS
         * --------------------------------------------------------
         */

        Set<Id> proposalIds = new Set<Id>();

        for (Reviewer_Mapping__c mapping : mappings) {
            if (mapping.Proposal__c != null) {
                proposalIds.add(mapping.Proposal__c);
            }
        }

        /*
         * --------------------------------------------------------
         * APPLICANT ASSOCIATION
         * --------------------------------------------------------
         */

        Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
            new Map<Id, Applicant_Proposal_Association__c>();

        if (!proposalIds.isEmpty()) {
            for (
                Applicant_Proposal_Association__c apa : [
                    SELECT Proposal__c,
                           Contact__r.Title__c,
                           Contact__r.Salutation,
                           Contact__r.FirstName,
                           Contact__r.LastName
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c IN :proposalIds
                ]
            ) {
                if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                    applicantByProposal.put(apa.Proposal__c, apa);
                }
            }
        }

        /*
         * --------------------------------------------------------
         * HOST ASSOCIATION
         * --------------------------------------------------------
         */

        Map<Id, Applicant_Host_Association__c> hostByProposal =
            new Map<Id, Applicant_Host_Association__c>();

        if (!proposalIds.isEmpty()) {
            for (
                Applicant_Host_Association__c aha : [
                    SELECT Proposal__c,
                           Host__r.Name
                    FROM Applicant_Host_Association__c
                    WHERE Proposal__c IN :proposalIds
                ]
            ) {
                if (!hostByProposal.containsKey(aha.Proposal__c)) {
                    hostByProposal.put(aha.Proposal__c, aha);
                }
            }
        }

        /*
         * --------------------------------------------------------
         * PROCESS EACH REVIEWER MAPPING
         * --------------------------------------------------------
         */

        for (Reviewer_Mapping__c mapping : mappings) {

            if (mapping.Reviewer__r == null || String.isBlank(mapping.Reviewer__r.Email_Address__c)) {
                continue;
            }

            /*
             * ----------------------------------------------------
             * PROPOSAL STAGE / REVIEWER TYPE VALIDATION
             * ----------------------------------------------------
             */

            String proposalStage = mapping.Proposal__r.Application_Stages__c;

            String expectedTypeForStage =
                (proposalStage == 'Prelims') ? 'Ex-Grantee' :
                (proposalStage == 'Full')    ? 'Peer' :
                null;

            if (
                String.isNotBlank(expectedTypeForStage) &&
                mapping.Reviewer__r.Reviewer_Type__c != expectedTypeForStage
            ) {
                System.debug(
                    'Skipping reviewer email - Reviewer type mismatch. ' +
                    'Stage: ' + proposalStage +
                    ', Reviewer Type: ' + mapping.Reviewer__r.Reviewer_Type__c
                );
                continue;
            }

            /*
             * ----------------------------------------------------
             * SELECT TEMPLATE
             * ----------------------------------------------------
             */

            String selectedTemplate = (proposalStage == 'Full')
                ? 'X19ReviewInvitation'
                : 'New_Proposal_Assignment';

            /*
             * ----------------------------------------------------
             * REVIEWER VALUES
             * ----------------------------------------------------
             */

            String reviewerId       = mapping.Reviewer__r.Id == null ? '' : String.valueOf(mapping.Reviewer__r.Id);
            String title            = mapping.Reviewer__r.Title__c == null ? '' : mapping.Reviewer__r.Title__c;
            String firstName        = mapping.Reviewer__r.First_Name__c == null ? '' : mapping.Reviewer__r.First_Name__c;
            String lastName         = mapping.Reviewer__r.Last_Name__c == null ? '' : mapping.Reviewer__r.Last_Name__c;
            String emailAddress     = mapping.Reviewer__r.Email_Address__c;
            String reviewerType     = mapping.Reviewer_Type__c == null ? '' : mapping.Reviewer_Type__c;
            String proposalIdText   = mapping.Proposal__r.Proposal_Id__c == null ? '' : mapping.Proposal__r.Proposal_Id__c;
            String schemeName       = mapping.Scheme_Name__c == null ? '' : mapping.Scheme_Name__c;
            String deadlineDate     = mapping.Deadline_Date__c == null ? '' : String.valueOf(mapping.Deadline_Date__c);
            String projectTitle     = mapping.Proposal__r.Project_Title__c == null ? '' : mapping.Proposal__r.Project_Title__c;
            String projectAbstract  = mapping.Proposal__r.Proposed_Research_highlighting_Elements__c  == null ? '' : mapping.Proposal__r.Proposed_Research_highlighting_Elements__c ;

            /*
             * ----------------------------------------------------
             * APPLICANT NAME
             * ----------------------------------------------------
             */

            String applicantName = '';

            Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(mapping.Proposal__c);

            if (applicantAssociation != null && applicantAssociation.Contact__r != null) {

                List<String> nameParts = new List<String>();

                String appTitle   = applicantAssociation.Contact__r.Title__c;
                String salutation = applicantAssociation.Contact__r.Salutation;

                if (String.isNotBlank(appTitle)) {
                    nameParts.add(appTitle);
                } else if (String.isNotBlank(salutation)) {
                    nameParts.add(salutation);
                }

                if (String.isNotBlank(applicantAssociation.Contact__r.FirstName)) {
                    nameParts.add(applicantAssociation.Contact__r.FirstName);
                }

                if (String.isNotBlank(applicantAssociation.Contact__r.LastName)) {
                    nameParts.add(applicantAssociation.Contact__r.LastName);
                }

                applicantName = String.join(nameParts, ' ');
            }

            /*
             * ----------------------------------------------------
             * HOST NAME
             * ----------------------------------------------------
             */

            String hostName = '';

            Applicant_Host_Association__c hostAssociation = hostByProposal.get(mapping.Proposal__c);

            if (hostAssociation != null && hostAssociation.Host__r != null) {
                hostName = hostAssociation.Host__r.Name;
            }

            /*
             * ----------------------------------------------------
             * PERSONALIZED URL
             * ----------------------------------------------------
             */

            String personalizedURL;

            if (String.isBlank(mapping.Reviewer__r.Firebase_UID__c)) {
                personalizedURL =
                    baseURL +
                    '?reviewerId=' + EncodingUtil.urlEncode(reviewerId, 'UTF-8') +
                    '&title=' + EncodingUtil.urlEncode(title, 'UTF-8') +
                    '&firstName=' + EncodingUtil.urlEncode(firstName, 'UTF-8') +
                    '&lastName=' + EncodingUtil.urlEncode(lastName, 'UTF-8') +
                    '&reviewerType=' + EncodingUtil.urlEncode(reviewerType, 'UTF-8') +
                    '&deadlineDate=' + EncodingUtil.urlEncode(deadlineDate, 'UTF-8') +
                    '&email=' + EncodingUtil.urlEncode(emailAddress, 'UTF-8');
            } else {
                personalizedURL = loginURL;
            }

            /*
             * ----------------------------------------------------
             * ACCEPT URL
             * ----------------------------------------------------
             */

            String encodedRedirect = EncodingUtil.urlEncode(personalizedURL, 'UTF-8');
            

            String acceptedURL =
                reactBaseUrl +
                'reviewer-action?proposalId=' + mapping.Proposal__c +
                '&reviewerId=' + reviewerId +
                '&reviewerMappingId=' + mapping.Id +
                '&actionType=Accepted' +
                '&redirectUrl=' + encodedRedirect;
			System.debug('AcceptedURL:---> '+acceptedURL);
            /*
             * ----------------------------------------------------
             * MERGE VALUES
             * ----------------------------------------------------
             *
             * These are passed to SESService.
             *
             * IMPORTANT:
             * Your SESService must replace these placeholders
             * in the template.
             * ----------------------------------------------------
             */

            Map<String, String> mergeValues = new Map<String, String>{
                'Reviewer_FirstName' => firstName,
                'Reviewer_LastName'  => lastName,
                'ProposalId'         => proposalIdText,
                'SchemeName'         => schemeName,
                'ApplicantName'      => applicantName,
                'HostInstitution'    => hostName,
                'ProjectTitle'       => projectTitle,
                'ProjectAbstract'    => projectAbstract,
                'ReviewerMappingId'  => String.valueOf(mapping.Id),
                'ReviewerId'         => reviewerId,
                'ProposalIdRecord'   => String.valueOf(mapping.Proposal__c),
                'ReviewerType'       => reviewerType,
                'DeadlineDate'       => deadlineDate,
                'PersonalizedURL'    => personalizedURL,
                'AcceptedURL'        => acceptedURL,
                'Email'              => emailAddress
            };

            System.debug('Reviewer Assignment Merge Values ==> ' + mergeValues);

            /*
             * ----------------------------------------------------
             * SEND THROUGH SES
             * ----------------------------------------------------
             */

            try {
                HttpResponse response = SESService.sendEmail(emailAddress, selectedTemplate, mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug(
                        'Reviewer assignment email sent successfully. ' +
                        'Mapping Id: ' + mapping.Id +
                        ', Email: ' + emailAddress +
                        ', Template: ' + selectedTemplate +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Reviewer assignment email failed. ' +
                        'Mapping Id: ' + mapping.Id +
                        ', Email: ' + emailAddress +
                        ', Template: ' + selectedTemplate +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Reviewer assignment email exception. ' +
                    'Mapping Id: ' + mapping.Id +
                    ', Email: ' + emailAddress +
                    ', Template: ' + selectedTemplate +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }
    private void processContactReferee() {    
        List<Additional_Partcipant__c> referees = [ SELECT Id, Proposal__c, Email__c, Title__c, First_Name__c, Last_Name__c,Roles__c FROM Additional_Partcipant__c WHERE Id IN :recordIds ];
        if (referees.isEmpty()) {
            return;
        }
        Set<Id> proposalIds = new Set<Id>();
        for (Additional_Partcipant__c referee : referees) {
            if (referee.Proposal__c != null) {
                proposalIds.add(referee.Proposal__c);
            }
        }
        Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
        if (!proposalIds.isEmpty()) {
            for (Applicant_Proposal_Association__c apa : [
                SELECT Id,
                       Proposal__c,
                       Contact__c,
                       Contact__r.Title__c,
                       Contact__r.Salutation,
                       Contact__r.FirstName,
                       Contact__r.LastName,
                       Contact__r.Email
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :proposalIds
            ]) {
                if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                    applicantByProposal.put(
                        apa.Proposal__c,
                        apa
                    );
                }
            }
        }
        List<Notification__c>notifContact = new List<Notification__c>();
        for (Additional_Partcipant__c referee : referees) {
            Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(referee.Proposal__c);
            if ( applicantAssociation == null || applicantAssociation.Contact__r == null || String.isBlank(applicantAssociation.Contact__r.Email) ) {
                System.debug('Skipping CONREFEREE email. ' + 'No Contact found for Proposal: ' + referee.Proposal__c);
                continue;
            }
            List<String> refereeNameParts = new List<String>();
            
    
            if (String.isNotBlank(referee.Title__c)) {
                refereeNameParts.add(referee.Title__c);
            }
    
            if (String.isNotBlank(referee.First_Name__c)) {
                refereeNameParts.add(referee.First_Name__c);
            }
    
            if (String.isNotBlank(referee.Last_Name__c)) {
                refereeNameParts.add(referee.Last_Name__c);
            }
    
            String refereeName =  String.join( refereeNameParts,   ' '  );
    
            Contact contact = applicantAssociation.Contact__r;
            
            Notification__c nc = new Notification__c();
            nc.Contact__c = applicantAssociation.Contact__c;
            nc.Expiry_Date__c = system.today().addDays(10);
            nc.Title__c = referee.Roles__c + ' Uploaded Document';
            nc.Description__c = 'Document has been Updated by ' +  refereeName;
            notifContact.add(nc);
            
    
            List<String> contactNameParts = new List<String>();
            if (String.isNotBlank(contact.Title__c)) {
                contactNameParts.add(contact.Title__c );
            } else if (String.isNotBlank(contact.Salutation)) {
                contactNameParts.add(
                    contact.Salutation
                );
            }
            if (String.isNotBlank(contact.FirstName)) {
                contactNameParts.add(
                    contact.FirstName
                );
            }
            if (String.isNotBlank(contact.LastName)) {
                contactNameParts.add(
                    contact.LastName
                );
            }
            String applicantName = String.join(contactNameParts, ' ');
    
            Map<String, String> mergeValues = new Map<String, String>{
                'ApplicantName' => applicantName,
                'RefereeName' =>  refereeName,
                'Role' => String.isNotBlank(referee.Roles__c) ? referee.Roles__c : 'Referee'
            };
            System.debug( 'CONREFEREE Merge Values ==> ' +  mergeValues );
            try {
    
                HttpResponse response = SESService.sendEmail(
                        contact.Email,
                        templateDeveloperName,
                        mergeValues
                    );
    
    
                if (
                    response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300
                ) {
    
                    System.debug(
                        'CONREFEREE email sent successfully. ' +
                        'Referee Id: ' + referee.Id +
                        ', Contact Id: ' + contact.Id +
                        ', Contact Email: ' + contact.Email
                    );
    
                } else {
    
                    System.debug(
                        'CONREFEREE email failed. ' +
                        'Referee Id: ' + referee.Id +
                        ', Contact Id: ' + contact.Id +
                        ', Status: ' +
                        (
                            response == null
                                ? 'NULL'
                                : String.valueOf(
                                    response.getStatusCode()
                                )
                        ) +
                        ', Body: ' +
                        (
                            response == null
                                ? ''
                                : response.getBody()
                        )
                    );
                }
    
            } catch (Exception ex) {
    
                System.debug(
                    'CONREFEREE email exception. ' +
                    'Referee Id: ' + referee.Id +
                    ', Contact Id: ' + contact.Id +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
        if (!notifContact.isEmpty()){
            insert notifContact;
        }

    }

    /*
     * ============================================================
     * PROPOSAL PARTICIPANT HOST
     * ============================================================
     */
    private void processProposalParticipantHost() {

        List<Proposal_Participant_Association__c> records = [
            SELECT Id,
                   Participant__c,
                   Participant__r.Salutation,
                   Participant__r.Title__c,
                   Participant__r.FirstName,
                   Participant__r.LastName,
                   Participant__r.Email,
                   Roles__c,
                   Proposal__c,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Yearly_Scheme__r.Scheme__c
            FROM Proposal_Participant_Association__c
            WHERE Id IN :recordIds
        ];

        List<Proposal_Participant_Association__c> recordsToUpdate = new List<Proposal_Participant_Association__c>();
        List<Notification__c> notificationsToInsert = new List<Notification__c>();

        for (Proposal_Participant_Association__c ppa : records) {

            // Portal notification for the participant, created alongside the invitation email
            // (inserted after the loop - SES callouts below can't follow a DML statement).
            if (ppa.Participant__c != null) {
                String roleLabel = String.isNotBlank(ppa.Roles__c) ? ppa.Roles__c : 'Participant';
                String proposalId = ppa.Proposal__r != null ? ppa.Proposal__r.Proposal_Id__c : null;

                Notification__c notif = new Notification__c();
                notif.Contact__c = ppa.Participant__c;
                notif.For_all__c = false;
                notif.Title__c = 'Added as ' + roleLabel;
                notif.Description__c = 'You have been added as ' + roleLabel + ' for proposal '
                    + (String.isNotBlank(proposalId) ? proposalId : '') + '.';
                notif.Expiry_Date__c = Date.today().addDays(10);
                notificationsToInsert.add(notif);
            }

            String toEmail = ppa.Participant__r != null ? ppa.Participant__r.Email : null;

            if (String.isBlank(toEmail)) {
                continue;
            }

            String title = String.isNotBlank(ppa.Participant__r.Salutation)
                ? ppa.Participant__r.Salutation
                : ppa.Participant__r.Title__c;

            String invitationLink = invitationLinks.get(ppa.Id);

            Map<String, String> mergeValues = new Map<String, String>{
                'Title'          => title,
                'FirstName'      => ppa.Participant__r.FirstName,
                'LastName'       => ppa.Participant__r.LastName,
                'ProposalId'     => ppa.Proposal__r != null ? ppa.Proposal__r.Proposal_Id__c : null,
                'SchemeName'     => ppa.Proposal__r != null ? ppa.Proposal__r.Yearly_Scheme__r.Scheme__c : null,
                'Email'          => toEmail,
                'InvitationLink' => invitationLink
            };

            System.debug('Proposal Participant Host Merge Values ==> ' + mergeValues);

            Boolean emailSent = false;

            try {
                HttpResponse response = SESService.sendEmail(toEmail, templateDeveloperName, mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    emailSent = true;
                    System.debug(
                        'Proposal Participant host invitation email sent successfully. ' +
                        'Record Id: ' + ppa.Id +
                        ', Email: ' + toEmail +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Proposal Participant host invitation email failed. ' +
                        'Record Id: ' + ppa.Id +
                        ', Email: ' + toEmail +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Proposal Participant host invitation email exception. ' +
                    'Record Id: ' + ppa.Id +
                    ', Email: ' + toEmail +
                    ', Error: ' + ex.getMessage()
                );
            }

            recordsToUpdate.add(
                new Proposal_Participant_Association__c(
                    Id = ppa.Id,
                    Invitation_Link__c = invitationLink,
                    Email_Sent__c = emailSent
                )
            );
        }

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }
        if (!recordsToUpdate.isEmpty()) {
            update recordsToUpdate;
        }
    }

    /*
     * ============================================================
     * NOMINEE INVITATION
     * ============================================================
     * recordIds here are Applicant_Proposal_Association__c Ids (Type__c = 'Nominee'),
     * enqueued from ApplicantProposalAssociationHandler.sendNomineeInvitationEmails
     * as soon as the APA is created. Mirrors processProposalParticipantHost above:
     * the email goes to the Contact tagged on the APA (Contact__r.Email).
     */
    private void processNomineeInvitation() {

        List<Applicant_Proposal_Association__c> records = [
            SELECT Id,
                   Contact__c,
                   Contact__r.Salutation,
                   Contact__r.Title__c,
                   Contact__r.FirstName,
                   Contact__r.LastName,
                   Contact__r.Email,
                   Proposal__c,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Yearly_Scheme__r.Scheme__c
            FROM Applicant_Proposal_Association__c
            WHERE Id IN :recordIds
            AND Type__c = 'Nominee'
        ];

        for (Applicant_Proposal_Association__c apa : records) {

            String toEmail = apa.Contact__r != null ? apa.Contact__r.Email : null;

            if (String.isBlank(toEmail)) {
                System.debug('Skipping NOMINEE_INVITATION - no Contact email for APA: ' + apa.Id);
                continue;
            }

            String title = String.isNotBlank(apa.Contact__r.Salutation)
                ? apa.Contact__r.Salutation
                : apa.Contact__r.Title__c;

            String schemeName = (apa.Proposal__r != null && apa.Proposal__r.Yearly_Scheme__r != null)
                ? apa.Proposal__r.Yearly_Scheme__r.Scheme__c
                : '';

            Map<String, String> mergeValues = new Map<String, String>{
                'Title'          => title,
                'FirstName'      => apa.Contact__r.FirstName,
                'LastName'       => apa.Contact__r.LastName,
                'ProposalId'     => apa.Proposal__r != null ? apa.Proposal__r.Proposal_Id__c : '',
                'SchemeName'     => schemeName,
                'Email'          => toEmail,
                'InvitationLink' => invitationLinks.get(apa.Id)
            };

            System.debug('Nominee Invitation Merge Values ==> ' + mergeValues);

            try {
                HttpResponse response = SESService.sendEmail(toEmail, templateDeveloperName, mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug(
                        'Nominee invitation email sent successfully. ' +
                        'APA Id: ' + apa.Id +
                        ', Email: ' + toEmail +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Nominee invitation email failed. ' +
                        'APA Id: ' + apa.Id +
                        ', Email: ' + toEmail +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Nominee invitation email exception. ' +
                    'APA Id: ' + apa.Id +
                    ', Email: ' + toEmail +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }

    /*
     * ============================================================
     * FULL APPLICATION ELIGIBLE
     * ============================================================
     * recordIds here are Proposal__c Ids (not a child object) - see
     * ProposalTriggerHandler.notifyApplicantOnFullApplicationEligibility, which enqueues this
     * job as soon as Proposal_Status__c becomes 'Full Application'. Mirrors
     * processWOHICollaboration above: creates the in-app Notification__c here (the
     * After_Insert_Notification_Create_Notification_Status flow creates the matching
     * Notification_Status__c automatically) and sends the email via SESService in the same pass.
     */
    private void processFullApplicationEligible() {

        List<Proposal__c> proposals = [
            SELECT Id,
                   Proposal_Id__c,
                   Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id IN :recordIds
        ];

        if (proposals.isEmpty()) {
            return;
        }

        Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
            new Map<Id, Applicant_Proposal_Association__c>();

        for (
            Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c,
                       Contact__c,
                       Contact__r.Title__c,
                       Contact__r.Salutation,
                       Contact__r.FirstName,
                       Contact__r.LastName,
                       Contact__r.Email
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :recordIds
                AND Contact__c != null
                ORDER BY CreatedDate ASC
            ]
        ) {
            if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                applicantByProposal.put(apa.Proposal__c, apa);
            }
        }

        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String reactBaseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c)) ? reactSiteLink.URL_Value__c : '';
        if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
            reactBaseUrl += '/';
        }
        String portalLoginURL = reactBaseUrl + 'login';

        List<Notification__c> notificationsToInsert = new List<Notification__c>();

        for (Proposal__c proposal : proposals) {

            Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(proposal.Id);
            if (applicantAssociation == null || applicantAssociation.Contact__r == null) {
                System.debug('Skipping FULL_APPLICATION_ELIGIBLE - no Applicant found for Proposal: ' + proposal.Id);
                continue;
            }

            Contact contact = applicantAssociation.Contact__r;

            String proposalIdText = proposal.Proposal_Id__c == null ? '' : proposal.Proposal_Id__c;
            String schemeName = (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null)
                ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name
                : '';

            List<String> nameParts = new List<String>();
            if (String.isNotBlank(contact.Title__c)) {
                nameParts.add(contact.Title__c);
            } else if (String.isNotBlank(contact.Salutation)) {
                nameParts.add(contact.Salutation);
            }
            if (String.isNotBlank(contact.FirstName)) {
                nameParts.add(contact.FirstName);
            }
            if (String.isNotBlank(contact.LastName)) {
                nameParts.add(contact.LastName);
            }
            String applicantName = String.join(nameParts, ' ');

            Notification__c notif = new Notification__c();
            notif.Contact__c = applicantAssociation.Contact__c;
            notif.Title__c = 'Eligible for Full Application';
            notif.Description__c = 'Your proposal ' + proposalIdText + ' is now eligible for the Full Application stage under ' + schemeName + '.';
            notif.Expiry_Date__c = System.today().addDays(10);
            notificationsToInsert.add(notif);

            if (String.isBlank(contact.Email)) {
                System.debug('Skipping FULL_APPLICATION_ELIGIBLE email - no Contact email for Proposal: ' + proposal.Id);
                continue;
            }

            Map<String, String> mergeValues = new Map<String, String>{
                'Applicant_Name' => applicantName,
                'ProposalId'     => proposalIdText,
                'SchemeName'     => schemeName,
                'PortalLink'     => portalLoginURL
            };

            System.debug('Full Application Eligible Merge Values ==> ' + mergeValues);

            try {
                HttpResponse response = SESService.sendEmail(contact.Email, 'Eligible_for_Full_Stage_Email_Template', mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug(
                        'Full Application eligible email sent successfully. ' +
                        'Proposal Id: ' + proposal.Id +
                        ', Email: ' + contact.Email +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Full Application eligible email failed. ' +
                        'Proposal Id: ' + proposal.Id +
                        ', Email: ' + contact.Email +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Full Application eligible email exception. ' +
                    'Proposal Id: ' + proposal.Id +
                    ', Email: ' + contact.Email +
                    ', Error: ' + ex.getMessage()
                );
            }
        }

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }
    }

    /*
     * ============================================================
     * PROPOSAL PARTICIPANT DOCUMENT SUBMITTED
     * ============================================================
     * recordIds here are Proposal_Participant_Association__c Ids - enqueued from
     * ProposalParticipantTriggerHandler.createDocumentUploadedNotifications, at the same
     * moment (Document_Uploaded__c just flipped to true) that already creates the
     * Notification__c for this event - this just adds the matching applicant-facing email.
     */
    private void processProposalParticipantDocumentSubmitted() {

        List<Proposal_Participant_Association__c> ppas = [
            SELECT Id, Roles__c, Proposal__c, Proposal__r.Proposal_Id__c, Participant__r.Name
            FROM Proposal_Participant_Association__c
            WHERE Id IN :recordIds
        ];

        if (ppas.isEmpty()) {
            return;
        }

        Set<Id> proposalIds = new Set<Id>();
        for (Proposal_Participant_Association__c ppa : ppas) {
            if (ppa.Proposal__c != null) {
                proposalIds.add(ppa.Proposal__c);
            }
        }

        Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
            new Map<Id, Applicant_Proposal_Association__c>();

        if (!proposalIds.isEmpty()) {
            for (
                Applicant_Proposal_Association__c apa : [
                    SELECT Proposal__c,
                           Contact__c,
                           Contact__r.Title__c,
                           Contact__r.Salutation,
                           Contact__r.FirstName,
                           Contact__r.LastName,
                           Contact__r.Email
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c IN :proposalIds
                    AND Contact__c != null
                    ORDER BY CreatedDate ASC
                ]
            ) {
                if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                    applicantByProposal.put(apa.Proposal__c, apa);
                }
            }
        }

        for (Proposal_Participant_Association__c ppa : ppas) {

            Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(ppa.Proposal__c);
            if (applicantAssociation == null || applicantAssociation.Contact__r == null || String.isBlank(applicantAssociation.Contact__r.Email)) {
                System.debug('Skipping PPA_DOCUMENT_SUBMITTED email - no Applicant email for Proposal: ' + ppa.Proposal__c);
                continue;
            }

            Contact contact = applicantAssociation.Contact__r;

            List<String> nameParts = new List<String>();
            if (String.isNotBlank(contact.Title__c)) {
                nameParts.add(contact.Title__c);
            } else if (String.isNotBlank(contact.Salutation)) {
                nameParts.add(contact.Salutation);
            }
            if (String.isNotBlank(contact.FirstName)) {
                nameParts.add(contact.FirstName);
            }
            if (String.isNotBlank(contact.LastName)) {
                nameParts.add(contact.LastName);
            }
            String applicantName = String.join(nameParts, ' ');

            String roleLabel = String.isNotBlank(ppa.Roles__c) ? ppa.Roles__c : 'Participant';
            String participantName = (ppa.Participant__r != null && String.isNotBlank(ppa.Participant__r.Name))
                ? ppa.Participant__r.Name
                : '';
            String proposalIdText = (ppa.Proposal__r != null && String.isNotBlank(ppa.Proposal__r.Proposal_Id__c))
                ? ppa.Proposal__r.Proposal_Id__c
                : '';

            Map<String, String> mergeValues = new Map<String, String>{
                'Applicant_Name'   => applicantName,
                'Role'             => roleLabel,
                'Participant_Name' => participantName,
                'ProposalId'       => proposalIdText
            };

            System.debug('PPA Document Submitted Merge Values ==> ' + mergeValues);

            try {
                HttpResponse response = SESService.sendEmail(contact.Email, 'Proposal_Participant_Document_Submitted_Email_Template', mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug(
                        'PPA Document Submitted email sent successfully. ' +
                        'PPA Id: ' + ppa.Id +
                        ', Email: ' + contact.Email +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'PPA Document Submitted email failed. ' +
                        'PPA Id: ' + ppa.Id +
                        ', Email: ' + contact.Email +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'PPA Document Submitted email exception. ' +
                    'PPA Id: ' + ppa.Id +
                    ', Email: ' + contact.Email +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }

    /*
     * ============================================================
     * SUPERVISOR FULL SUBMISSION
     * ============================================================
     * recordIds here are Proposal__c Ids - enqueued from
     * ProposalTriggerHandler.notifySupervisorFullSubmission as soon as
     * Peer_Application_Stage__c transitions to 'Final Submit'. The Supervisor's name isn't
     * on the Proposal itself - it's looked up fresh here from
     * Proposal_Participant_Association__c (Roles__c = 'Supervisor'), taking the most
     * recently created one per Proposal if more than one exists.
     */
    private void processSupervisorFullSubmission() {

        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Id__c, Application_Stages__c, RecordType.DeveloperName
            FROM Proposal__c
            WHERE Id IN :recordIds
        ];

        if (proposals.isEmpty()) {
            return;
        }

        // Intermediate-level schemes have a Sponsor instead of a Supervisor.
        Set<String> sponsorRecordTypes = new Set<String>{
            'Clinical_and_Public_Health_Intermediate_Research_Fellowship_CPHI',
            'Intermediate_Fellowship_Basic'
        };
        Map<Id, String> roleByProposal = new Map<Id, String>();
        Set<String> rolesNeeded = new Set<String>();
        for (Proposal__c proposal : proposals) {
            String role = (proposal.RecordType != null && sponsorRecordTypes.contains(proposal.RecordType.DeveloperName))
                ? 'Sponsor'
                : 'Supervisor';
            roleByProposal.put(proposal.Id, role);
            rolesNeeded.add(role);
        }

        Map<Id, String> supervisorNameByProposal = new Map<Id, String>();
        for (
            Proposal_Participant_Association__c ppa : [
                SELECT Proposal__c, Roles__c, Participant__r.Name
                FROM Proposal_Participant_Association__c
                WHERE Proposal__c IN :recordIds
                AND Roles__c IN :rolesNeeded
                ORDER BY CreatedDate DESC
            ]
        ) {
            // A proposal can only use the role its record type maps to.
            if (ppa.Roles__c != roleByProposal.get(ppa.Proposal__c)) {
                continue;
            }
            if (!supervisorNameByProposal.containsKey(ppa.Proposal__c)) {
                supervisorNameByProposal.put(
                    ppa.Proposal__c,
                    ppa.Participant__r != null ? ppa.Participant__r.Name : null
                );
            }
        }

        Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
            new Map<Id, Applicant_Proposal_Association__c>();

        for (
            Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c,
                       Contact__c,
                       Contact__r.Title__c,
                       Contact__r.Salutation,
                       Contact__r.FirstName,
                       Contact__r.LastName,
                       Contact__r.Email
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :recordIds
                AND Contact__c != null
                ORDER BY CreatedDate ASC
            ]
        ) {
            if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                applicantByProposal.put(apa.Proposal__c, apa);
            }
        }

        List<Notification__c> notificationsToInsert = new List<Notification__c>();

        for (Proposal__c proposal : proposals) {

            String roleName = roleByProposal.get(proposal.Id);
            String supervisorName = supervisorNameByProposal.get(proposal.Id);
            if (String.isBlank(supervisorName)) {
                System.debug('Skipping SUPERVISOR_FULL_SUBMISSION email - no ' + roleName + ' found for Proposal: ' + proposal.Id);
                continue;
            }

            Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(proposal.Id);
            if (applicantAssociation == null || applicantAssociation.Contact__r == null || String.isBlank(applicantAssociation.Contact__r.Email)) {
                System.debug('Skipping SUPERVISOR_FULL_SUBMISSION email - no Applicant email for Proposal: ' + proposal.Id);
                continue;
            }

            Contact contact = applicantAssociation.Contact__r;

            List<String> nameParts = new List<String>();
            if (String.isNotBlank(contact.Title__c)) {
                nameParts.add(contact.Title__c);
            } else if (String.isNotBlank(contact.Salutation)) {
                nameParts.add(contact.Salutation);
            }
            if (String.isNotBlank(contact.FirstName)) {
                nameParts.add(contact.FirstName);
            }
            if (String.isNotBlank(contact.LastName)) {
                nameParts.add(contact.LastName);
            }
            String applicantName = String.join(nameParts, ' ');

            String proposalIdText = String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : '';
            String applicationStage = String.isNotBlank(proposal.Application_Stages__c) ? proposal.Application_Stages__c : 'Full';

            Notification__c notif = new Notification__c();
            notif.Contact__c = applicantAssociation.Contact__c;
            notif.Title__c = 'Full Application Submitted';
            notif.Description__c = 'Your ' + roleName + ' (' + supervisorName + ') has submitted the Full Application.';
            notif.Expiry_Date__c = System.today().addDays(10);
            notificationsToInsert.add(notif);

            Map<String, String> mergeValues = new Map<String, String>{
                'Applicant_Name'   => applicantName,
                'Supervisor_Name'  => supervisorName,
                'Role_Name'        => roleName,
                'ApplicationStage' => applicationStage,
                'ProposalId'       => proposalIdText
            };

            System.debug('Supervisor Full Submission Merge Values ==> ' + mergeValues);

            try {
                HttpResponse response = SESService.sendEmail(contact.Email, 'Supervisor_Full_Submission_Email_Template', mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug(
                        'Supervisor Full Submission email sent successfully. ' +
                        'Proposal Id: ' + proposal.Id +
                        ', Email: ' + contact.Email +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Supervisor Full Submission email failed. ' +
                        'Proposal Id: ' + proposal.Id +
                        ', Email: ' + contact.Email +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Supervisor Full Submission email exception. ' +
                    'Proposal Id: ' + proposal.Id +
                    ', Email: ' + contact.Email +
                    ', Error: ' + ex.getMessage()
                );
            }
        }

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }
    }

    /*
     * ============================================================
     * SUPERVISOR / SPONSOR FINAL SUBMIT REQUEST
     * ============================================================
     * recordIds here are Proposal__c Ids - enqueued from
     * ProposalTriggerHandler.notifySupervisorToFinalSubmit as soon as
     * Peer_Application_Stage__c transitions to 'Applicant Submitted'. The Supervisor (ECF/CPHE
     * record types) or Sponsor (IF/CPHI record types) is looked up from
     * Proposal_Participant_Association__c (most recently created one for the role) and emailed
     * through SES, asking them to do the Final Submit. One template serves both roles via
     * the {{Role_Name}} merge value.
     */
    private void processSupervisorFinalSubmitRequest() {

        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Id__c, Application_Stages__c, RecordType.DeveloperName
            FROM Proposal__c
            WHERE Id IN :recordIds
        ];

        if (proposals.isEmpty()) {
            return;
        }

        Set<String> sponsorRecordTypes = new Set<String>{
            'Clinical_and_Public_Health_Intermediate_Research_Fellowship_CPHI',
            'Intermediate_Fellowship_Basic'
        };
        Set<String> supervisorRecordTypes = new Set<String>{
            'Clinical_and_Public_Health_Early_Career_Research_Fellowship_CPHE',
            'Early_Career_Fellowship_Basic_ECF'
        };

        Map<Id, String> roleByProposal = new Map<Id, String>();
        Set<String> rolesNeeded = new Set<String>();
        for (Proposal__c proposal : proposals) {
            String recordTypeName = proposal.RecordType != null ? proposal.RecordType.DeveloperName : null;
            String role;
            if (sponsorRecordTypes.contains(recordTypeName)) {
                role = 'Sponsor';
            } else if (supervisorRecordTypes.contains(recordTypeName)) {
                role = 'Supervisor';
            } else {
                System.debug('Skipping SUPERVISOR_FINAL_SUBMIT_REQUEST email - unsupported RecordType ' + recordTypeName + ' for Proposal: ' + proposal.Id);
                continue;
            }
            roleByProposal.put(proposal.Id, role);
            rolesNeeded.add(role);
        }

        if (roleByProposal.isEmpty()) {
            return;
        }

        Map<Id, Contact> recipientByProposal = new Map<Id, Contact>();
        for (
            Proposal_Participant_Association__c ppa : [
                SELECT Proposal__c, Roles__c, Participant__r.Name, Participant__r.Email
                FROM Proposal_Participant_Association__c
                WHERE Proposal__c IN :roleByProposal.keySet()
                AND Roles__c IN :rolesNeeded
                ORDER BY CreatedDate DESC
            ]
        ) {
            if (ppa.Roles__c != roleByProposal.get(ppa.Proposal__c)) {
                continue;
            }
            if (!recipientByProposal.containsKey(ppa.Proposal__c)) {
                recipientByProposal.put(ppa.Proposal__c, ppa.Participant__r);
            }
        }

        Map<Id, Contact> applicantByProposal = new Map<Id, Contact>();
        for (
            Applicant_Proposal_Association__c apa : [
                SELECT Proposal__c,
                       Contact__r.Title__c,
                       Contact__r.Salutation,
                       Contact__r.FirstName,
                       Contact__r.LastName
                FROM Applicant_Proposal_Association__c
                WHERE Proposal__c IN :roleByProposal.keySet()
                AND Contact__c != null
                ORDER BY CreatedDate ASC
            ]
        ) {
            if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                applicantByProposal.put(apa.Proposal__c, apa.Contact__r);
            }
        }

        for (Proposal__c proposal : proposals) {

            String roleName = roleByProposal.get(proposal.Id);
            if (roleName == null) {
                continue;
            }

            Contact recipient = recipientByProposal.get(proposal.Id);
            if (recipient == null || String.isBlank(recipient.Email)) {
                System.debug('Skipping SUPERVISOR_FINAL_SUBMIT_REQUEST email - no ' + roleName + ' email for Proposal: ' + proposal.Id);
                continue;
            }

            String applicantName = '';
            Contact applicant = applicantByProposal.get(proposal.Id);
            if (applicant != null) {
                List<String> nameParts = new List<String>();
                if (String.isNotBlank(applicant.Title__c)) {
                    nameParts.add(applicant.Title__c);
                } else if (String.isNotBlank(applicant.Salutation)) {
                    nameParts.add(applicant.Salutation);
                }
                if (String.isNotBlank(applicant.FirstName)) {
                    nameParts.add(applicant.FirstName);
                }
                if (String.isNotBlank(applicant.LastName)) {
                    nameParts.add(applicant.LastName);
                }
                applicantName = String.join(nameParts, ' ');
            }

            Map<String, String> mergeValues = new Map<String, String>{
                'Recipient_Name'   => recipient.Name,
                'Role_Name'        => roleName,
                'Applicant_Name'   => applicantName,
                'ApplicationStage' => String.isNotBlank(proposal.Application_Stages__c) ? proposal.Application_Stages__c : 'Full',
                'ProposalId'       => String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : ''
            };

            try {
                HttpResponse response = SESService.sendEmail(recipient.Email, 'Supervisor_Final_Submit_Request_Email_Template', mergeValues);

                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug('Final Submit request email sent. Proposal Id: ' + proposal.Id + ', Role: ' + roleName + ', Email: ' + recipient.Email);
                } else {
                    System.debug(
                        'Final Submit request email failed. Proposal Id: ' + proposal.Id +
                        ', Email: ' + recipient.Email +
                        ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                        ', Body: ' + (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug('Final Submit request email exception. Proposal Id: ' + proposal.Id + ', Email: ' + recipient.Email + ', Error: ' + ex.getMessage());
            }
        }
    }

    /*
     * ============================================================
     * NOMINEE CV COMPLETED (notifies the Supervisor)
     * ============================================================
     * recordIds here are Applicant_Proposal_Association__c Ids (Type__c = 'Nominee') - enqueued
     * from NotificationHandler.notifySupervisorOnNomineeCVCompletion as soon as the Nominee's
     * 'Applicant CV' Scheme_Section__c gets Data_Filled_Successfully__c = true. Every
     * Proposal_Participant_Association__c with Roles__c = 'Supervisor' on the APA's Proposal
     * gets a Notification__c (against the Participant__c Contact) and an SES email.
     */
    private void processNomineeCVCompleted() {

        List<Applicant_Proposal_Association__c> apas = [
            SELECT Id,
                   Proposal__c,
                   Proposal__r.Proposal_Id__c,
                   Proposal__r.Application_Stages__c,
                   Contact__r.Title__c,
                   Contact__r.Salutation,
                   Contact__r.FirstName,
                   Contact__r.LastName
            FROM Applicant_Proposal_Association__c
            WHERE Id IN :recordIds
            AND Type__c = 'Nominee'
            AND Proposal__c != null
        ];

        if (apas.isEmpty()) {
            return;
        }

        Set<Id> proposalIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : apas) {
            proposalIds.add(apa.Proposal__c);
        }

        Map<Id, List<Proposal_Participant_Association__c>> supervisorsByProposal =
            new Map<Id, List<Proposal_Participant_Association__c>>();
        for (
            Proposal_Participant_Association__c ppa : [
                SELECT Proposal__c,
                       Participant__c,
                       Participant__r.Name,
                       Participant__r.Email
                FROM Proposal_Participant_Association__c
                WHERE Proposal__c IN :proposalIds
                AND Roles__c = 'Supervisor'
                AND Participant__c != null
                ORDER BY CreatedDate ASC
            ]
        ) {
            if (!supervisorsByProposal.containsKey(ppa.Proposal__c)) {
                supervisorsByProposal.put(ppa.Proposal__c, new List<Proposal_Participant_Association__c>());
            }
            supervisorsByProposal.get(ppa.Proposal__c).add(ppa);
        }

        List<Notification__c> notificationsToInsert = new List<Notification__c>();

        for (Applicant_Proposal_Association__c apa : apas) {

            List<Proposal_Participant_Association__c> supervisors = supervisorsByProposal.get(apa.Proposal__c);
            if (supervisors == null || supervisors.isEmpty()) {
                System.debug('Skipping NOMINEE_CV_COMPLETED - no Supervisor found for Proposal: ' + apa.Proposal__c);
                continue;
            }

            String nomineeName = '';
            if (apa.Contact__r != null) {
                List<String> nameParts = new List<String>();
                if (String.isNotBlank(apa.Contact__r.Title__c)) {
                    nameParts.add(apa.Contact__r.Title__c);
                } else if (String.isNotBlank(apa.Contact__r.Salutation)) {
                    nameParts.add(apa.Contact__r.Salutation);
                }
                if (String.isNotBlank(apa.Contact__r.FirstName)) {
                    nameParts.add(apa.Contact__r.FirstName);
                }
                if (String.isNotBlank(apa.Contact__r.LastName)) {
                    nameParts.add(apa.Contact__r.LastName);
                }
                nomineeName = String.join(nameParts, ' ');
            }

            String proposalIdText = String.isNotBlank(apa.Proposal__r.Proposal_Id__c) ? apa.Proposal__r.Proposal_Id__c : '';
            String applicationStage = String.isNotBlank(apa.Proposal__r.Application_Stages__c) ? apa.Proposal__r.Application_Stages__c : '';

            for (Proposal_Participant_Association__c ppa : supervisors) {

                Notification__c notif = new Notification__c();
                notif.Contact__c = ppa.Participant__c;
                notif.Title__c = 'Nominee CV Completed';
                notif.Description__c = 'The Applicant CV of nominee ' + nomineeName + ' has been completed for proposal ' + proposalIdText + '.';
                notif.Expiry_Date__c = System.today().addDays(10);
                notificationsToInsert.add(notif);

                String toEmail = ppa.Participant__r != null ? ppa.Participant__r.Email : null;
                if (String.isBlank(toEmail)) {
                    System.debug('Skipping NOMINEE_CV_COMPLETED email - no Supervisor email for Proposal: ' + apa.Proposal__c);
                    continue;
                }

                Map<String, String> mergeValues = new Map<String, String>{
                    'Supervisor_Name'  => ppa.Participant__r.Name,
                    'Nominee_Name'     => nomineeName,
                    'ApplicationStage' => applicationStage,
                    'ProposalId'       => proposalIdText
                };

                System.debug('Nominee CV Completed Merge Values ==> ' + mergeValues);

                try {
                    HttpResponse response = SESService.sendEmail(toEmail, 'Nominee_CV_Completed_Supervisor_Email_Template', mergeValues);

                    if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                        System.debug('Nominee CV Completed email sent. APA Id: ' + apa.Id + ', Email: ' + toEmail);
                    } else {
                        System.debug(
                            'Nominee CV Completed email failed. APA Id: ' + apa.Id +
                            ', Email: ' + toEmail +
                            ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
                            ', Body: ' + (response == null ? '' : response.getBody())
                        );
                    }
                } catch (Exception ex) {
                    System.debug('Nominee CV Completed email exception. APA Id: ' + apa.Id + ', Email: ' + toEmail + ', Error: ' + ex.getMessage());
                }
            }
        }

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
        }
    }

    /*
     * ============================================================
     * REVIEWER MAPPING APPROVED
     * ============================================================
     * recordIds here are Reviewer_Mapping__c Ids - see
     * ReviewerMappingTriggerHandler.handleAfterUpdate, which enqueues this job as soon as
     * Grant_Member_Status__c becomes 'Approved'. Ported from the old
     * ReviewerController.sendReviewerAssignmentEmails (previously called synchronously, right
     * after Reviewer_Mapping__c creation) - same templates, same personalized-link logic, same
     * manual {!Object.Field}-style placeholder replacement. Moved here so it (a) runs async in
     * a context that allows the callout-adjacent Messaging.sendEmail work without risking the
     * record creation transaction, and (b) fires at the new trigger point - approval, not
     * creation - and any failure here only fails this queued job, never the caller's DML.
     */
    private void processReviewerMappingApproved() {

        List<Reviewer_Mapping__c> mappings = [
            SELECT Id, Reviewer__r.Email_Address__c, Reviewer__r.Title__c, Reviewer__r.First_Name__c, Reviewer__r.Last_Name__c,
                   Proposal__r.Proposal_Id__c, Scheme_Name__c, Reviewer__r.Firebase_UID__c, Reviewer__r.Reviewer_Type__c,
                   Proposal__r.Application_Stages__c, Proposal__r.Project_Title__c, Deadline_Date__c,
                   Proposal__r.Abstract_of_proposed_work__c, Proposal__r.Proposed_Research_highlighting_Elements__c,
                   Reviewer_Type__c, Proposal__c
            FROM Reviewer_Mapping__c
            WHERE Id IN :recordIds
        ];

        if (mappings.isEmpty()) {
            return;
        }

        Map<String, EmailTemplate> templateMap = new Map<String, EmailTemplate>();
        for (EmailTemplate et : [
            SELECT Id, DeveloperName, Subject, Body, HtmlValue
            FROM EmailTemplate
            WHERE DeveloperName IN ('New_Proposal_Assignment', 'X19ReviewInvitation')
            AND IsActive = true
        ]) {
            templateMap.put(et.DeveloperName, et);
        }

        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String reactBaseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c)) ? reactSiteLink.URL_Value__c : '';
        if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
            reactBaseUrl += '/';
        }
        System.debug('reactBaseUrl'+reactBaseUrl);
        String baseURL = reactBaseUrl + 'reviewer_register_verifyemail';
        String loginURL = reactBaseUrl + 'login';

        Set<Id> proposalIds = new Set<Id>();
        for (Reviewer_Mapping__c mapping : mappings) {
            if (mapping.Proposal__c != null) {
                proposalIds.add(mapping.Proposal__c);
            }
        }

        Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__r.Title__c, Contact__r.Salutation, Contact__r.FirstName, Contact__r.LastName
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds
            ORDER BY CreatedDate ASC
        ]) {
            if (!applicantByProposal.containsKey(apa.Proposal__c)) {
                applicantByProposal.put(apa.Proposal__c, apa);
            }
        }

        Map<Id, Applicant_Host_Association__c> hostByProposal = new Map<Id, Applicant_Host_Association__c>();
        for (Applicant_Host_Association__c aha : [
            SELECT Proposal__c, Host__r.Name
            FROM Applicant_Host_Association__c
            WHERE Proposal__c IN :proposalIds
        ]) {
            if (!hostByProposal.containsKey(aha.Proposal__c)) {
                hostByProposal.put(aha.Proposal__c, aha);
            }
        }

        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        List<Id> mappingIdsByEmail = new List<Id>();

        for (Reviewer_Mapping__c mapping : mappings) {

            if (mapping.Reviewer__r == null || String.isBlank(mapping.Reviewer__r.Email_Address__c)) {
                System.debug('Skipping reviewer assignment email - no Reviewer email for mapping: ' + mapping.Id);
                continue;
            }

            // Defense-in-depth: only email a reviewer whose Reviewer_Type__c actually matches
            // the proposal's stage (Prelims -> Ex-Grantee, Full -> Peer).
            String proposalStage = mapping.Proposal__r != null ? mapping.Proposal__r.Application_Stages__c : null;
            String expectedTypeForStage = (proposalStage == 'Prelims')
                ? 'Ex-Grantee'
                : (proposalStage == 'Full') ? 'Peer' : null;
            if (String.isNotBlank(expectedTypeForStage) && mapping.Reviewer__r.Reviewer_Type__c != expectedTypeForStage) {
                System.debug('Skipping reviewer assignment email - Reviewer_Type__c mismatch for stage ' + proposalStage
                    + ': ' + mapping.Reviewer__r.Reviewer_Type__c);
                continue;
            }

            EmailTemplate template = (proposalStage == 'Full')
                ? templateMap.get('X19ReviewInvitation')
                : templateMap.get('New_Proposal_Assignment');
            if (template == null) {
                System.debug('Skipping reviewer assignment email - template not found/active for stage ' + proposalStage);
                continue;
            }

            String emailHtml = template.HtmlValue == null ? '' : template.HtmlValue;
            String emailText = template.Body == null ? '' : template.Body;
            String reviewerId = mapping.Reviewer__r.Id == null ? '' : String.valueOf(mapping.Reviewer__r.Id);
            String title = mapping.Reviewer__r.Title__c == null ? '' : mapping.Reviewer__r.Title__c;
            String firstName = mapping.Reviewer__r.First_Name__c == null ? '' : mapping.Reviewer__r.First_Name__c;
            String lastName = mapping.Reviewer__r.Last_Name__c == null ? '' : mapping.Reviewer__r.Last_Name__c;
            String emailAddress = mapping.Reviewer__r.Email_Address__c;
            String proposalIdText = mapping.Proposal__r.Proposal_Id__c == null ? '' : mapping.Proposal__r.Proposal_Id__c;
            String schemeName = mapping.Scheme_Name__c == null ? '' : mapping.Scheme_Name__c;

            String applicantName = '';
            Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(mapping.Proposal__c);
            if (applicantAssociation != null && applicantAssociation.Contact__r != null) {
                List<String> nameParts = new List<String>();
                String appTitle = applicantAssociation.Contact__r.Title__c;
                String salutation = applicantAssociation.Contact__r.Salutation;
                if (String.isNotBlank(appTitle)) {
                    nameParts.add(appTitle);
                } else if (String.isNotBlank(salutation)) {
                    nameParts.add(salutation);
                }
                if (String.isNotBlank(applicantAssociation.Contact__r.FirstName)) {
                    nameParts.add(applicantAssociation.Contact__r.FirstName);
                }
                if (String.isNotBlank(applicantAssociation.Contact__r.LastName)) {
                    nameParts.add(applicantAssociation.Contact__r.LastName);
                }
                applicantName = String.join(nameParts, ' ');
            }

            String hostName = '';
            Applicant_Host_Association__c hostAssociation = hostByProposal.get(mapping.Proposal__c);
            if (hostAssociation != null && hostAssociation.Host__r != null) {
                hostName = hostAssociation.Host__r.Name;
            }

            String reviewerType = mapping.Reviewer_Type__c == null ? '' : mapping.Reviewer_Type__c;
            String deadlineDate = mapping.Deadline_Date__c == null ? '' : String.valueOf(mapping.Deadline_Date__c);

            String personalizedURL;
            if (String.isBlank(mapping.Reviewer__r.Firebase_UID__c)) {
                personalizedURL = baseURL +
                    '?reviewerId=' + EncodingUtil.urlEncode(reviewerId, 'UTF-8') +
                    '&title=' + EncodingUtil.urlEncode(title, 'UTF-8') +
                    '&firstName=' + EncodingUtil.urlEncode(firstName, 'UTF-8') +
                    '&lastName=' + EncodingUtil.urlEncode(lastName, 'UTF-8') +
                    '&reviewerType=' + EncodingUtil.urlEncode(reviewerType, 'UTF-8') +
                    '&deadlineDate=' + EncodingUtil.urlEncode(deadlineDate, 'UTF-8') +
                    '&email=' + EncodingUtil.urlEncode(emailAddress, 'UTF-8');
            } else {
                personalizedURL = loginURL;
            }

            String projectTitle = mapping.Proposal__r.Project_Title__c == null ? '' : mapping.Proposal__r.Project_Title__c;
            String projectAbstract = mapping.Proposal__r.Proposed_Research_highlighting_Elements__c  == null ? '' : mapping.Proposal__r.Proposed_Research_highlighting_Elements__c ;
            String encodedRedirect = EncodingUtil.urlEncode(personalizedURL, 'UTF-8');
            String originalAcceptParam = 'actionType=Accepted';
            String acceptedURL = reactBaseUrl + 'reviewer-action?proposalId=' + mapping.Proposal__c +
                '&reviewerId=' + reviewerId +
                '&reviewerMappingId=' + mapping.Id +
                '&actionType=Accepted&redirectUrl=' + encodedRedirect;

            emailHtml = emailHtml.replace(REVIEWER_REGISTER_URL_PLACEHOLDER, personalizedURL);
            emailHtml = emailHtml.replace(originalAcceptParam, acceptedURL);
            emailHtml = emailHtml.replace('{!Reviewer__c.First_Name__c}', firstName);
            emailHtml = emailHtml.replace('{!Reviewer__c.Last_Name__c}', lastName);
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Proposal_ID_Text__c}', proposalIdText);
            emailHtml = emailHtml.replace('{Applicants_name}', applicantName);
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Applicant_Name__c}', applicantName);
            emailHtml = emailHtml.replace('{HostInstitution}', hostName);
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__r.Proposal__r.Project_Title__c}', projectTitle);
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__r.Proposal__r.Proposed_Research_highlighting_Elements__c }', projectAbstract);
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__r.Proposal__r.Proposed_Research_highlighting_Elements__c}', projectAbstract);
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Id}', String.valueOf(mapping.Id));
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Scheme_Name__c}', schemeName);
            emailHtml = emailHtml.replace('{!Reviewer__c.Id}', reviewerId);
            emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Proposal__c}', String.valueOf(mapping.Proposal__c));

            emailText = emailText.replace(REVIEWER_REGISTER_URL_PLACEHOLDER, personalizedURL);
            emailText = emailText.replace(originalAcceptParam, acceptedURL);
            emailText = emailText.replace('{!Reviewer__c.First_Name__c}', firstName);
            emailText = emailText.replace('{!Reviewer__c.Last_Name__c}', lastName);
            emailText = emailText.replace('{!Reviewer_Mapping__c.Proposal_ID_Text__c}', proposalIdText);
            emailText = emailText.replace('{!Reviewer_Mapping__c.Scheme_Name__c}', schemeName);
            emailText = emailText.replace('{Applicants_name}', applicantName);
            emailText = emailText.replace('{HostInstitution}', hostName);
            emailText = emailText.replace('{!Reviewer_Mapping__r.Proposal__r.Project_Title__c}', projectTitle);
            emailText = emailText.replace('{!Reviewer_Mapping__r.Proposal__r.Proposed_Research_highlighting_Elements__c }', projectAbstract);
            emailText = emailText.replace('{!Reviewer_Mapping__r.Proposal__r.Proposed_Research_highlighting_Elements__c}', projectAbstract);
            emailText = emailText.replace('{!Reviewer_Mapping__c.Id}', String.valueOf(mapping.Id));
            emailText = emailText.replace('{!Reviewer__c.Id}', reviewerId);
            emailText = emailText.replace('{!Reviewer_Mapping__c.Proposal__c}', String.valueOf(mapping.Proposal__c));

            try {
                Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
                email.setToAddresses(new List<String>{ emailAddress });
                email.setSubject(template.Subject);
                email.setSaveAsActivity(false);
                email.setHtmlBody(emailHtml);
                email.setPlainTextBody(emailText);
                emails.add(email);
                mappingIdsByEmail.add(mapping.Id);
            } catch (Exception e) {
                System.debug('Reviewer assignment email build failed for mapping ' + mapping.Id + ': ' + e.getMessage());
            }
        }

        if (!emails.isEmpty()) {
            try {
                Messaging.SendEmailResult[] sendResults = Messaging.sendEmail(emails, false);
                List<Reviewer_Mapping__c> mappingsToUpdate = new List<Reviewer_Mapping__c>();
                Datetime sentTime = System.now();

                for (Integer index = 0; index < sendResults.size(); index++) {
                    if (sendResults[index].isSuccess()) {
                        mappingsToUpdate.add(new Reviewer_Mapping__c(
                            Id = mappingIdsByEmail[index],
                            Email_Sent_Time__c = sentTime
                        ));
                    } else {
                        System.debug('Reviewer assignment email failed for mapping ' + mappingIdsByEmail[index]
                            + ': ' + sendResults[index].getErrors());
                    }
                }

                if (!mappingsToUpdate.isEmpty()) {
                    update mappingsToUpdate;
                }
            } catch (Exception e) {
                System.debug('Reviewer assignment email send failed: ' + e.getMessage());
            }
        }
    }
    
    /*
     * ============================================================
     * REVIEWER MAPPING REJECTED
     * ============================================================
     */
    private void processReviewerMappingRejected() {
    
        List<Reviewer_Mapping__c> mappings = [
            SELECT Id,
                   Status__c,
                   Reviewer__r.Email_Address__c,
                   Reviewer_Name__c,
                   Reviewer__r.First_Name__c,
                   Reviewer__r.Last_Name__c,
                   Proposal__r.Proposal_Id__c
            FROM Reviewer_Mapping__c
            WHERE Id IN :recordIds
            AND Status__c = 'Rejected'
        ];
    
        for (Reviewer_Mapping__c mapping : mappings) {
    
            if (
                mapping.Reviewer__r == null ||
                String.isBlank(mapping.Reviewer__r.Email_Address__c)
            ) {
                System.debug(
                    'Skipping rejection email. Reviewer email is blank. ' +
                    'Reviewer Mapping Id: ' + mapping.Id
                );
                continue;
            }
    
            String reviewerName = '';
    
            if (String.isNotBlank(mapping.Reviewer_Name__c)) {
                reviewerName += mapping.Reviewer_Name__c;
            }
    
            String proposalId = mapping.Proposal__r != null && String.isNotBlank(mapping.Proposal__r.Proposal_Id__c) ? mapping.Proposal__r.Proposal_Id__c : '';
    
            Map<String, String> mergeValues = new Map<String, String>{
                'Reviewer_Name'   => reviewerName,
                'ProposalId'      => proposalId,
                'CurrentResponse' => mapping.Status__c
            };
    
            System.debug(
                'Reviewer Rejection Merge Values ==> ' + mergeValues
            );
    
            try {
                HttpResponse response = SESService.sendEmail(
                    mapping.Reviewer__r.Email_Address__c,
                    'Rejected_Email',
                    mergeValues
                );
    
                if (
                    response != null &&
                    response.getStatusCode() >= 200 &&
                    response.getStatusCode() < 300
                ) {
                    System.debug(
                        'Reviewer rejection email sent successfully. ' +
                        'Mapping Id: ' + mapping.Id +
                        ', Email: ' +
                        mapping.Reviewer__r.Email_Address__c +
                        ', Status: ' + response.getStatusCode()
                    );
                } else {
                    System.debug(
                        'Reviewer rejection email failed. ' +
                        'Mapping Id: ' + mapping.Id +
                        ', Status: ' +
                        (response == null
                            ? 'NULL'
                            : String.valueOf(response.getStatusCode())) +
                        ', Body: ' +
                        (response == null ? '' : response.getBody())
                    );
                }
            } catch (Exception ex) {
                System.debug(
                    'Reviewer rejection email exception. ' +
                    'Mapping Id: ' + mapping.Id +
                    ', Error: ' + ex.getMessage()
                );
            }
        }
    }


    /*
     * ============================================================
     * FINANCE TEAM EMAILS (SES, theme of the DBT email templates)
     *  - FINANCE_PROPOSAL_AWARD            -> Finance Officer, template Finance_Officer_Proposal_Awarded
     *  - FINANCE_INSTALLMENT_REVIEWED      -> Finance Manager, template Finance_Manager_Installment_Reviewed
     *  - FINANCE_INSTALLMENT_REEVALUATE    -> Finance Officer, template Finance_Officer_Installment_ReEvaluate
     *  - FINANCE_INSTALLMENT_APPROVED      -> Finance Officer, template Finance_Officer_Installment_Approved
     * One email per proposal (the yearly installments that changed are listed in it).
     * ============================================================
     */
    private void processFinanceTeamEmail() {
        User recipient;
        String template;
        if (jobType == JOB_FINANCE_PROPOSAL_AWARD) {
            recipient = FinanceTeamUsers.officer();
            template = 'Finance_Officer_Proposal_Awarded';
        } else if (jobType == JOB_FINANCE_INSTALLMENT_REVIEWED) {
            recipient = FinanceTeamUsers.manager();
            template = 'Finance_Manager_Installment_Reviewed';
        } else if (jobType == JOB_FINANCE_INSTALLMENT_APPROVED) {
            recipient = FinanceTeamUsers.officer();
            template = 'Finance_Officer_Installment_Approved';
        } else {
            recipient = FinanceTeamUsers.officer();
            template = 'Finance_Officer_Installment_ReEvaluate';
        }
        if (recipient == null || String.isBlank(recipient.Email)) {
            System.debug('Finance email skipped (' + jobType + '): no active recipient with an email address.');
            return;
        }

        // proposal -> yearly installments that triggered the email (empty for the award mail)
        Map<Id, List<Yearly_Installments__c>> yearlyByProposal = new Map<Id, List<Yearly_Installments__c>>();
        if (jobType == JOB_FINANCE_PROPOSAL_AWARD) {
            for (Id proposalId : recordIds) {
                yearlyByProposal.put(proposalId, new List<Yearly_Installments__c>());
            }
        } else {
            for (Yearly_Installments__c yearly : [
                SELECT Id, Name, Name__c, Year_Number__c, Reason__c, Proposal__c, Amount_Approved__c, Revised_Amount__c
                FROM Yearly_Installments__c
                WHERE Id IN :recordIds
                ORDER BY Year_Number__c, Name
            ]) {
                if (!yearlyByProposal.containsKey(yearly.Proposal__c)) {
                    yearlyByProposal.put(yearly.Proposal__c, new List<Yearly_Installments__c>());
                }
                yearlyByProposal.get(yearly.Proposal__c).add(yearly);
            }
        }

        for (Proposal__c proposal : [
            SELECT Id, Proposal_Id__c, Project_Title__c, Yearly_Scheme__r.Scheme__c
            FROM Proposal__c
            WHERE Id IN :yearlyByProposal.keySet()
        ]) {
            Map<String, String> mergeValues = new Map<String, String>{
                'Recipient_Name' => String.isBlank(recipient.FirstName) ? recipient.Name : recipient.FirstName,
                'ProposalId'     => proposal.Proposal_Id__c == null ? '' : proposal.Proposal_Id__c,
                'ProjectTitle'   => proposal.Project_Title__c == null ? '' : proposal.Project_Title__c,
                'SchemeName'     => proposal.Yearly_Scheme__r == null || proposal.Yearly_Scheme__r.Scheme__c == null
                                    ? '' : proposal.Yearly_Scheme__r.Scheme__c,
                'Installment_Details_HTML' => financeInstallmentList(yearlyByProposal.get(proposal.Id))
            };
            try {
                HttpResponse response = SESService.sendEmail(recipient.Email, template, mergeValues);
                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug('Finance email sent (' + template + '). Proposal: ' + proposal.Id + ', To: ' + recipient.Email);
                } else {
                    System.debug('Finance email failed (' + template + '). Proposal: ' + proposal.Id + ', Status: '
                        + (response == null ? 'NULL' : String.valueOf(response.getStatusCode()))
                        + ', Body: ' + (response == null ? '' : response.getBody()));
                }
            } catch (Exception ex) {
                System.debug('Finance email exception (' + template + '). Proposal: ' + proposal.Id + ', Error: ' + ex.getMessage());
            }
        }
    }

    // <ul> of the yearly installments (with the Re-Evaluate reason when there is one); values are escaped here because the
    // _HTML merge key is inserted as-is by SESService.
    private String financeInstallmentList(List<Yearly_Installments__c> installments) {
        if (installments == null || installments.isEmpty()) {
            return '';
        }
        if (jobType == JOB_FINANCE_INSTALLMENT_APPROVED || jobType == JOB_APPLICANT_INSTALLMENT_APPROVED) {
            return financeInstallmentTable(installments);
        }
        String html = '<ul style="margin: 0 0 16px 0; padding-left: 20px;">';
        for (Yearly_Installments__c yearly : installments) {
            String label = yearly.Year_Number__c == null ? yearly.Name : 'Year ' + String.valueOf(yearly.Year_Number__c.intValue());
            if (String.isNotBlank(yearly.Name__c)) {
                label += ' (' + yearly.Name__c + ')';
            }
            html += '<li style="margin-bottom: 6px;"><strong>' + label.escapeHtml4() + '</strong>';
            if (jobType == JOB_FINANCE_INSTALLMENT_REEVALUATE && String.isNotBlank(yearly.Reason__c)) {
                html += '<br/>Reason: ' + yearly.Reason__c.escapeHtml4();
            }
            html += '</li>';
        }
        return html + '</ul>';
    }

    // Table for the approved-installment emails: Installment | Amount Approved | Revised Amount (INR).
    private static String financeInstallmentTable(List<Yearly_Installments__c> installments) {
        String cell = 'padding: 8px 12px; border: 1px solid #e0e0e0; font-size: 13px;';
        String head = cell + ' background-color: #fce8e8; color: #8b1e3f; text-align: left;';
        String html = '<table cellpadding="0" cellspacing="0" width="100%" style="border-collapse: collapse; margin: 0 0 16px 0;">'
            + '<thead><tr>'
            + '<th style="' + head + '">Installment</th>'
            + '<th style="' + head + ' text-align: right;">Amount Approved (INR)</th>'
            + '<th style="' + head + ' text-align: right;">Revised Amount (INR)</th>'
            + '</tr></thead><tbody>';
        for (Yearly_Installments__c yearly : installments) {
            String label = yearly.Year_Number__c == null ? yearly.Name : 'Year ' + String.valueOf(yearly.Year_Number__c.intValue());
            if (String.isNotBlank(yearly.Name__c)) {
                label += ' (' + yearly.Name__c + ')';
            }
            html += '<tr>'
                + '<td style="' + cell + '">' + String.valueOf(label).escapeHtml4() + '</td>'
                + '<td style="' + cell + ' text-align: right;">' + formatInr(yearly.Amount_Approved__c) + '</td>'
                + '<td style="' + cell + ' text-align: right;">' + formatInr(yearly.Revised_Amount__c) + '</td>'
                + '</tr>';
        }
        return html + '</tbody></table>';
    }

    private static String formatInr(Decimal amount) {
        return amount == null ? '-' : amount.setScale(2).format();
    }

    /*
     * ============================================================
     * APPLICANT: YEARLY INSTALLMENTS APPROVED (SES)
     * recordIds = Yearly_Installments__c Ids the Finance Manager just approved. One email per applicant of the proposal
     * (Applicant_Proposal_Association__c.Contact__c with an email address, each address once), template
     * Applicant_Installment_Approved.
     * ============================================================
     */
    private void processApplicantInstallmentApproved() {
        Map<Id, List<Yearly_Installments__c>> yearlyByProposal = new Map<Id, List<Yearly_Installments__c>>();
        for (Yearly_Installments__c yearly : [
            SELECT Id, Name, Name__c, Year_Number__c, Proposal__c, Amount_Approved__c, Revised_Amount__c
            FROM Yearly_Installments__c
            WHERE Id IN :recordIds
            ORDER BY Year_Number__c, Name
        ]) {
            if (!yearlyByProposal.containsKey(yearly.Proposal__c)) {
                yearlyByProposal.put(yearly.Proposal__c, new List<Yearly_Installments__c>());
            }
            yearlyByProposal.get(yearly.Proposal__c).add(yearly);
        }
        if (yearlyByProposal.isEmpty()) {
            return;
        }

        Map<Id, Proposal__c> proposals = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c, Project_Title__c, Yearly_Scheme__r.Scheme__c
            FROM Proposal__c
            WHERE Id IN :yearlyByProposal.keySet()
        ]);

        Map<Id, Set<String>> sentTo = new Map<Id, Set<String>>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__r.Email, Contact__r.Title__c, Contact__r.Salutation,
                   Contact__r.FirstName, Contact__r.LastName
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :yearlyByProposal.keySet() AND Contact__c != null AND Contact__r.Email != null
            ORDER BY CreatedDate ASC
        ]) {
            Contact applicant = apa.Contact__r;
            if (!sentTo.containsKey(apa.Proposal__c)) {
                sentTo.put(apa.Proposal__c, new Set<String>());
            }
            if (!sentTo.get(apa.Proposal__c).add(applicant.Email.toLowerCase())) {
                continue; // same address already mailed for this proposal
            }

            List<String> nameParts = new List<String>();
            if (String.isNotBlank(applicant.Title__c)) {
                nameParts.add(applicant.Title__c);
            } else if (String.isNotBlank(applicant.Salutation)) {
                nameParts.add(applicant.Salutation);
            }
            if (String.isNotBlank(applicant.FirstName)) {
                nameParts.add(applicant.FirstName);
            }
            if (String.isNotBlank(applicant.LastName)) {
                nameParts.add(applicant.LastName);
            }

            Proposal__c proposal = proposals.get(apa.Proposal__c);
            Map<String, String> mergeValues = new Map<String, String>{
                'Recipient_Name' => String.join(nameParts, ' '),
                'ProposalId'     => proposal == null || proposal.Proposal_Id__c == null ? '' : proposal.Proposal_Id__c,
                'ProjectTitle'   => proposal == null || proposal.Project_Title__c == null ? '' : proposal.Project_Title__c,
                'SchemeName'     => proposal == null || proposal.Yearly_Scheme__r == null || proposal.Yearly_Scheme__r.Scheme__c == null
                                    ? '' : proposal.Yearly_Scheme__r.Scheme__c,
                'Installment_Details_HTML' => financeInstallmentList(yearlyByProposal.get(apa.Proposal__c))
            };
            try {
                HttpResponse response = SESService.sendEmail(applicant.Email, 'Applicant_Installment_Approved', mergeValues);
                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug('Applicant installment-approved email sent. Proposal: ' + apa.Proposal__c + ', To: ' + applicant.Email);
                } else {
                    System.debug('Applicant installment-approved email failed. Proposal: ' + apa.Proposal__c + ', Status: '
                        + (response == null ? 'NULL' : String.valueOf(response.getStatusCode()))
                        + ', Body: ' + (response == null ? '' : response.getBody()));
                }
            } catch (Exception ex) {
                System.debug('Applicant installment-approved email exception. Proposal: ' + apa.Proposal__c + ', Error: ' + ex.getMessage());
            }
        }
    }

    /*
     * ============================================================
     * FA ELIGIBILITY TAB -> BULK "ASSIGN REVIEWERS" (SES)
     * recordIds = Reviewer_Mapping__c Ids for the whole batch (MyEligibilityChecksController.
     * bulkAssignReviewersAndMoveToPeerReview). One email per Reviewer__c, listing every
     * proposal in this batch they are mapped to (not just the ones newly matched in this click -
     * any pre-existing mapping for the same proposals is included too), template
     * Peer_Reviewer_Bulk_Assignment.
     * ============================================================
     */
    private void processPeerReviewerBulkAssignment() {
        List<Reviewer_Mapping__c> mappings = [
            SELECT Id, Reviewer__c, Reviewer__r.Email_Address__c, Reviewer__r.Title__c,
                   Reviewer__r.First_Name__c, Reviewer__r.Last_Name__c,
                   Proposal__r.Proposal_Id__c, Scheme_Name__c
            FROM Reviewer_Mapping__c
            WHERE Id IN :recordIds
        ];
        if (mappings.isEmpty()) {
            return;
        }

        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String reactBaseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c)) ? reactSiteLink.URL_Value__c : '';
        if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
            reactBaseUrl += '/';
        }
        String portalUrl = reactBaseUrl + 'login';

        Map<Id, List<Reviewer_Mapping__c>> mappingsByReviewer = new Map<Id, List<Reviewer_Mapping__c>>();
        for (Reviewer_Mapping__c mapping : mappings) {
            if (mapping.Reviewer__c == null) {
                continue;
            }
            if (!mappingsByReviewer.containsKey(mapping.Reviewer__c)) {
                mappingsByReviewer.put(mapping.Reviewer__c, new List<Reviewer_Mapping__c>());
            }
            mappingsByReviewer.get(mapping.Reviewer__c).add(mapping);
        }

        for (Id reviewerId : mappingsByReviewer.keySet()) {
            List<Reviewer_Mapping__c> reviewerMappings = mappingsByReviewer.get(reviewerId);
            Reviewer_Mapping__c first = reviewerMappings[0];
            if (first.Reviewer__r == null || String.isBlank(first.Reviewer__r.Email_Address__c)) {
                System.debug('Skipping peer reviewer bulk assignment email - no Reviewer email for reviewer: ' + reviewerId);
                continue;
            }

            List<String> nameParts = new List<String>();
            if (String.isNotBlank(first.Reviewer__r.Title__c)) {
                nameParts.add(first.Reviewer__r.Title__c);
            }
            if (String.isNotBlank(first.Reviewer__r.First_Name__c)) {
                nameParts.add(first.Reviewer__r.First_Name__c);
            }
            if (String.isNotBlank(first.Reviewer__r.Last_Name__c)) {
                nameParts.add(first.Reviewer__r.Last_Name__c);
            }
            String reviewerName = String.join(nameParts, ' ');

            Map<String, String> mergeValues = new Map<String, String>{
                'ReviewerName' => reviewerName,
                'ProposalCount' => String.valueOf(reviewerMappings.size()),
                'ProposalRows_HTML' => peerReviewerBulkAssignmentRows(reviewerMappings),
                'PortalUrl' => portalUrl
            };

            try {
                HttpResponse response = SESService.sendEmail(
                    first.Reviewer__r.Email_Address__c,
                    'Peer_Reviewer_Bulk_Assignment',
                    mergeValues
                );
                if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
                    System.debug('Peer reviewer bulk assignment email sent. Reviewer: ' + reviewerId);
                } else {
                    System.debug('Peer reviewer bulk assignment email failed. Reviewer: ' + reviewerId + ', Status: '
                        + (response == null ? 'NULL' : String.valueOf(response.getStatusCode()))
                        + ', Body: ' + (response == null ? '' : response.getBody()));
                }
            } catch (Exception ex) {
                System.debug('Peer reviewer bulk assignment email exception. Reviewer: ' + reviewerId + ', Error: ' + ex.getMessage());
            }
        }
    }

    // <tr> rows (Proposal ID | Scheme) for the proposals this reviewer is mapped to in this
    // batch - one row per proposal, matching the Committee_Multi_Proposal_Assignment template's
    // table layout. Values are escaped here because the _HTML merge key is inserted as-is by
    // SESService.
    private String peerReviewerBulkAssignmentRows(List<Reviewer_Mapping__c> reviewerMappings) {
        String cell = 'padding:12px 16px;color:#333333;border-bottom:1px solid #e5e5e5;';
        String html = '';
        for (Reviewer_Mapping__c mapping : reviewerMappings) {
            String proposalIdText = mapping.Proposal__r != null && mapping.Proposal__r.Proposal_Id__c != null
                ? mapping.Proposal__r.Proposal_Id__c
                : '';
            String schemeName = mapping.Scheme_Name__c != null ? mapping.Scheme_Name__c : '';
            html += '<tr>'
                + '<td style="' + cell + '">' + proposalIdText.escapeHtml4() + '</td>'
                + '<td style="' + cell + '">' + schemeName.escapeHtml4() + '</td>'
                + '</tr>';
        }
        return html;
    }
}
// public without sharing class EmailNotificationQueueable implements Queueable, Database.AllowsCallouts {

//     private static final String JOB_WOHI_COLLABORATION  = 'WOHI_COLLABORATION';
//     private static final String JOB_REFEREE             = 'REFEREE';
//     private static final String REFEREE_CON				= 'CONREFEREE';
//     private static final String JOB_CONTACT_WELCOME     = 'CONTACT_WELCOME';
//     private static final String JOB_OTP_VERIFICATION    = 'OTP_VERIFICATION';
//     private static final String JOB_REVIEWER_ASSIGNMENT = 'REVIEWER_ASSIGNMENT';
//     private static final String JOB_PROPOSAL_PARTICIPANT_HOST = 'PROPOSAL_PARTICIPANT_HOST';
//     private static final String JOB_FULL_APPLICATION_ELIGIBLE = 'FULL_APPLICATION_ELIGIBLE';
//     private static final String JOB_REVIEWER_MAPPING_APPROVED = 'REVIEWER_MAPPING_APPROVED';
//     private static final String JOB_PPA_DOCUMENT_SUBMITTED = 'PPA_DOCUMENT_SUBMITTED';
//     private static final String JOB_SUPERVISOR_FULL_SUBMISSION = 'SUPERVISOR_FULL_SUBMISSION';

//     // Literal placeholder token the New_Proposal_Assignment template's "Proceed to Portal"
//     // link uses (both HTML href and plain-text fallback) - matching this fixed token, rather
//     // than reconstructing the literal URL the template happens to hardcode, keeps this working
//     // regardless of what URL_s__mdt.React_Site_Link resolves to or whether the template's own
//     // hardcoded domain drifts out of sync with it (exactly what caused the link to go out
//     // unreplaced/dataless before this fix).
//     private static final String REVIEWER_REGISTER_URL_PLACEHOLDER = '{!templateUrl}';

//     private String jobType;
//     private String templateDeveloperName;

//     private List<Id> recordIds;
//     private Map<Id, String> invitationLinks;

//     public EmailNotificationQueueable(
//         String jobType,
//         List<Id> recordIds,
//         Map<Id, String> invitationLinks,
//         String templateDeveloperName
//     ) {
//         this.jobType = jobType;
//         this.recordIds = recordIds;
//         this.invitationLinks = invitationLinks;
//         this.templateDeveloperName = templateDeveloperName;
//     }

//     public EmailNotificationQueueable(
//         String jobType,
//         List<Id> recordIds
//     ) {
//         this.jobType = jobType;
//         this.recordIds = recordIds;
//         this.invitationLinks = new Map<Id, String>();
//         this.templateDeveloperName = null;
//     }

//     /*
//      * ============================================================
//      * Constructor for Contact Welcome Email
//      * ============================================================
//      */
//     public EmailNotificationQueueable(
//         String jobType,
//         List<Id> contactIds,
//         String templateDeveloperName
//     ) {
//         this.jobType = jobType;
//         this.recordIds = contactIds;
//         this.templateDeveloperName = templateDeveloperName;
//         this.invitationLinks = new Map<Id, String>();
//     }

//     /*
//      * ============================================================
//      * EXECUTE
//      * ============================================================
//      */
//     public void execute(QueueableContext context) {

//         if (recordIds == null || recordIds.isEmpty()) {
//             return;
//         }

//         if (jobType == JOB_WOHI_COLLABORATION) {
//             processWOHICollaboration();
//         } else if (jobType == JOB_REFEREE) {
//             processReferee();
//         } else if (jobType == JOB_CONTACT_WELCOME) {
//             processContactWelcome();
//         } else if (jobType == JOB_OTP_VERIFICATION) {
//             processOTPVerification();
//         } else if (jobType == JOB_REVIEWER_ASSIGNMENT) {
//             processReviewerAssignment();
//         } else if (jobType == REFEREE_CON) {
//            processContactReferee();

//         } else if (jobType == JOB_PROPOSAL_PARTICIPANT_HOST) {
//             processProposalParticipantHost();
//         } else if (jobType == JOB_FULL_APPLICATION_ELIGIBLE) {
//             processFullApplicationEligible();
//         } else if (jobType == JOB_REVIEWER_MAPPING_APPROVED) {
//             processReviewerMappingApproved();
//         } else if (jobType == JOB_PPA_DOCUMENT_SUBMITTED) {
//             processProposalParticipantDocumentSubmitted();
//         } else if (jobType == JOB_SUPERVISOR_FULL_SUBMISSION) {
//             processSupervisorFullSubmission();
//         } else {
//             System.debug('Unknown EmailNotificationQueueable Job Type: ' + jobType);
//         }
//     }

//     /*
//      * ============================================================
//      * WOHI COLLABORATION
//      * ============================================================
//      */
//     private void processWOHICollaboration() {

//         List<WOHI_Collaboration__c> records = [
//             SELECT Id,
//                    Title__c,
//                    FirstName__c,
//                    Applicant_Proposal_Association__r.Proposal__r.Proposal_Id__c,
//                    Applicant_Proposal_Association__r.Yearly_Scheme__r.Scheme__c,
//                    Applicant_Proposal_Association__r.Contact__r.Title,
//                    Applicant_Proposal_Association__r.Contact__r.FirstName,
//                    Applicant_Proposal_Association__r.Contact__r.LastName,
//                    Applicant_Proposal_Association__r.Contact__c,
//                    Last_Name__c,
//                    Organisation__c,
//                    Email__c,
//                    Type__c
//             FROM WOHI_Collaboration__c
//             WHERE Id IN :recordIds
//         ];
//         List<Notification__c>notificationCon = new List<Notification__c>();
        

//         List<WOHI_Collaboration__c> recordsToUpdate = new List<WOHI_Collaboration__c>();

//         for (WOHI_Collaboration__c wc : records) {

//             if (String.isBlank(wc.Email__c)) {
//                 continue;
//             }
//             // Notification__c creation for WOHI/Collaborator assignment disabled per request.
//             // Notification__c nc = new Notification__c();
//             // String title = String.isBlank(wc.Title__c) ? '' : wc.Title__c + ' ';
//             // String firstName = String.isBlank(wc.FirstName__c) ? '' : wc.FirstName__c + ' ';
//             // String lastName = String.isBlank(wc.Last_Name__c) ? '' : wc.Last_Name__c + ' ';
//             // String type = String.isBlank(wc.Type__c) ? '' : wc.Type__c + ' ';
//             // nc.Title__c = type +' Assigned';
//             // nc.Description__c = title + firstName + lastName +' '+ type + ' Assigned';
//             // nc.Expiry_Date__c = system.today().addDays(10);
//             // nc.Contact__c = wc.Applicant_Proposal_Association__r.Contact__c;
//             // notificationCon.add(nc);


//             String invitationLink = invitationLinks.get(wc.Id);

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Title'          => wc.Title__c,
//                 'FirstName'      => wc.FirstName__c,
//                 'LastName'       => wc.Last_Name__c,
//                 'Type'           => String.isNotBlank(wc.Type__c) ? wc.Type__c : '',
//                 'ConTitle'       => wc.Applicant_Proposal_Association__r.Contact__r.Title,
//                 'ConFirstName'   => wc.Applicant_Proposal_Association__r.Contact__r.FirstName,
//                 'ConLastName'    => wc.Applicant_Proposal_Association__r.Contact__r.LastName,
//                 'SchemeName'     => wc.Applicant_Proposal_Association__r.Yearly_Scheme__r.Scheme__c,
//                 'ProposalId'     => wc.Applicant_Proposal_Association__r.Proposal__r.Proposal_Id__c,
//                 'Organisation'   => wc.Organisation__c,
//                 'Email'          => wc.Email__c,
//                 'InvitationLink' => invitationLink
//             };

//             System.debug('WOHI Merge Values ==> ' + mergeValues);

//             Boolean emailSent = false;

//             try {
//                 HttpResponse response = SESService.sendEmail(wc.Email__c, templateDeveloperName, mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     emailSent = true;
//                     System.debug(
//                         'WOHI invitation email sent successfully. ' +
//                         'Record Id: ' + wc.Id +
//                         ', Email: ' + wc.Email__c +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'WOHI invitation email failed. ' +
//                         'Record Id: ' + wc.Id +
//                         ', Email: ' + wc.Email__c +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'WOHI invitation email exception. ' +
//                     'Record Id: ' + wc.Id +
//                     ', Email: ' + wc.Email__c +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }

//             recordsToUpdate.add(
//                 new WOHI_Collaboration__c(
//                     Id = wc.Id,
//                     Invitation_Link__c = invitationLink,
//                     Notified__c = emailSent
//                 )
//             );
//         }

//         if (!recordsToUpdate.isEmpty()) {
//             update recordsToUpdate;
//         }
//         // if(!notificationCon.isEmpty()){
//         //     insert notificationCon;
//         // }
//     }

//     /*
//      * ============================================================
//      * REFEREE
//      * ============================================================
//      */
//     private void processReferee() {

//         List<Additional_Partcipant__c> records = [
//             SELECT Id,
//                    Title__c,
//                    First_Name__c,
//                    Proposal__r.Proposal_Id__c,
//                    Proposal__r.Yearly_Scheme__r.Scheme__c,
//                    Last_Name__c,
//                    Organisation__c,
//                    Email__c,
//                    Roles__c,
//                    Email_Sent__c
//             FROM Additional_Partcipant__c
//             WHERE Id IN :recordIds
//         ];

//         List<Additional_Partcipant__c> recordsToUpdate = new List<Additional_Partcipant__c>();
//          Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
//         Set<Id> proposalIds = new Set<Id>();
//         for (Additional_Partcipant__c referee : records) {
//             if (referee.Proposal__c != null) {
//                 proposalIds.add(referee.Proposal__c);
//             }
//         }
//         if (!proposalIds.isEmpty()) {
//             for (Applicant_Proposal_Association__c apa : [
//                 SELECT Id,
//                        Proposal__c,
//                        Contact__c,
//                        Contact__r.Title__c,
//                        Contact__r.Salutation,
//                        Contact__r.FirstName,
//                        Contact__r.LastName,
//                        Contact__r.Email
//                 FROM Applicant_Proposal_Association__c
//                 WHERE Proposal__c IN :proposalIds
//             ]) {
//                 if (!applicantByProposal.containsKey(apa.Proposal__c)) {
//                     applicantByProposal.put(
//                         apa.Proposal__c,
//                         apa
//                     );
//                 }
//             }
//         }
        
        
//         // List<Notification__c> notiContact = new List<Notification__c>();
//         // Notification__c creation for Referee/Mentor disabled per request.
//         // for (Additional_Partcipant__c referee : records) {
//         //      Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(referee.Proposal__c);
//         //      Contact contact = applicantAssociation.Contact__r;
//         //     String title = String.isBlank(referee.Title__c) ? '' : referee.Title__c + ' ';
//         //     String firstName = String.isBlank(referee.First_Name__c) ? '' : referee.First_Name__c + ' ';
//         //     String lastName = String.isBlank(referee.Last_Name__c) ? '' : referee.Last_Name__c + ' ';
//         //     Notification__c nc = new Notification__c();
//         //     nc.Contact__c = applicantAssociation.Contact__c;
//         //     nc.Expiry_Date__c = system.today().addDays(10);
//         //     nc.Title__c ='Participant Assigned';
//         //     nc.Description__c =title + firstName + lastName+ ' ' +referee.Roles__c +' has been assigned to you.';
//         //     notiContact.add(nc);

//         // }
       
                

//         for (Additional_Partcipant__c ap : records) {

//             if (String.isBlank(ap.Email__c)) {
//                 continue;
//             }
            

//             String invitationLink = invitationLinks.get(ap.Id);

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Title'          => ap.Title__c,
//                 'FirstName'      => ap.First_Name__c,
//                 'LastName'       => ap.Last_Name__c,
//                 'SchemeName'     => ap.Proposal__r.Yearly_Scheme__r.Scheme__c,
//                 'ProposalId'     => ap.Proposal__r.Proposal_Id__c,
//                 'Organisation'   => ap.Organisation__c,
//                 'Email'          => ap.Email__c,
//                 'InvitationLink' => invitationLink
//             };

//             System.debug('Referee Merge Values ==> ' + mergeValues);

//             Boolean emailSent = false;

//             try {
//                 HttpResponse response = SESService.sendEmail(ap.Email__c, templateDeveloperName, mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     emailSent = true;
//                     System.debug(
//                         'Referee invitation email sent successfully. ' +
//                         'Record Id: ' + ap.Id +
//                         ', Email: ' + ap.Email__c +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'Referee invitation email failed. ' +
//                         'Record Id: ' + ap.Id +
//                         ', Email: ' + ap.Email__c +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'Referee invitation email exception. ' +
//                     'Record Id: ' + ap.Id +
//                     ', Email: ' + ap.Email__c +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }

//             recordsToUpdate.add(
//                 new Additional_Partcipant__c(
//                     Id = ap.Id,
//                     Email_Sent__c = emailSent,
//                     Invitation_Link__c = invitationLink
//                 )
//             );
//         }

//         if (!recordsToUpdate.isEmpty()) {
//             update recordsToUpdate;
//         }
//         // if(!notiContact.isEmpty()){
//         //     Insert notiContact;
//         // }
//     }

//     /*
//      * ============================================================
//      * CONTACT WELCOME EMAIL
//      * ============================================================
//      */
//     private void processContactWelcome() {

//         List<Contact> contacts = [
//             SELECT Id,
//                    Salutation,
//                    Title__c,
//                    FirstName,
//                    LastName,
//                    Email
//             FROM Contact
//             WHERE Id IN :recordIds
//         ];

//         for (Contact con : contacts) {

//             if (String.isBlank(con.Email)) {
//                 continue;
//             }

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Applicant_Name'  => buildApplicantName(con),
//                 'Applicant_Email' => con.Email
//             };

//             System.debug('Contact Welcome Merge Values ==> ' + mergeValues);

//             try {
//                 HttpResponse response = SESService.sendEmail(con.Email, templateDeveloperName, mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     System.debug(
//                         'Contact welcome email sent successfully. ' +
//                         'Contact Id: ' + con.Id +
//                         ', Email: ' + con.Email +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'Contact welcome email failed. ' +
//                         'Contact Id: ' + con.Id +
//                         ', Email: ' + con.Email +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'Contact welcome email exception. ' +
//                     'Contact Id: ' + con.Id +
//                     ', Email: ' + con.Email +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }
//         }
//     }

//     /*
//      * ============================================================
//      * BUILD CONTACT/APPLICANT NAME
//      * ============================================================
//      */
//     private static String buildApplicantName(Contact con) {

//         List<String> nameParts = new List<String>();

//         String titleValue;

//         if (String.isNotBlank(con.Salutation)) {
//             titleValue = con.Salutation;
//         } else if (String.isNotBlank(con.Title__c)) {
//             titleValue = con.Title__c;
//         }

//         if (String.isNotBlank(titleValue)) {
//             nameParts.add(titleValue);
//         }

//         if (String.isNotBlank(con.FirstName)) {
//             nameParts.add(con.FirstName);
//         }

//         if (String.isNotBlank(con.LastName)) {
//             nameParts.add(con.LastName);
//         }

//         return String.join(nameParts, ' ');
//     }

//     /*
//      * ============================================================
//      * OTP VERIFICATION
//      * ============================================================
//      */
//     private void processOTPVerification() {

//         List<OTP_Verification__c> otpRecords = [
//             SELECT Id,
//                    OTP__c,
//                    Valid__c,
//                    Email__c
//             FROM OTP_Verification__c
//             WHERE Id IN :recordIds
//         ];

//         for (OTP_Verification__c otpRec : otpRecords) {

//             if (String.isBlank(otpRec.Email__c)) {
//                 continue;
//             }

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'otpVerification' => String.valueOf(otpRec.OTP__c)
//             };

//             System.debug('OTP Email Merge Values ==> ' + mergeValues);

//             try {
//                 HttpResponse response = SESService.sendEmail(otpRec.Email__c, templateDeveloperName, mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     System.debug(
//                         'OTP email sent successfully. ' +
//                         'OTP Verification Id: ' + otpRec.Id +
//                         ', Email: ' + otpRec.Email__c +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'OTP email failed. ' +
//                         'OTP Verification Id: ' + otpRec.Id +
//                         ', Email: ' + otpRec.Email__c +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'OTP email exception. ' +
//                     'OTP Verification Id: ' + otpRec.Id +
//                     ', Email: ' + otpRec.Email__c +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }
//         }
//     }

//     /*
//      * ============================================================
//      * REVIEWER ASSIGNMENT
//      * ============================================================
//      */
//     private void processReviewerAssignment() {

//         /*
//          * --------------------------------------------------------
//          * GET URLS
//          * --------------------------------------------------------
//          */

//         URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');

//         String reactBaseUrl =
//             (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c))
//                 ? reactSiteLink.URL_Value__c
//                 : '';

//         if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
//             reactBaseUrl += '/';
//         }

//         String baseURL     = reactBaseUrl + 'reviewer_register_verifyemail';
//         String loginURL    = reactBaseUrl + 'login';
//         String templateUrl = reactBaseUrl + 'reviewer_register';

//         /*
//          * --------------------------------------------------------
//          * GET REVIEWER MAPPINGS
//          * --------------------------------------------------------
//          */

//         List<Reviewer_Mapping__c> mappings = [
//             SELECT Id,
//                    Reviewer__c,
//                    Reviewer__r.Id,
//                    Reviewer__r.Email_Address__c,
//                    Reviewer__r.Title__c,
//                    Reviewer__r.First_Name__c,
//                    Reviewer__r.Last_Name__c,
//                    Reviewer__r.Firebase_UID__c,
//                    Reviewer__r.Reviewer_Type__c,
//                    Proposal__c,
//                    Proposal__r.Proposal_Id__c,
//                    Proposal__r.Application_Stages__c,
//                    Proposal__r.Project_Title__c,
//                    Proposal__r.Abstract_of_proposed_work__c,
//                    Proposal__r.Proposed_Research_highlighting_Elements__c, 
//                    Scheme_Name__c,
//                    Reviewer_Type__c,
//                    Deadline_Date__c
//             FROM Reviewer_Mapping__c
//             WHERE Id IN :recordIds
//         ];

//         if (mappings.isEmpty()) {
//             return;
//         }

//         /*
//          * --------------------------------------------------------
//          * COLLECT PROPOSAL IDS
//          * --------------------------------------------------------
//          */

//         Set<Id> proposalIds = new Set<Id>();

//         for (Reviewer_Mapping__c mapping : mappings) {
//             if (mapping.Proposal__c != null) {
//                 proposalIds.add(mapping.Proposal__c);
//             }
//         }

//         /*
//          * --------------------------------------------------------
//          * APPLICANT ASSOCIATION
//          * --------------------------------------------------------
//          */

//         Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
//             new Map<Id, Applicant_Proposal_Association__c>();

//         if (!proposalIds.isEmpty()) {
//             for (
//                 Applicant_Proposal_Association__c apa : [
//                     SELECT Proposal__c,
//                            Contact__r.Title__c,
//                            Contact__r.Salutation,
//                            Contact__r.FirstName,
//                            Contact__r.LastName
//                     FROM Applicant_Proposal_Association__c
//                     WHERE Proposal__c IN :proposalIds
//                 ]
//             ) {
//                 if (!applicantByProposal.containsKey(apa.Proposal__c)) {
//                     applicantByProposal.put(apa.Proposal__c, apa);
//                 }
//             }
//         }

//         /*
//          * --------------------------------------------------------
//          * HOST ASSOCIATION
//          * --------------------------------------------------------
//          */

//         Map<Id, Applicant_Host_Association__c> hostByProposal =
//             new Map<Id, Applicant_Host_Association__c>();

//         if (!proposalIds.isEmpty()) {
//             for (
//                 Applicant_Host_Association__c aha : [
//                     SELECT Proposal__c,
//                            Host__r.Name
//                     FROM Applicant_Host_Association__c
//                     WHERE Proposal__c IN :proposalIds
//                 ]
//             ) {
//                 if (!hostByProposal.containsKey(aha.Proposal__c)) {
//                     hostByProposal.put(aha.Proposal__c, aha);
//                 }
//             }
//         }

//         /*
//          * --------------------------------------------------------
//          * PROCESS EACH REVIEWER MAPPING
//          * --------------------------------------------------------
//          */

//         for (Reviewer_Mapping__c mapping : mappings) {

//             if (mapping.Reviewer__r == null || String.isBlank(mapping.Reviewer__r.Email_Address__c)) {
//                 continue;
//             }

//             /*
//              * ----------------------------------------------------
//              * PROPOSAL STAGE / REVIEWER TYPE VALIDATION
//              * ----------------------------------------------------
//              */

//             String proposalStage = mapping.Proposal__r.Application_Stages__c;

//             String expectedTypeForStage =
//                 (proposalStage == 'Prelims') ? 'Ex-Grantee' :
//                 (proposalStage == 'Full')    ? 'Peer' :
//                 null;

//             if (
//                 String.isNotBlank(expectedTypeForStage) &&
//                 mapping.Reviewer__r.Reviewer_Type__c != expectedTypeForStage
//             ) {
//                 System.debug(
//                     'Skipping reviewer email - Reviewer type mismatch. ' +
//                     'Stage: ' + proposalStage +
//                     ', Reviewer Type: ' + mapping.Reviewer__r.Reviewer_Type__c
//                 );
//                 continue;
//             }

//             /*
//              * ----------------------------------------------------
//              * SELECT TEMPLATE
//              * ----------------------------------------------------
//              */

//             String selectedTemplate = (proposalStage == 'Full')
//                 ? 'X19ReviewInvitation'
//                 : 'New_Proposal_Assignment';

//             /*
//              * ----------------------------------------------------
//              * REVIEWER VALUES
//              * ----------------------------------------------------
//              */

//             String reviewerId       = mapping.Reviewer__r.Id == null ? '' : String.valueOf(mapping.Reviewer__r.Id);
//             String title            = mapping.Reviewer__r.Title__c == null ? '' : mapping.Reviewer__r.Title__c;
//             String firstName        = mapping.Reviewer__r.First_Name__c == null ? '' : mapping.Reviewer__r.First_Name__c;
//             String lastName         = mapping.Reviewer__r.Last_Name__c == null ? '' : mapping.Reviewer__r.Last_Name__c;
//             String emailAddress     = mapping.Reviewer__r.Email_Address__c;
//             String reviewerType     = mapping.Reviewer_Type__c == null ? '' : mapping.Reviewer_Type__c;
//             String proposalIdText   = mapping.Proposal__r.Proposal_Id__c == null ? '' : mapping.Proposal__r.Proposal_Id__c;
//             String schemeName       = mapping.Scheme_Name__c == null ? '' : mapping.Scheme_Name__c;
//             String deadlineDate     = mapping.Deadline_Date__c == null ? '' : String.valueOf(mapping.Deadline_Date__c);
//             String projectTitle     = mapping.Proposal__r.Project_Title__c == null ? '' : mapping.Proposal__r.Project_Title__c;
//             String projectAbstract  = mapping.Proposal__r.Proposed_Research_highlighting_Elements__c  == null ? '' : mapping.Proposal__r.Proposed_Research_highlighting_Elements__c ;

//             /*
//              * ----------------------------------------------------
//              * APPLICANT NAME
//              * ----------------------------------------------------
//              */

//             String applicantName = '';

//             Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(mapping.Proposal__c);

//             if (applicantAssociation != null && applicantAssociation.Contact__r != null) {

//                 List<String> nameParts = new List<String>();

//                 String appTitle   = applicantAssociation.Contact__r.Title__c;
//                 String salutation = applicantAssociation.Contact__r.Salutation;

//                 if (String.isNotBlank(appTitle)) {
//                     nameParts.add(appTitle);
//                 } else if (String.isNotBlank(salutation)) {
//                     nameParts.add(salutation);
//                 }

//                 if (String.isNotBlank(applicantAssociation.Contact__r.FirstName)) {
//                     nameParts.add(applicantAssociation.Contact__r.FirstName);
//                 }

//                 if (String.isNotBlank(applicantAssociation.Contact__r.LastName)) {
//                     nameParts.add(applicantAssociation.Contact__r.LastName);
//                 }

//                 applicantName = String.join(nameParts, ' ');
//             }

//             /*
//              * ----------------------------------------------------
//              * HOST NAME
//              * ----------------------------------------------------
//              */

//             String hostName = '';

//             Applicant_Host_Association__c hostAssociation = hostByProposal.get(mapping.Proposal__c);

//             if (hostAssociation != null && hostAssociation.Host__r != null) {
//                 hostName = hostAssociation.Host__r.Name;
//             }

//             /*
//              * ----------------------------------------------------
//              * PERSONALIZED URL
//              * ----------------------------------------------------
//              */

//             String personalizedURL;

//             if (String.isBlank(mapping.Reviewer__r.Firebase_UID__c)) {
//                 personalizedURL =
//                     baseURL +
//                     '?reviewerId=' + EncodingUtil.urlEncode(reviewerId, 'UTF-8') +
//                     '&title=' + EncodingUtil.urlEncode(title, 'UTF-8') +
//                     '&firstName=' + EncodingUtil.urlEncode(firstName, 'UTF-8') +
//                     '&lastName=' + EncodingUtil.urlEncode(lastName, 'UTF-8') +
//                     '&reviewerType=' + EncodingUtil.urlEncode(reviewerType, 'UTF-8') +
//                     '&deadlineDate=' + EncodingUtil.urlEncode(deadlineDate, 'UTF-8') +
//                     '&email=' + EncodingUtil.urlEncode(emailAddress, 'UTF-8');
//             } else {
//                 personalizedURL = loginURL;
//             }

//             /*
//              * ----------------------------------------------------
//              * ACCEPT URL
//              * ----------------------------------------------------
//              */

//             String encodedRedirect = EncodingUtil.urlEncode(personalizedURL, 'UTF-8');

//             String acceptedURL =
//                 reactBaseUrl +
//                 'reviewer-action?proposalId=' + mapping.Proposal__c +
//                 '&reviewerId=' + reviewerId +
//                 '&reviewerMappingId=' + mapping.Id +
//                 '&actionType=Accepted' +
//                 '&redirectUrl=' + encodedRedirect;

//             /*
//              * ----------------------------------------------------
//              * MERGE VALUES
//              * ----------------------------------------------------
//              *
//              * These are passed to SESService.
//              *
//              * IMPORTANT:
//              * Your SESService must replace these placeholders
//              * in the template.
//              * ----------------------------------------------------
//              */

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Reviewer_FirstName' => firstName,
//                 'Reviewer_LastName'  => lastName,
//                 'ProposalId'         => proposalIdText,
//                 'SchemeName'         => schemeName,
//                 'ApplicantName'      => applicantName,
//                 'HostInstitution'    => hostName,
//                 'ProjectTitle'       => projectTitle,
//                 'ProjectAbstract'    => projectAbstract,
//                 'ReviewerMappingId'  => String.valueOf(mapping.Id),
//                 'ReviewerId'         => reviewerId,
//                 'ProposalIdRecord'   => String.valueOf(mapping.Proposal__c),
//                 'ReviewerType'       => reviewerType,
//                 'DeadlineDate'       => deadlineDate,
//                 'PersonalizedURL'    => personalizedURL,
//                 'AcceptedURL'        => acceptedURL,
//                 'Email'              => emailAddress
//             };

//             System.debug('Reviewer Assignment Merge Values ==> ' + mergeValues);

//             /*
//              * ----------------------------------------------------
//              * SEND THROUGH SES
//              * ----------------------------------------------------
//              */

//             try {
//                 HttpResponse response = SESService.sendEmail(emailAddress, selectedTemplate, mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     System.debug(
//                         'Reviewer assignment email sent successfully. ' +
//                         'Mapping Id: ' + mapping.Id +
//                         ', Email: ' + emailAddress +
//                         ', Template: ' + selectedTemplate +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'Reviewer assignment email failed. ' +
//                         'Mapping Id: ' + mapping.Id +
//                         ', Email: ' + emailAddress +
//                         ', Template: ' + selectedTemplate +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'Reviewer assignment email exception. ' +
//                     'Mapping Id: ' + mapping.Id +
//                     ', Email: ' + emailAddress +
//                     ', Template: ' + selectedTemplate +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }
//         }
//     }
//     private void processContactReferee() {    
//         List<Additional_Partcipant__c> referees = [ SELECT Id, Proposal__c, Email__c, Title__c, First_Name__c, Last_Name__c,Roles__c FROM Additional_Partcipant__c WHERE Id IN :recordIds ];
//         if (referees.isEmpty()) {
//             return;
//         }
//         Set<Id> proposalIds = new Set<Id>();
//         for (Additional_Partcipant__c referee : referees) {
//             if (referee.Proposal__c != null) {
//                 proposalIds.add(referee.Proposal__c);
//             }
//         }
//         Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
//         if (!proposalIds.isEmpty()) {
//             for (Applicant_Proposal_Association__c apa : [
//                 SELECT Id,
//                        Proposal__c,
//                        Contact__c,
//                        Contact__r.Title__c,
//                        Contact__r.Salutation,
//                        Contact__r.FirstName,
//                        Contact__r.LastName,
//                        Contact__r.Email
//                 FROM Applicant_Proposal_Association__c
//                 WHERE Proposal__c IN :proposalIds
//             ]) {
//                 if (!applicantByProposal.containsKey(apa.Proposal__c)) {
//                     applicantByProposal.put(
//                         apa.Proposal__c,
//                         apa
//                     );
//                 }
//             }
//         }
//         List<Notification__c>notifContact = new List<Notification__c>();
//         for (Additional_Partcipant__c referee : referees) {
//             Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(referee.Proposal__c);
//             if ( applicantAssociation == null || applicantAssociation.Contact__r == null || String.isBlank(applicantAssociation.Contact__r.Email) ) {
//                 System.debug('Skipping CONREFEREE email. ' + 'No Contact found for Proposal: ' + referee.Proposal__c);
//                 continue;
//             }
//             List<String> refereeNameParts = new List<String>();
            
    
//             if (String.isNotBlank(referee.Title__c)) {
//                 refereeNameParts.add(referee.Title__c);
//             }
    
//             if (String.isNotBlank(referee.First_Name__c)) {
//                 refereeNameParts.add(referee.First_Name__c);
//             }
    
//             if (String.isNotBlank(referee.Last_Name__c)) {
//                 refereeNameParts.add(referee.Last_Name__c);
//             }
    
//             String refereeName =  String.join( refereeNameParts,   ' '  );
    
//             Contact contact = applicantAssociation.Contact__r;
            
//             Notification__c nc = new Notification__c();
//             nc.Contact__c = applicantAssociation.Contact__c;
//             nc.Expiry_Date__c = system.today().addDays(10);
//             nc.Title__c = referee.Roles__c + ' Uploaded Document';
//             nc.Description__c = 'Document has been Updated by ' +  refereeName;
//             notifContact.add(nc);
            
    
//             List<String> contactNameParts = new List<String>();
//             if (String.isNotBlank(contact.Title__c)) {
//                 contactNameParts.add(contact.Title__c );
//             } else if (String.isNotBlank(contact.Salutation)) {
//                 contactNameParts.add(
//                     contact.Salutation
//                 );
//             }
//             if (String.isNotBlank(contact.FirstName)) {
//                 contactNameParts.add(
//                     contact.FirstName
//                 );
//             }
//             if (String.isNotBlank(contact.LastName)) {
//                 contactNameParts.add(
//                     contact.LastName
//                 );
//             }
//             String applicantName = String.join(contactNameParts, ' ');
    
//             Map<String, String> mergeValues = new Map<String, String>{ 'ApplicantName' => applicantName,  'RefereeName' =>  refereeName  };
//             System.debug( 'CONREFEREE Merge Values ==> ' +  mergeValues );
//             try {
    
//                 HttpResponse response = SESService.sendEmail(
//                         contact.Email,
//                         templateDeveloperName,
//                         mergeValues
//                     );
    
    
//                 if (
//                     response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300
//                 ) {
    
//                     System.debug(
//                         'CONREFEREE email sent successfully. ' +
//                         'Referee Id: ' + referee.Id +
//                         ', Contact Id: ' + contact.Id +
//                         ', Contact Email: ' + contact.Email
//                     );
    
//                 } else {
    
//                     System.debug(
//                         'CONREFEREE email failed. ' +
//                         'Referee Id: ' + referee.Id +
//                         ', Contact Id: ' + contact.Id +
//                         ', Status: ' +
//                         (
//                             response == null
//                                 ? 'NULL'
//                                 : String.valueOf(
//                                     response.getStatusCode()
//                                 )
//                         ) +
//                         ', Body: ' +
//                         (
//                             response == null
//                                 ? ''
//                                 : response.getBody()
//                         )
//                     );
//                 }
    
//             } catch (Exception ex) {
    
//                 System.debug(
//                     'CONREFEREE email exception. ' +
//                     'Referee Id: ' + referee.Id +
//                     ', Contact Id: ' + contact.Id +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }
//         }
//         if (!notifContact.isEmpty()){
//             insert notifContact;
//         }

//     }

//     /*
//      * ============================================================
//      * PROPOSAL PARTICIPANT HOST
//      * ============================================================
//      */
//     private void processProposalParticipantHost() {

//         List<Proposal_Participant_Association__c> records = [
//             SELECT Id,
//                    Participant__c,
//                    Participant__r.Salutation,
//                    Participant__r.Title__c,
//                    Participant__r.FirstName,
//                    Participant__r.LastName,
//                    Participant__r.Email,
//                    Proposal__c,
//                    Proposal__r.Proposal_Id__c,
//                    Proposal__r.Yearly_Scheme__r.Scheme__c
//             FROM Proposal_Participant_Association__c
//             WHERE Id IN :recordIds
//         ];

//         List<Proposal_Participant_Association__c> recordsToUpdate = new List<Proposal_Participant_Association__c>();

//         for (Proposal_Participant_Association__c ppa : records) {

//             String toEmail = ppa.Participant__r != null ? ppa.Participant__r.Email : null;

//             if (String.isBlank(toEmail)) {
//                 continue;
//             }

//             String title = String.isNotBlank(ppa.Participant__r.Salutation)
//                 ? ppa.Participant__r.Salutation
//                 : ppa.Participant__r.Title__c;

//             String invitationLink = invitationLinks.get(ppa.Id);

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Title'          => title,
//                 'FirstName'      => ppa.Participant__r.FirstName,
//                 'LastName'       => ppa.Participant__r.LastName,
//                 'ProposalId'     => ppa.Proposal__r != null ? ppa.Proposal__r.Proposal_Id__c : null,
//                 'SchemeName'     => ppa.Proposal__r != null ? ppa.Proposal__r.Yearly_Scheme__r.Scheme__c : null,
//                 'Email'          => toEmail,
//                 'InvitationLink' => invitationLink
//             };

//             System.debug('Proposal Participant Host Merge Values ==> ' + mergeValues);

//             Boolean emailSent = false;

//             try {
//                 HttpResponse response = SESService.sendEmail(toEmail, templateDeveloperName, mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     emailSent = true;
//                     System.debug(
//                         'Proposal Participant host invitation email sent successfully. ' +
//                         'Record Id: ' + ppa.Id +
//                         ', Email: ' + toEmail +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'Proposal Participant host invitation email failed. ' +
//                         'Record Id: ' + ppa.Id +
//                         ', Email: ' + toEmail +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'Proposal Participant host invitation email exception. ' +
//                     'Record Id: ' + ppa.Id +
//                     ', Email: ' + toEmail +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }

//             recordsToUpdate.add(
//                 new Proposal_Participant_Association__c(
//                     Id = ppa.Id,
//                     Invitation_Link__c = invitationLink,
//                     Email_Sent__c = emailSent
//                 )
//             );
//         }

//         if (!recordsToUpdate.isEmpty()) {
//             update recordsToUpdate;
//         }
//     }

//     /*
//      * ============================================================
//      * FULL APPLICATION ELIGIBLE
//      * ============================================================
//      * recordIds here are Proposal__c Ids (not a child object) - see
//      * ProposalTriggerHandler.notifyApplicantOnFullApplicationEligibility, which enqueues this
//      * job as soon as Proposal_Status__c becomes 'Full Application'. Mirrors
//      * processWOHICollaboration above: creates the in-app Notification__c here (the
//      * After_Insert_Notification_Create_Notification_Status flow creates the matching
//      * Notification_Status__c automatically) and sends the email via SESService in the same pass.
//      */
//     private void processFullApplicationEligible() {

//         List<Proposal__c> proposals = [
//             SELECT Id,
//                    Proposal_Id__c,
//                    Yearly_Scheme__r.Scheme_Items__r.Name
//             FROM Proposal__c
//             WHERE Id IN :recordIds
//         ];

//         if (proposals.isEmpty()) {
//             return;
//         }

//         Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
//             new Map<Id, Applicant_Proposal_Association__c>();

//         for (
//             Applicant_Proposal_Association__c apa : [
//                 SELECT Proposal__c,
//                        Contact__c,
//                        Contact__r.Title__c,
//                        Contact__r.Salutation,
//                        Contact__r.FirstName,
//                        Contact__r.LastName,
//                        Contact__r.Email
//                 FROM Applicant_Proposal_Association__c
//                 WHERE Proposal__c IN :recordIds
//                 AND Contact__c != null
//                 ORDER BY CreatedDate ASC
//             ]
//         ) {
//             if (!applicantByProposal.containsKey(apa.Proposal__c)) {
//                 applicantByProposal.put(apa.Proposal__c, apa);
//             }
//         }

//         URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
//         String reactBaseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c)) ? reactSiteLink.URL_Value__c : '';
//         if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
//             reactBaseUrl += '/';
//         }
//         String portalLoginURL = reactBaseUrl + 'login';

//         List<Notification__c> notificationsToInsert = new List<Notification__c>();

//         for (Proposal__c proposal : proposals) {

//             Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(proposal.Id);
//             if (applicantAssociation == null || applicantAssociation.Contact__r == null) {
//                 System.debug('Skipping FULL_APPLICATION_ELIGIBLE - no Applicant found for Proposal: ' + proposal.Id);
//                 continue;
//             }

//             Contact contact = applicantAssociation.Contact__r;

//             String proposalIdText = proposal.Proposal_Id__c == null ? '' : proposal.Proposal_Id__c;
//             String schemeName = (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null)
//                 ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name
//                 : '';

//             List<String> nameParts = new List<String>();
//             if (String.isNotBlank(contact.Title__c)) {
//                 nameParts.add(contact.Title__c);
//             } else if (String.isNotBlank(contact.Salutation)) {
//                 nameParts.add(contact.Salutation);
//             }
//             if (String.isNotBlank(contact.FirstName)) {
//                 nameParts.add(contact.FirstName);
//             }
//             if (String.isNotBlank(contact.LastName)) {
//                 nameParts.add(contact.LastName);
//             }
//             String applicantName = String.join(nameParts, ' ');

//             Notification__c notif = new Notification__c();
//             notif.Contact__c = applicantAssociation.Contact__c;
//             notif.Title__c = 'Eligible for Full Application';
//             notif.Description__c = 'Your proposal ' + proposalIdText + ' is now eligible for the Full Application stage under ' + schemeName + '.';
//             notif.Expiry_Date__c = System.today().addDays(10);
//             notificationsToInsert.add(notif);

//             if (String.isBlank(contact.Email)) {
//                 System.debug('Skipping FULL_APPLICATION_ELIGIBLE email - no Contact email for Proposal: ' + proposal.Id);
//                 continue;
//             }

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Applicant_Name' => applicantName,
//                 'ProposalId'     => proposalIdText,
//                 'SchemeName'     => schemeName,
//                 'PortalLink'     => portalLoginURL
//             };

//             System.debug('Full Application Eligible Merge Values ==> ' + mergeValues);

//             try {
//                 HttpResponse response = SESService.sendEmail(contact.Email, 'Eligible_for_Full_Stage_Email_Template', mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     System.debug(
//                         'Full Application eligible email sent successfully. ' +
//                         'Proposal Id: ' + proposal.Id +
//                         ', Email: ' + contact.Email +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'Full Application eligible email failed. ' +
//                         'Proposal Id: ' + proposal.Id +
//                         ', Email: ' + contact.Email +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'Full Application eligible email exception. ' +
//                     'Proposal Id: ' + proposal.Id +
//                     ', Email: ' + contact.Email +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }
//         }

//         if (!notificationsToInsert.isEmpty()) {
//             insert notificationsToInsert;
//         }
//     }

//     /*
//      * ============================================================
//      * PROPOSAL PARTICIPANT DOCUMENT SUBMITTED
//      * ============================================================
//      * recordIds here are Proposal_Participant_Association__c Ids - enqueued from
//      * ProposalParticipantTriggerHandler.createDocumentUploadedNotifications, at the same
//      * moment (Document_Uploaded__c just flipped to true) that already creates the
//      * Notification__c for this event - this just adds the matching applicant-facing email.
//      */
//     private void processProposalParticipantDocumentSubmitted() {

//         List<Proposal_Participant_Association__c> ppas = [
//             SELECT Id, Roles__c, Proposal__c, Proposal__r.Proposal_Id__c, Participant__r.Name
//             FROM Proposal_Participant_Association__c
//             WHERE Id IN :recordIds
//         ];

//         if (ppas.isEmpty()) {
//             return;
//         }

//         Set<Id> proposalIds = new Set<Id>();
//         for (Proposal_Participant_Association__c ppa : ppas) {
//             if (ppa.Proposal__c != null) {
//                 proposalIds.add(ppa.Proposal__c);
//             }
//         }

//         Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
//             new Map<Id, Applicant_Proposal_Association__c>();

//         if (!proposalIds.isEmpty()) {
//             for (
//                 Applicant_Proposal_Association__c apa : [
//                     SELECT Proposal__c,
//                            Contact__c,
//                            Contact__r.Title__c,
//                            Contact__r.Salutation,
//                            Contact__r.FirstName,
//                            Contact__r.LastName,
//                            Contact__r.Email
//                     FROM Applicant_Proposal_Association__c
//                     WHERE Proposal__c IN :proposalIds
//                     AND Contact__c != null
//                     ORDER BY CreatedDate ASC
//                 ]
//             ) {
//                 if (!applicantByProposal.containsKey(apa.Proposal__c)) {
//                     applicantByProposal.put(apa.Proposal__c, apa);
//                 }
//             }
//         }

//         for (Proposal_Participant_Association__c ppa : ppas) {

//             Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(ppa.Proposal__c);
//             if (applicantAssociation == null || applicantAssociation.Contact__r == null || String.isBlank(applicantAssociation.Contact__r.Email)) {
//                 System.debug('Skipping PPA_DOCUMENT_SUBMITTED email - no Applicant email for Proposal: ' + ppa.Proposal__c);
//                 continue;
//             }

//             Contact contact = applicantAssociation.Contact__r;

//             List<String> nameParts = new List<String>();
//             if (String.isNotBlank(contact.Title__c)) {
//                 nameParts.add(contact.Title__c);
//             } else if (String.isNotBlank(contact.Salutation)) {
//                 nameParts.add(contact.Salutation);
//             }
//             if (String.isNotBlank(contact.FirstName)) {
//                 nameParts.add(contact.FirstName);
//             }
//             if (String.isNotBlank(contact.LastName)) {
//                 nameParts.add(contact.LastName);
//             }
//             String applicantName = String.join(nameParts, ' ');

//             String roleLabel = String.isNotBlank(ppa.Roles__c) ? ppa.Roles__c : 'Participant';
//             String participantName = (ppa.Participant__r != null && String.isNotBlank(ppa.Participant__r.Name))
//                 ? ppa.Participant__r.Name
//                 : '';
//             String proposalIdText = (ppa.Proposal__r != null && String.isNotBlank(ppa.Proposal__r.Proposal_Id__c))
//                 ? ppa.Proposal__r.Proposal_Id__c
//                 : '';

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Applicant_Name'   => applicantName,
//                 'Role'             => roleLabel,
//                 'Participant_Name' => participantName,
//                 'ProposalId'       => proposalIdText
//             };

//             System.debug('PPA Document Submitted Merge Values ==> ' + mergeValues);

//             try {
//                 HttpResponse response = SESService.sendEmail(contact.Email, 'Proposal_Participant_Document_Submitted_Email_Template', mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     System.debug(
//                         'PPA Document Submitted email sent successfully. ' +
//                         'PPA Id: ' + ppa.Id +
//                         ', Email: ' + contact.Email +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'PPA Document Submitted email failed. ' +
//                         'PPA Id: ' + ppa.Id +
//                         ', Email: ' + contact.Email +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'PPA Document Submitted email exception. ' +
//                     'PPA Id: ' + ppa.Id +
//                     ', Email: ' + contact.Email +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }
//         }
//     }

//     /*
//      * ============================================================
//      * SUPERVISOR FULL SUBMISSION
//      * ============================================================
//      * recordIds here are Proposal__c Ids - enqueued from
//      * ProposalTriggerHandler.notifySupervisorFullSubmission as soon as
//      * Peer_Application_Stage__c transitions to 'Final Submit'. The Supervisor's name isn't
//      * on the Proposal itself - it's looked up fresh here from
//      * Proposal_Participant_Association__c (Roles__c = 'Supervisor'), taking the most
//      * recently created one per Proposal if more than one exists.
//      */
//     private void processSupervisorFullSubmission() {

//         List<Proposal__c> proposals = [
//             SELECT Id, Proposal_Id__c, Application_Stages__c
//             FROM Proposal__c
//             WHERE Id IN :recordIds
//         ];

//         if (proposals.isEmpty()) {
//             return;
//         }

//         Map<Id, String> supervisorNameByProposal = new Map<Id, String>();
//         for (
//             Proposal_Participant_Association__c ppa : [
//                 SELECT Proposal__c, Participant__r.Name
//                 FROM Proposal_Participant_Association__c
//                 WHERE Proposal__c IN :recordIds
//                 AND Roles__c = 'Supervisor'
//                 ORDER BY CreatedDate DESC
//             ]
//         ) {
//             if (!supervisorNameByProposal.containsKey(ppa.Proposal__c)) {
//                 supervisorNameByProposal.put(
//                     ppa.Proposal__c,
//                     ppa.Participant__r != null ? ppa.Participant__r.Name : null
//                 );
//             }
//         }

//         Map<Id, Applicant_Proposal_Association__c> applicantByProposal =
//             new Map<Id, Applicant_Proposal_Association__c>();

//         for (
//             Applicant_Proposal_Association__c apa : [
//                 SELECT Proposal__c,
//                        Contact__c,
//                        Contact__r.Title__c,
//                        Contact__r.Salutation,
//                        Contact__r.FirstName,
//                        Contact__r.LastName,
//                        Contact__r.Email
//                 FROM Applicant_Proposal_Association__c
//                 WHERE Proposal__c IN :recordIds
//                 AND Contact__c != null
//                 ORDER BY CreatedDate ASC
//             ]
//         ) {
//             if (!applicantByProposal.containsKey(apa.Proposal__c)) {
//                 applicantByProposal.put(apa.Proposal__c, apa);
//             }
//         }

//         List<Notification__c> notificationsToInsert = new List<Notification__c>();

//         for (Proposal__c proposal : proposals) {

//             String supervisorName = supervisorNameByProposal.get(proposal.Id);
//             if (String.isBlank(supervisorName)) {
//                 System.debug('Skipping SUPERVISOR_FULL_SUBMISSION email - no Supervisor found for Proposal: ' + proposal.Id);
//                 continue;
//             }

//             Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(proposal.Id);
//             if (applicantAssociation == null || applicantAssociation.Contact__r == null || String.isBlank(applicantAssociation.Contact__r.Email)) {
//                 System.debug('Skipping SUPERVISOR_FULL_SUBMISSION email - no Applicant email for Proposal: ' + proposal.Id);
//                 continue;
//             }

//             Contact contact = applicantAssociation.Contact__r;

//             List<String> nameParts = new List<String>();
//             if (String.isNotBlank(contact.Title__c)) {
//                 nameParts.add(contact.Title__c);
//             } else if (String.isNotBlank(contact.Salutation)) {
//                 nameParts.add(contact.Salutation);
//             }
//             if (String.isNotBlank(contact.FirstName)) {
//                 nameParts.add(contact.FirstName);
//             }
//             if (String.isNotBlank(contact.LastName)) {
//                 nameParts.add(contact.LastName);
//             }
//             String applicantName = String.join(nameParts, ' ');

//             String proposalIdText = String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : '';
//             String applicationStage = String.isNotBlank(proposal.Application_Stages__c) ? proposal.Application_Stages__c : 'Full';

//             Notification__c notif = new Notification__c();
//             notif.Contact__c = applicantAssociation.Contact__c;
//             notif.Title__c = 'Full Application Submitted';
//             notif.Description__c = 'Your Supervisor (' + supervisorName + ') has submitted the Full Application.';
//             notif.Expiry_Date__c = System.today().addDays(10);
//             notificationsToInsert.add(notif);

//             Map<String, String> mergeValues = new Map<String, String>{
//                 'Applicant_Name'   => applicantName,
//                 'Supervisor_Name'  => supervisorName,
//                 'ApplicationStage' => applicationStage,
//                 'ProposalId'       => proposalIdText
//             };

//             System.debug('Supervisor Full Submission Merge Values ==> ' + mergeValues);

//             try {
//                 HttpResponse response = SESService.sendEmail(contact.Email, 'Supervisor_Full_Submission_Email_Template', mergeValues);

//                 if (response != null && response.getStatusCode() >= 200 && response.getStatusCode() < 300) {
//                     System.debug(
//                         'Supervisor Full Submission email sent successfully. ' +
//                         'Proposal Id: ' + proposal.Id +
//                         ', Email: ' + contact.Email +
//                         ', Status: ' + response.getStatusCode()
//                     );
//                 } else {
//                     System.debug(
//                         'Supervisor Full Submission email failed. ' +
//                         'Proposal Id: ' + proposal.Id +
//                         ', Email: ' + contact.Email +
//                         ', Status: ' + (response == null ? 'NULL' : String.valueOf(response.getStatusCode())) +
//                         ', Body: ' + (response == null ? '' : response.getBody())
//                     );
//                 }
//             } catch (Exception ex) {
//                 System.debug(
//                     'Supervisor Full Submission email exception. ' +
//                     'Proposal Id: ' + proposal.Id +
//                     ', Email: ' + contact.Email +
//                     ', Error: ' + ex.getMessage()
//                 );
//             }
//         }

//         if (!notificationsToInsert.isEmpty()) {
//             insert notificationsToInsert;
//         }
//     }

//     /*
//      * ============================================================
//      * REVIEWER MAPPING APPROVED
//      * ============================================================
//      * recordIds here are Reviewer_Mapping__c Ids - see
//      * ReviewerMappingTriggerHandler.handleAfterUpdate, which enqueues this job as soon as
//      * Grant_Member_Status__c becomes 'Approved'. Ported from the old
//      * ReviewerController.sendReviewerAssignmentEmails (previously called synchronously, right
//      * after Reviewer_Mapping__c creation) - same templates, same personalized-link logic, same
//      * manual {!Object.Field}-style placeholder replacement. Moved here so it (a) runs async in
//      * a context that allows the callout-adjacent Messaging.sendEmail work without risking the
//      * record creation transaction, and (b) fires at the new trigger point - approval, not
//      * creation - and any failure here only fails this queued job, never the caller's DML.
//      */
//     private void processReviewerMappingApproved() {

//         List<Reviewer_Mapping__c> mappings = [
//             SELECT Id, Reviewer__r.Email_Address__c, Reviewer__r.Title__c, Reviewer__r.First_Name__c, Reviewer__r.Last_Name__c,
//                    Proposal__r.Proposal_Id__c, Scheme_Name__c, Reviewer__r.Firebase_UID__c, Reviewer__r.Reviewer_Type__c,
//                    Proposal__r.Application_Stages__c, Proposal__r.Project_Title__c, Deadline_Date__c,
//                    Proposal__r.Abstract_of_proposed_work__c, Reviewer_Type__c, Proposal__c
//             FROM Reviewer_Mapping__c
//             WHERE Id IN :recordIds
//         ];

//         if (mappings.isEmpty()) {
//             return;
//         }

//         Map<String, EmailTemplate> templateMap = new Map<String, EmailTemplate>();
//         for (EmailTemplate et : [
//             SELECT Id, DeveloperName, Subject, Body, HtmlValue
//             FROM EmailTemplate
//             WHERE DeveloperName IN ('New_Proposal_Assignment', 'X19ReviewInvitation')
//             AND IsActive = true
//         ]) {
//             templateMap.put(et.DeveloperName, et);
//         }

//         URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
//         String reactBaseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c)) ? reactSiteLink.URL_Value__c : '';
//         if (String.isNotBlank(reactBaseUrl) && !reactBaseUrl.endsWith('/')) {
//             reactBaseUrl += '/';
//         }
//         String baseURL = reactBaseUrl + 'reviewer_register_verifyemail';
//         String loginURL = reactBaseUrl + 'login';

//         Set<Id> proposalIds = new Set<Id>();
//         for (Reviewer_Mapping__c mapping : mappings) {
//             if (mapping.Proposal__c != null) {
//                 proposalIds.add(mapping.Proposal__c);
//             }
//         }

//         Map<Id, Applicant_Proposal_Association__c> applicantByProposal = new Map<Id, Applicant_Proposal_Association__c>();
//         for (Applicant_Proposal_Association__c apa : [
//             SELECT Proposal__c, Contact__r.Title__c, Contact__r.Salutation, Contact__r.FirstName, Contact__r.LastName
//             FROM Applicant_Proposal_Association__c
//             WHERE Proposal__c IN :proposalIds
//             ORDER BY CreatedDate ASC
//         ]) {
//             if (!applicantByProposal.containsKey(apa.Proposal__c)) {
//                 applicantByProposal.put(apa.Proposal__c, apa);
//             }
//         }

//         Map<Id, Applicant_Host_Association__c> hostByProposal = new Map<Id, Applicant_Host_Association__c>();
//         for (Applicant_Host_Association__c aha : [
//             SELECT Proposal__c, Host__r.Name
//             FROM Applicant_Host_Association__c
//             WHERE Proposal__c IN :proposalIds
//         ]) {
//             if (!hostByProposal.containsKey(aha.Proposal__c)) {
//                 hostByProposal.put(aha.Proposal__c, aha);
//             }
//         }

//         List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
//         List<Id> mappingIdsByEmail = new List<Id>();

//         for (Reviewer_Mapping__c mapping : mappings) {

//             if (mapping.Reviewer__r == null || String.isBlank(mapping.Reviewer__r.Email_Address__c)) {
//                 System.debug('Skipping reviewer assignment email - no Reviewer email for mapping: ' + mapping.Id);
//                 continue;
//             }

//             // Defense-in-depth: only email a reviewer whose Reviewer_Type__c actually matches
//             // the proposal's stage (Prelims -> Ex-Grantee, Full -> Peer).
//             String proposalStage = mapping.Proposal__r != null ? mapping.Proposal__r.Application_Stages__c : null;
//             String expectedTypeForStage = (proposalStage == 'Prelims')
//                 ? 'Ex-Grantee'
//                 : (proposalStage == 'Full') ? 'Peer' : null;
//             if (String.isNotBlank(expectedTypeForStage) && mapping.Reviewer__r.Reviewer_Type__c != expectedTypeForStage) {
//                 System.debug('Skipping reviewer assignment email - Reviewer_Type__c mismatch for stage ' + proposalStage
//                     + ': ' + mapping.Reviewer__r.Reviewer_Type__c);
//                 continue;
//             }

//             EmailTemplate template = (proposalStage == 'Full')
//                 ? templateMap.get('X19ReviewInvitation')
//                 : templateMap.get('New_Proposal_Assignment');
//             if (template == null) {
//                 System.debug('Skipping reviewer assignment email - template not found/active for stage ' + proposalStage);
//                 continue;
//             }

//             String emailHtml = template.HtmlValue == null ? '' : template.HtmlValue;
//             String emailText = template.Body == null ? '' : template.Body;
//             String reviewerId = mapping.Reviewer__r.Id == null ? '' : String.valueOf(mapping.Reviewer__r.Id);
//             String title = mapping.Reviewer__r.Title__c == null ? '' : mapping.Reviewer__r.Title__c;
//             String firstName = mapping.Reviewer__r.First_Name__c == null ? '' : mapping.Reviewer__r.First_Name__c;
//             String lastName = mapping.Reviewer__r.Last_Name__c == null ? '' : mapping.Reviewer__r.Last_Name__c;
//             String emailAddress = mapping.Reviewer__r.Email_Address__c;
//             String proposalIdText = mapping.Proposal__r.Proposal_Id__c == null ? '' : mapping.Proposal__r.Proposal_Id__c;
//             String schemeName = mapping.Scheme_Name__c == null ? '' : mapping.Scheme_Name__c;

//             String applicantName = '';
//             Applicant_Proposal_Association__c applicantAssociation = applicantByProposal.get(mapping.Proposal__c);
//             if (applicantAssociation != null && applicantAssociation.Contact__r != null) {
//                 List<String> nameParts = new List<String>();
//                 String appTitle = applicantAssociation.Contact__r.Title__c;
//                 String salutation = applicantAssociation.Contact__r.Salutation;
//                 if (String.isNotBlank(appTitle)) {
//                     nameParts.add(appTitle);
//                 } else if (String.isNotBlank(salutation)) {
//                     nameParts.add(salutation);
//                 }
//                 if (String.isNotBlank(applicantAssociation.Contact__r.FirstName)) {
//                     nameParts.add(applicantAssociation.Contact__r.FirstName);
//                 }
//                 if (String.isNotBlank(applicantAssociation.Contact__r.LastName)) {
//                     nameParts.add(applicantAssociation.Contact__r.LastName);
//                 }
//                 applicantName = String.join(nameParts, ' ');
//             }

//             String hostName = '';
//             Applicant_Host_Association__c hostAssociation = hostByProposal.get(mapping.Proposal__c);
//             if (hostAssociation != null && hostAssociation.Host__r != null) {
//                 hostName = hostAssociation.Host__r.Name;
//             }

//             String reviewerType = mapping.Reviewer_Type__c == null ? '' : mapping.Reviewer_Type__c;
//             String deadlineDate = mapping.Deadline_Date__c == null ? '' : String.valueOf(mapping.Deadline_Date__c);

//             String personalizedURL;
//             if (String.isBlank(mapping.Reviewer__r.Firebase_UID__c)) {
//                 personalizedURL = baseURL +
//                     '?reviewerId=' + EncodingUtil.urlEncode(reviewerId, 'UTF-8') +
//                     '&title=' + EncodingUtil.urlEncode(title, 'UTF-8') +
//                     '&firstName=' + EncodingUtil.urlEncode(firstName, 'UTF-8') +
//                     '&lastName=' + EncodingUtil.urlEncode(lastName, 'UTF-8') +
//                     '&reviewerType=' + EncodingUtil.urlEncode(reviewerType, 'UTF-8') +
//                     '&deadlineDate=' + EncodingUtil.urlEncode(deadlineDate, 'UTF-8') +
//                     '&email=' + EncodingUtil.urlEncode(emailAddress, 'UTF-8');
//             } else {
//                 personalizedURL = loginURL;
//             }

//             String projectTitle = mapping.Proposal__r.Project_Title__c == null ? '' : mapping.Proposal__r.Project_Title__c;
//             String projectAbstract = mapping.Proposal__r.Proposed_Research_highlighting_Elements__c  == null ? '' : mapping.Proposal__r.Proposed_Research_highlighting_Elements__c ;
//             String encodedRedirect = EncodingUtil.urlEncode(personalizedURL, 'UTF-8');
//             String originalAcceptParam = 'actionType=Accepted';
//             String acceptedURL = reactBaseUrl + 'reviewer-action?proposalId=' + mapping.Proposal__c +
//                 '&reviewerId=' + reviewerId +
//                 '&reviewerMappingId=' + mapping.Id +
//                 '&actionType=Accepted&redirectUrl=' + encodedRedirect;

//             emailHtml = emailHtml.replace(REVIEWER_REGISTER_URL_PLACEHOLDER, personalizedURL);
//             emailHtml = emailHtml.replace(originalAcceptParam, acceptedURL);
//             emailHtml = emailHtml.replace('{!Reviewer__c.First_Name__c}', firstName);
//             emailHtml = emailHtml.replace('{!Reviewer__c.Last_Name__c}', lastName);
//             emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Proposal_ID_Text__c}', proposalIdText);
//             emailHtml = emailHtml.replace('{Applicants_name}', applicantName);
//             emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Applicant_Name__c}', applicantName);
//             emailHtml = emailHtml.replace('{HostInstitution}', hostName);
//             emailHtml = emailHtml.replace('{!Reviewer_Mapping__r.Proposal__r.Project_Title__c}', projectTitle);
//             emailHtml = emailHtml.replace('{!Reviewer_Mapping__r.Proposal__r.Proposed_Research_highlighting_Elements__c }', projectAbstract);
//             emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Id}', String.valueOf(mapping.Id));
//             emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Scheme_Name__c}', schemeName);
//             emailHtml = emailHtml.replace('{!Reviewer__c.Id}', reviewerId);
//             emailHtml = emailHtml.replace('{!Reviewer_Mapping__c.Proposal__c}', String.valueOf(mapping.Proposal__c));

//             emailText = emailText.replace(REVIEWER_REGISTER_URL_PLACEHOLDER, personalizedURL);
//             emailText = emailText.replace(originalAcceptParam, acceptedURL);
//             emailText = emailText.replace('{!Reviewer__c.First_Name__c}', firstName);
//             emailText = emailText.replace('{!Reviewer__c.Last_Name__c}', lastName);
//             emailText = emailText.replace('{!Reviewer_Mapping__c.Proposal_ID_Text__c}', proposalIdText);
//             emailText = emailText.replace('{!Reviewer_Mapping__c.Scheme_Name__c}', schemeName);
//             emailText = emailText.replace('{Applicants_name}', applicantName);
//             emailText = emailText.replace('{HostInstitution}', hostName);
//             emailText = emailText.replace('{!Reviewer_Mapping__r.Proposal__r.Project_Title__c}', projectTitle);
//             emailText = emailText.replace('{!Reviewer_Mapping__r.Proposal__r.Proposed_Research_highlighting_Elements__c }', projectAbstract);
//             emailText = emailText.replace('{!Reviewer_Mapping__c.Id}', String.valueOf(mapping.Id));
//             emailText = emailText.replace('{!Reviewer__c.Id}', reviewerId);
//             emailText = emailText.replace('{!Reviewer_Mapping__c.Proposal__c}', String.valueOf(mapping.Proposal__c));

//             try {
//                 Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
//                 email.setToAddresses(new List<String>{ emailAddress });
//                 email.setSubject(template.Subject);
//                 email.setSaveAsActivity(false);
//                 email.setHtmlBody(emailHtml);
//                 email.setPlainTextBody(emailText);
//                 emails.add(email);
//                 mappingIdsByEmail.add(mapping.Id);
//             } catch (Exception e) {
//                 System.debug('Reviewer assignment email build failed for mapping ' + mapping.Id + ': ' + e.getMessage());
//             }
//         }

//         if (!emails.isEmpty()) {
//             try {
//                 Messaging.SendEmailResult[] sendResults = Messaging.sendEmail(emails, false);
//                 List<Reviewer_Mapping__c> mappingsToUpdate = new List<Reviewer_Mapping__c>();
//                 Datetime sentTime = System.now();

//                 for (Integer index = 0; index < sendResults.size(); index++) {
//                     if (sendResults[index].isSuccess()) {
//                         mappingsToUpdate.add(new Reviewer_Mapping__c(
//                             Id = mappingIdsByEmail[index],
//                             Email_Sent_Time__c = sentTime
//                         ));
//                     } else {
//                         System.debug('Reviewer assignment email failed for mapping ' + mappingIdsByEmail[index]
//                             + ': ' + sendResults[index].getErrors());
//                     }
//                 }

//                 if (!mappingsToUpdate.isEmpty()) {
//                     update mappingsToUpdate;
//                 }
//             } catch (Exception e) {
//                 System.debug('Reviewer assignment email send failed: ' + e.getMessage());
//             }
//         }
//     }
// }