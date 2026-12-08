public with sharing class NotificationHandler {

    private static final String STATUS_REJECTED          = 'Rejected';
    private static final String NOTIFICATION_STATUS_SENT = 'Sent'; // assumption - adjust if needed
    private static final String NOTIFICATION_STATUS_UNREAD = 'Unread'; // assumption - adjust if needed

    /**
     * Single method - call from both Proposal__c and Yearly_Schemes__c after-insert triggers:
     *   NotificationHandler.createNotifications('Yearly_Schemes__c', Trigger.new);
     *   NotificationHandler.createNotifications('Proposal__c', Trigger.new);
     */
    public static void createNotifications(String objectApiName, List<SObject> newRecords) {

        System.debug('========== NotificationHandler START ==========');
        System.debug('Object API Name: ' + objectApiName);
        List<Contact> contacts = [SELECT Id FROM Contact];
        // NULL CHECK: inputs must be valid
        if (String.isBlank(objectApiName)) {
            System.debug('Object API Name is blank. Exiting.');
            return;
        }

        if (newRecords == null || newRecords.isEmpty()) {
            System.debug('No records found. Exiting.');
            return;
        }

        List<Notification__c> notificationsToInsert = new List<Notification__c>();
        // ------------------------------------------------------------------
        // Yearly_Schemes__c -> one "For All" notification per newly active scheme
        // ------------------------------------------------------------------
        if (objectApiName == 'Yearly_Schemes__c') {

            for (SObject rec : newRecords) {

                // NULL CHECK: skip null entries
                if (rec == null) {
                    continue;
                }

                Yearly_Schemes__c scheme = (Yearly_Schemes__c) rec;

                // Only proceed when Is_Active__c is explicitly true (also handles null safely)
                if (scheme.Is_Active__c != true) {
                    System.debug('Skipping Yearly_Schemes__c ' + scheme.Id + ' - Is_Active__c not true.');
                    continue;
                }

                // NULL CHECK: Scheme__c must have a value to build the message
                if (String.isBlank(scheme.Scheme__c)) {
                    System.debug('Skipping Yearly_Schemes__c ' + scheme.Id + ' - Scheme__c is blank.');
                    continue;
                }

                // notificationsToInsert.add(notif);
                for (Contact con : contacts) {
                    Notification__c notif = new Notification__c();
                    notif.Contact__c = con.Id;
                    notif.For_all__c = True;
                    notif.Title__c = 'New Yearly Scheme';
                    notif.Description__c = 'New Yearly Scheme (' + scheme.Scheme__c + ') is introduced.';
                    notif.Yearly_Schemes__c = scheme.Id;
                    notif.Expiry_Date__c = Date.today().addDays(50);

                    notificationsToInsert.add(notif);
                }
            }
            

        // ------------------------------------------------------------------
        // Proposal__c -> one notification per Contact linked via
        // Applicant_Proposal_Association__c, when the Proposal is Rejected
        // ------------------------------------------------------------------
        } else if (objectApiName == 'Proposal__c') {

            // Step 1: collect Ids of newly-rejected proposals
            Set<Id> rejectedProposalIds = new Set<Id>();

            for (SObject rec : newRecords) {

                // NULL CHECK: skip null entries
                if (rec == null) {
                    continue;
                }

                Proposal__c proposal = (Proposal__c) rec;

                if (proposal.Id == null) {
                    continue;
                }

                if (proposal.Proposal_Status__c == STATUS_REJECTED) {
                    rejectedProposalIds.add(proposal.Id);
                }
            }

            System.debug('Rejected Proposal Ids: ' + rejectedProposalIds);

            if (!rejectedProposalIds.isEmpty()) {

                // Step 2: re-query proposals for Project_Title__c (safe even though it's
                // after-insert, guards against the field not being on the trigger's record set)
                Map<Id, Proposal__c> proposalsWithTitle = new Map<Id, Proposal__c>([
                    SELECT Id, Project_Title__c
                    FROM Proposal__c
                    WHERE Id IN :rejectedProposalIds
                ]);

                // Step 3: find Applicant_Proposal_Association__c records tied to these proposals
                List<Applicant_Proposal_Association__c> associations = [
                    SELECT Id, Contact__c, Proposal__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c IN :rejectedProposalIds
                ];

                System.debug('Applicant Proposal Associations Found: ' + associations.size());

                for (Applicant_Proposal_Association__c apa : associations) {

                    // NULL CHECK: need both a Contact and a Proposal to build a valid notification
                    if (apa == null || apa.Contact__c == null || apa.Proposal__c == null) {
                        System.debug('Skipping invalid Applicant_Proposal_Association__c row: ' + apa);
                        continue;
                    }

                    Proposal__c relatedProposal = proposalsWithTitle.get(apa.Proposal__c);

                    // NULL CHECK: proposal must still be resolvable
                    if (relatedProposal == null) {
                        System.debug('No matching Proposal found for APA: ' + apa.Id);
                        continue;
                    }

                    String projectTitle = String.isBlank(relatedProposal.Project_Title__c)
                        ? ''
                        : relatedProposal.Project_Title__c;

                    Notification__c notif = new Notification__c();
                    notif.For_all__c = false;
                    notif.Contact__c = apa.Contact__c;
                    notif.Title__c = 'Decision on your application';
                    notif.Description__c = 'Your Proposal ' + projectTitle + ' is Rejected.';
                    notif.Expiry_Date__c = Date.today().addDays(10); 
                    notificationsToInsert.add(notif);
                }
            }
        } else if (objectApiName == 'Reviewer_Mapping__c') {

            Map<Id, List<Reviewer_Mapping__c>> reviewerMappingsByProposal = new Map<Id, List<Reviewer_Mapping__c>>();
            Map<Id, String> proposalNameByProposalId = new Map<Id, String>();

            for(Reviewer_Mapping__c rm : (List<Reviewer_Mapping__c>) newRecords){
                if(!reviewerMappingsByProposal.containsKey(rm.Proposal__c)){
                    reviewerMappingsByProposal.put(rm.Proposal__c, new List<Reviewer_Mapping__c>());
                    proposalNameByProposalId.put(rm.Proposal__c, rm.Proposal_Id__c);
                }
                reviewerMappingsByProposal.get(rm.Proposal__c).add(rm);
            }

            for(Id pId : reviewerMappingsByProposal.keySet()){
                List<Reviewer_Mapping__c> rms = reviewerMappingsByProposal.get(pId);
                // Process each reviewer mapping

                for(Reviewer_Mapping__c rm : rms){
                    Notification__c notif = new Notification__c();
                    notif.Reviewer__c = rm.Reviewer__c;
                    notif.Reviewer_Mapping__c = rm.Id;
                    notif.Title__c = 'New Proposal Assignment.';
                    notif.Description__c = 'New Proposal has been assigned to you for review : ' + proposalNameByProposalId.get(rm.Proposal__c)+'.';
                    notif.Expiry_Date__c = Date.today().addDays(50);
                    notificationsToInsert.add(notif);
                }
            }
        } else if (objectApiName == 'Proposal_Committee__c') {
        
            Set<Id> committeeMemberIds = new Set<Id>();
            for (SObject rec : newRecords) {
                if (rec == null) {
                    continue;
                }
                Proposal_Committee__c pc = (Proposal_Committee__c) rec;
                if (pc.Committee_Member__c != null) {
                    committeeMemberIds.add(pc.Committee_Member__c);
                }
            }
            Map<Id, Committee_Member__c> committeeMembersById =
                new Map<Id, Committee_Member__c>([
                    SELECT Id, Committee_Master__c
                    FROM Committee_Member__c
                    WHERE Id IN :committeeMemberIds
                ]);
            for (SObject rec : newRecords) {
                if (rec == null) {
                    continue;
                }
                Proposal_Committee__c pc = (Proposal_Committee__c) rec;
                if (pc.Committee_Member__c == null) {
                    System.debug(
                        'Proposal Committee Committee Member is null: ' + pc.Id
                    );
                    continue;
                }
                Committee_Member__c committeeMember =
                    committeeMembersById.get(pc.Committee_Member__c);
        
                if (committeeMember == null) {
                    System.debug(
                        'Committee Member not found: ' + pc.Committee_Member__c
                    );
                    continue;
                }
        
                if (committeeMember.Committee_Master__c == null) {
                    System.debug(
                        'Committee Master is null for Committee Member: ' +
                        pc.Committee_Member__c
                    );
                    continue;
                }
        
                Notification__c notif = new Notification__c();
        
                notif.Committee_Master__c = committeeMember.Committee_Master__c;
        
                notif.Title__c =
                    'You have been assigned to Proposal ' +
                    pc.Proposal_Id__c;
        
                notif.Description__c =
                     pc.Commitee_Member_Name__c +
                    ', have been tagged as a ' + pc.Type__c +
                    ' for proposal ' + pc.Proposal_Id__c +
                    ' = (' + pc.Scheme_Name__c +
                    ') Please review the proposal details.';
        
                notif.Expiry_Date__c = Date.today().addDays(50);
        
                notificationsToInsert.add(notif);
            }
        // ------------------------------------------------------------------
        // Proposal_Participant_Association__c -> notify the Applicant (via
        // Applicant_Proposal_Association__c on the same Proposal) when a
        // participant (Sponsor, Supervisor, etc.) submits their document
        // ------------------------------------------------------------------
        } else if (objectApiName == 'Proposal_Participant_Association__c') {

            Set<Id> ppaIds = new Set<Id>();
            for (SObject rec : newRecords) {
                if (rec == null) {
                    continue;
                }
                Proposal_Participant_Association__c ppa = (Proposal_Participant_Association__c) rec;
                if (ppa.Id != null) {
                    ppaIds.add(ppa.Id);
                }
            }

            if (!ppaIds.isEmpty()) {

                // Re-query for Roles__c / Participant__r.Name / Proposal__c - not
                // guaranteed to be on the trigger's record set.
                List<Proposal_Participant_Association__c> ppasWithDetails = [
                    SELECT Id, Proposal__c, Roles__c, Participant__c, Participant__r.Name
                    FROM Proposal_Participant_Association__c
                    WHERE Id IN :ppaIds
                ];

                Set<Id> proposalIds = new Set<Id>();
                for (Proposal_Participant_Association__c ppa : ppasWithDetails) {
                    if (ppa.Proposal__c != null) {
                        proposalIds.add(ppa.Proposal__c);
                    }
                }

                // One Applicant_Proposal_Association__c per Proposal - resolves the
                // Applicant's Contact, same lookup used above for Proposal Rejected.
                Map<Id, Applicant_Proposal_Association__c> apaByProposalId = new Map<Id, Applicant_Proposal_Association__c>();
                if (!proposalIds.isEmpty()) {
                    for (Applicant_Proposal_Association__c apa : [
                        SELECT Id, Contact__c, Proposal__c
                        FROM Applicant_Proposal_Association__c
                        WHERE Proposal__c IN :proposalIds
                    ]) {
                        apaByProposalId.put(apa.Proposal__c, apa);
                    }
                }

                for (Proposal_Participant_Association__c ppa : ppasWithDetails) {

                    if (ppa.Proposal__c == null) {
                        System.debug('Skipping PPA ' + ppa.Id + ' - no related Proposal.');
                        continue;
                    }

                    Applicant_Proposal_Association__c apa = apaByProposalId.get(ppa.Proposal__c);

                    // NULL CHECK: need the Applicant's Contact to notify them
                    if (apa == null || apa.Contact__c == null) {
                        System.debug('No Applicant Contact found for Proposal: ' + ppa.Proposal__c);
                        continue;
                    }

                    String roleLabel = String.isNotBlank(ppa.Roles__c) ? ppa.Roles__c : 'Participant';
                    String participantName = (ppa.Participant__r != null && String.isNotBlank(ppa.Participant__r.Name))
                        ? ppa.Participant__r.Name
                        : '';

                    Notification__c notif = new Notification__c();
                    notif.For_all__c = false;
                    notif.Contact__c = apa.Contact__c;
                    notif.Title__c = 'Document Submitted';
                    notif.Description__c = roleLabel + ' (' + participantName + ') has submitted the required document.';
                    notif.Expiry_Date__c = Date.today().addDays(10);

                    notificationsToInsert.add(notif);
                }
            }

        }

        else {
            System.debug('Unsupported Object API Name for notifications: ' + objectApiName);
            return;
        }

        System.debug('Total Notifications To Insert: ' + notificationsToInsert.size());

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
            System.debug('Notifications Inserted Successfully.');
        } 
        else {
            System.debug('No Notifications to insert.');
        }

        System.debug('========== NotificationHandler END ==========');
    }

    public static void createNotificationForSchemeSection(
        List<Scheme_Section__c> newSections,
        Map<Id, Scheme_Section__c> oldSectionsById
    ) {
        if (newSections == null || newSections.isEmpty()) {
            System.debug('No Scheme_Section__c records provided. Exiting.');
            return;
        }

        // Resolved via Scheme_Section__c.Applicant_Proposal_Association__c (not Proposal__c) -
        // this IS the reliably-populated lookup on real reopened sections; the earlier attempt
        // to resolve via Proposal__c was based on a biased sample and was wrong.
        List<Scheme_Section__c> reopenedSections = new List<Scheme_Section__c>();
        Set<Id> apaIds = new Set<Id>();
        for (Scheme_Section__c section : newSections) {
            if (section.Reopen_Status__c != 'Reopen') {
                continue;
            }

            Scheme_Section__c oldSection = oldSectionsById != null ? oldSectionsById.get(section.Id) : null;
            if (oldSection != null && oldSection.Reopen_Status__c == 'Reopen') {
                continue;
            }

            reopenedSections.add(section);
            if (section.Applicant_Proposal_Association__c != null) {
                apaIds.add(section.Applicant_Proposal_Association__c);
            }
        }

        System.debug('Reopened Scheme_Section APA Ids: ' + apaIds);

        if (reopenedSections.isEmpty()) {
            return;
        }

        // Contact__r.Email pulled explicitly here (not just Contact__c) so the email step below
        // can check the Applicant actually has an email address before attempting to send, same
        // as sendSubmissionConfirmation does elsewhere. Proposal__c comes along too, purely to
        // resolve the Proposal Id for the email content and as the record the template merges
        // {!Proposal__c.*} fields from.
        Map<Id, Applicant_Proposal_Association__c> apaById = new Map<Id, Applicant_Proposal_Association__c>();
        if (!apaIds.isEmpty()) {
            apaById = new Map<Id, Applicant_Proposal_Association__c>([
                SELECT Id, Contact__c, Contact__r.Email, Proposal__c
                FROM Applicant_Proposal_Association__c
                WHERE Id IN :apaIds
            ]);
        }

        List<Notification__c> notificationsToInsert = new List<Notification__c>();
        // Grouped by APA (one Applicant per Proposal) so a Grants Team Member reopening several
        // sections at once (the Re-Open Section modal allows selecting multiple) results in one
        // combined email, not one email per section.
        Map<Id, List<Scheme_Section__c>> reopenedSectionsByApa = new Map<Id, List<Scheme_Section__c>>();

        for (Scheme_Section__c section : reopenedSections) {
            if (section.Applicant_Proposal_Association__c == null) {
                continue;
            }

            Applicant_Proposal_Association__c apa = apaById.get(section.Applicant_Proposal_Association__c);
            if (apa == null || apa.Contact__c == null) {
                System.debug('No valid Contact found for APA: ' + section.Applicant_Proposal_Association__c);
                continue;
            }

            Notification__c notif = new Notification__c();
            notif.Contact__c = apa.Contact__c;
            notif.Title__c = 'Section Re-opened';
            notif.Description__c = 'Please fill the required changes.';
            notif.Expiry_Date__c = Date.today().addDays(10);
            notificationsToInsert.add(notif);

            if (!reopenedSectionsByApa.containsKey(section.Applicant_Proposal_Association__c)) {
                reopenedSectionsByApa.put(section.Applicant_Proposal_Association__c, new List<Scheme_Section__c>());
            }
            reopenedSectionsByApa.get(section.Applicant_Proposal_Association__c).add(section);
        }

        System.debug('Scheme_Section notifications to insert: ' + notificationsToInsert.size());

        if (!notificationsToInsert.isEmpty()) {
            insert notificationsToInsert;
            System.debug('Scheme_Section notifications inserted successfully.');
        }

        sendSectionReopenEmails(reopenedSectionsByApa, apaById);
    }

    private static final String SECTION_REOPEN_TEMPLATE_NAME = 'Section_Reopen_Email_Template';
    private static final String SECTION_DETAILS_PLACEHOLDER = '{{SECTION_DETAILS}}';

    // Sends one combined email per Applicant (grouped by APA, since one APA = one Applicant on
    // one Proposal), listing every section reopened in this same transaction, using the same
    // setTemplateId/setTargetObjectId/setWhatId native-merge mechanism as
    // ProposalTriggerHandler.sendSubmissionConfirmation - only difference is the dynamic section
    // list, which the template can't merge natively (it's a variable-length list of child
    // records, not a single record's fields), so it's rendered via
    // Messaging.renderStoredEmailTemplate and then substituted into a plain placeholder token.
    private static void sendSectionReopenEmails(
        Map<Id, List<Scheme_Section__c>> reopenedSectionsByApa,
        Map<Id, Applicant_Proposal_Association__c> apaById
    ) {
        if (reopenedSectionsByApa.isEmpty()) {
            return;
        }

        EmailTemplate template;
        try {
            template = [
                SELECT Id
                FROM EmailTemplate
                WHERE DeveloperName = :SECTION_REOPEN_TEMPLATE_NAME
                AND IsActive = true
                LIMIT 1
            ];
        } catch (QueryException e) {
            System.debug('Section Reopen email template not found: ' + e.getMessage());
            return;
        }

        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();

        for (Id apaId : reopenedSectionsByApa.keySet()) {
            Applicant_Proposal_Association__c apa = apaById.get(apaId);
            if (apa == null || apa.Contact__c == null || String.isBlank(apa.Contact__r.Email)) {
                System.debug('Skipping Section Reopen email - no Contact email for APA: ' + apaId);
                continue;
            }

            List<String> plainLines = new List<String>();
            List<String> htmlRows = new List<String>();
            for (Scheme_Section__c section : reopenedSectionsByApa.get(apaId)) {
                String sectionName = String.isNotBlank(section.Section_Name__c) ? section.Section_Name__c : section.Name;
                String reason = String.isNotBlank(section.Re_Opening_Reason__c) ? section.Re_Opening_Reason__c : '';
                plainLines.add('- ' + sectionName + ': ' + reason);
                htmlRows.add(
                    '<tr>' +
                    '<td style="padding:8px 12px;color:#666666;font-weight:bold;width:38%;border-bottom:1px solid #e5e5e5;">' +
                    sectionName + '</td>' +
                    '<td style="padding:8px 12px;color:#333333;border-bottom:1px solid #e5e5e5;">' + reason + '</td>' +
                    '</tr>'
                );
            }
            String plainSectionDetails = String.join(plainLines, '\n');
            String htmlSectionDetails = String.join(htmlRows, '');

            try {
                Messaging.SingleEmailMessage rendered = Messaging.renderStoredEmailTemplate(
                    template.Id,
                    apa.Contact__c,
                    apa.Proposal__c
                );

                Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
                email.setTargetObjectId(apa.Contact__c);
                email.setWhatId(apa.Proposal__c);
                email.setSaveAsActivity(false);
                email.setSubject(rendered.getSubject());

                String plainBody = rendered.getPlainTextBody() != null ? rendered.getPlainTextBody() : '';
                email.setPlainTextBody(plainBody.replace(SECTION_DETAILS_PLACEHOLDER, plainSectionDetails));

                if (String.isNotBlank(rendered.getHtmlBody())) {
                    email.setHtmlBody(rendered.getHtmlBody().replace(SECTION_DETAILS_PLACEHOLDER, htmlSectionDetails));
                }

                emails.add(email);
            } catch (Exception e) {
                System.debug('Error rendering Section Reopen email for APA ' + apaId + ': ' + e.getMessage());
            }
        }

        if (!emails.isEmpty()) {
            Messaging.sendEmail(emails, false);
        }
    }

    private static final String SECTION_RESUBMITTED_NOTIFICATION_TYPE = 'Section_Resubmitted_Alert';

    /*
     Reverse of createNotificationForSchemeSection above: fires when a reopened section is
     actually resubmitted - Reopen_Status__c going from 'Reopen' back to 'Closed' - and alerts
     the Grants Team on that proposal's Yearly Scheme via a real Salesforce (bell) notification,
     not the portal-facing Notification__c object used for the Applicant side (that object has
     no User audience - Grants_Team_Members__c are internal Users, not Contacts). Mirrors
     GrantsTeamResponseHandler.sendNotifications' own "Messaging.CustomNotification to every
     Grants_Team_Members__c.User__c on the scheme" pattern. Notification-only, no email, and any
     failure here is swallowed (logged) so it can never block the Scheme_Section__c update itself.
    */
    public static void notifyGrantsTeamOnSectionResubmission(
        List<Scheme_Section__c> newSections,
        Map<Id, Scheme_Section__c> oldSectionsById
    ) {
        if (newSections == null || newSections.isEmpty() || oldSectionsById == null) {
            return;
        }

        Set<Id> resubmittedApaIds = new Set<Id>();
        for (Scheme_Section__c section : newSections) {
            if (section.Reopen_Status__c != 'Closed' || section.Applicant_Proposal_Association__c == null) {
                continue;
            }
            Scheme_Section__c oldSection = oldSectionsById.get(section.Id);
            if (oldSection == null || oldSection.Reopen_Status__c != 'Reopen') {
                continue;
            }
            resubmittedApaIds.add(section.Applicant_Proposal_Association__c);
        }

        if (resubmittedApaIds.isEmpty()) {
            return;
        }

        // Same reliable path as createNotificationForSchemeSection: resolve the Proposal (and
        // its Yearly Scheme) via the APA, not Scheme_Section__c.Proposal__c directly.
        Map<Id, Applicant_Proposal_Association__c> apaById = new Map<Id, Applicant_Proposal_Association__c>([
            SELECT Id, Contact__r.Name, Proposal__c, Proposal__r.Proposal_Id__c, Proposal__r.Yearly_Scheme__c
            FROM Applicant_Proposal_Association__c
            WHERE Id IN :resubmittedApaIds
            AND Proposal__c != null
            AND Proposal__r.Yearly_Scheme__c != null
        ]);
        if (apaById.isEmpty()) {
            return;
        }

        Set<Id> schemeIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : apaById.values()) {
            schemeIds.add(apa.Proposal__r.Yearly_Scheme__c);
        }

        Map<Id, Set<String>> userIdsByScheme = new Map<Id, Set<String>>();
        for (Grants_Team_Members__c member : [
            SELECT User__c, Yearly_Scheme__c
            FROM Grants_Team_Members__c
            WHERE Yearly_Scheme__c IN :schemeIds
            AND User__c != null
        ]) {
            if (!userIdsByScheme.containsKey(member.Yearly_Scheme__c)) {
                userIdsByScheme.put(member.Yearly_Scheme__c, new Set<String>());
            }
            userIdsByScheme.get(member.Yearly_Scheme__c).add(member.User__c);
        }
        if (userIdsByScheme.isEmpty()) {
            return;
        }

        List<CustomNotificationType> notifTypes = [
            SELECT Id FROM CustomNotificationType WHERE DeveloperName = :SECTION_RESUBMITTED_NOTIFICATION_TYPE LIMIT 1
        ];
        if (notifTypes.isEmpty()) {
            System.debug('Section Resubmitted notification type not configured: ' + SECTION_RESUBMITTED_NOTIFICATION_TYPE);
            return;
        }
        Id notificationTypeId = notifTypes[0].Id;

        // One notification per Proposal (an Applicant can only resubmit their own sections, so
        // every APA here belongs to a different Proposal) - clicking it opens that Proposal.
        for (Applicant_Proposal_Association__c apa : apaById.values()) {
            Set<String> recipientIds = userIdsByScheme.get(apa.Proposal__r.Yearly_Scheme__c);
            if (recipientIds == null || recipientIds.isEmpty()) {
                continue;
            }
            try {
                Messaging.CustomNotification notification = new Messaging.CustomNotification();
                notification.setTitle('Section Resubmitted');
                notification.setBody(
                    (apa.Contact__r != null ? apa.Contact__r.Name : 'The Applicant') +
                    ' resubmitted a reopened section for proposal ' + apa.Proposal__r.Proposal_Id__c + '.'
                );
                notification.setNotificationTypeId(notificationTypeId);
                notification.setTargetId(apa.Proposal__c);
                notification.send(recipientIds);
            } catch (Exception e) {
                System.debug('Error sending Section Resubmitted notification for APA ' + apa.Id + ': ' + e.getMessage());
            }
        }
    }

    /*
     Fires when a Nominee's 'Applicant CV' section is completed - Data_Filled_Successfully__c
     going from false/null to true on a Scheme_Section__c whose Applicant_Proposal_Association__c
     has Type__c = 'Nominee'. Enqueues NOMINEE_CV_COMPLETED, which creates the Notification__c and
     sends the email to the Supervisor(s) on the tagged Proposal (see
     EmailNotificationQueueable.processNomineeCVCompleted). The recordIds are APA Ids.
    */
    public static void notifySupervisorOnNomineeCVCompletion(
        List<Scheme_Section__c> newSections,
        Map<Id, Scheme_Section__c> oldSectionsById
    ) {
        if (newSections == null || newSections.isEmpty() || oldSectionsById == null) {
            return;
        }

        Set<Id> candidateApaIds = new Set<Id>();
        for (Scheme_Section__c section : newSections) {
            if (section.Section_Name__c != 'Applicant CV'
                || section.Data_Filled_Successfully__c != true
                || section.Applicant_Proposal_Association__c == null) {
                continue;
            }
            Scheme_Section__c oldSection = oldSectionsById.get(section.Id);
            if (oldSection == null || oldSection.Data_Filled_Successfully__c == true) {
                continue;
            }
            candidateApaIds.add(section.Applicant_Proposal_Association__c);
        }

        if (candidateApaIds.isEmpty()) {
            return;
        }

        List<Applicant_Proposal_Association__c> nomineeApas = [
            SELECT Id
            FROM Applicant_Proposal_Association__c
            WHERE Id IN :candidateApaIds
            AND Type__c = 'Nominee'
            AND Proposal__c != null
        ];

        List<Id> nomineeApaIds = new List<Id>();
        for (Applicant_Proposal_Association__c apa : nomineeApas) {
            nomineeApaIds.add(apa.Id);
        }

        if (nomineeApaIds.isEmpty()) {
            return;
        }

        System.enqueueJob(new EmailNotificationQueueable('NOMINEE_CV_COMPLETED', nomineeApaIds));
    }

    private static final String AWARD_REJECTED_TEMPLATE_NAME = 'X34AwardRejected';

    /*
     Emails the Applicant when Proposal_Status__c actually changes TO 'Rejected' (any path that
     sets it - Prelim/Full eligibility auto-rejection, the Committee Evaluation "Reject" decision,
     a manual edit, ...), using the X34AwardRejected template. Gated on the old value so re-saving
     an already-Rejected proposal never re-sends it - unlike the "Proposal Rejected"
     Notification__c above, which has no such guard.
     Template placeholders are plain {Token} text, not native Salesforce merge fields, so the
     template's own Subject/HtmlValue/Body are fetched and substituted directly - the same
     manual-replace approach ReviewerController.sendCommitteeAssignmentEmails and
     sendSectionReopenEmails above use for their own custom placeholders.
     Sends one email per Applicant_Proposal_Association__c with a Contact email on the proposal,
     so a proposal with more than one associated Contact (e.g. a co-applicant) emails all of them.
    */
    public static void sendProposalRejectedEmail(List<Proposal__c> newProposals, Map<Id, Proposal__c> oldProposalMap) {
        if (newProposals == null || newProposals.isEmpty() || oldProposalMap == null) {
            return;
        }

        Set<Id> justRejectedProposalIds = new Set<Id>();
        for (Proposal__c proposal : newProposals) {
            Proposal__c oldProposal = oldProposalMap.get(proposal.Id);
            if (proposal.Proposal_Status__c == STATUS_REJECTED
                && oldProposal != null
                && oldProposal.Proposal_Status__c != STATUS_REJECTED) {
                justRejectedProposalIds.add(proposal.Id);
            }
        }
        if (justRejectedProposalIds.isEmpty()) {
            return;
        }

        Map<Id, Proposal__c> proposalsById = new Map<Id, Proposal__c>([
            SELECT Id, Proposal_Id__c, Yearly_Scheme__r.Name, Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id IN :justRejectedProposalIds
        ]);

        List<Applicant_Proposal_Association__c> associations = [
            SELECT Id, Contact__c, Contact__r.FirstName, Contact__r.LastName, Contact__r.Email, Proposal__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :justRejectedProposalIds
            AND Contact__c != null
            AND Contact__r.Email != null
        ];
        if (associations.isEmpty()) {
            return;
        }

        EmailTemplate template;
        try {
            template = [
                SELECT Id, Subject, HtmlValue, Body
                FROM EmailTemplate
                WHERE DeveloperName = :AWARD_REJECTED_TEMPLATE_NAME
                AND IsActive = true
                LIMIT 1
            ];
        } catch (QueryException e) {
            System.debug('Proposal Rejected email template not found: ' + e.getMessage());
            return;
        }

        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();

        for (Applicant_Proposal_Association__c apa : associations) {
            Proposal__c proposal = proposalsById.get(apa.Proposal__c);
            if (proposal == null) {
                continue;
            }

            String applicationId = String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : '';
            String schemeName = (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null
                    && String.isNotBlank(proposal.Yearly_Scheme__r.Scheme_Items__r.Name))
                ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name
                : (proposal.Yearly_Scheme__r != null ? proposal.Yearly_Scheme__r.Name : '');
            String firstName = String.isNotBlank(apa.Contact__r.FirstName) ? apa.Contact__r.FirstName : '';
            String lastName = String.isNotBlank(apa.Contact__r.LastName) ? apa.Contact__r.LastName : '';

            String subject = mergeAwardRejectedTokens(template.Subject, firstName, lastName, applicationId, schemeName);
            String htmlBody = mergeAwardRejectedTokens(template.HtmlValue, firstName, lastName, applicationId, schemeName);
            String textBody = mergeAwardRejectedTokens(template.Body, firstName, lastName, applicationId, schemeName);

            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setToAddresses(new List<String>{ apa.Contact__r.Email });
            email.setTargetObjectId(apa.Contact__c);
            email.setWhatId(apa.Proposal__c);
            email.setSaveAsActivity(false);
            if (String.isNotBlank(subject)) {
                email.setSubject(subject);
            }
            if (String.isNotBlank(htmlBody)) {
                email.setHtmlBody(htmlBody);
            }
            if (String.isNotBlank(textBody)) {
                email.setPlainTextBody(textBody);
            }
            emails.add(email);
        }

        if (!emails.isEmpty()) {
            try {
                Messaging.sendEmail(emails, false);
            } catch (Exception e) {
                System.debug('Error sending Proposal Rejected emails: ' + e.getMessage());
            }
        }
    }

    private static String mergeAwardRejectedTokens(String text, String firstName, String lastName, String applicationId, String schemeName) {
            if (String.isBlank(text)) {
                return text;
            }
            return text
                .replace('{Applicant_First_Name}', firstName)
                .replace('{Applicant_Last_Name}', lastName)
                .replace('{Application_ID}', applicationId)
                .replace('{Scheme_Name}', schemeName);
    }
    /*
     * Decides whether a Reviewer_Mapping__c needs a fresh Reviewer_Reminder_Tracker__c.
     *
     * Every status starts a tracker when Status__c is set (insert) or changes - except 'Assigned'.
     * The 'Assigned' reminder is the "invited but no response" reminder, so its clock must start
     * when the invitation is actually sent, which happens when the Grants Team approves the
     * reviewer (Grant_Member_Status__c = 'Approved', see
     * ReviewerMappingTriggerHandler.handleAfterUpdate). An Assigned mapping that is not approved
     * yet has not been invited, so it must not receive "you have not responded" reminders.
     */
    @TestVisible
    private static Boolean shouldStartReminderTracker(
        Reviewer_Mapping__c mapping,
        Reviewer_Mapping__c oldMapping,
        Boolean isInsert
    ) {
        if (mapping == null || String.isBlank(mapping.Status__c)) {
            return false;
        }
        if (mapping.Status__c == 'Assigned') {
            if (mapping.Grant_Member_Status__c != 'Approved') {
                return false;
            }
            return isInsert
                || oldMapping == null
                || oldMapping.Status__c != 'Assigned'
                || oldMapping.Grant_Member_Status__c != 'Approved';
        }
        if (isInsert) {
            return true;
        }
        return oldMapping != null && oldMapping.Status__c != mapping.Status__c;
    }

       public static void handleReminderTracker( List<Reviewer_Mapping__c> newRecords,Map<Id, Reviewer_Mapping__c> oldMap, Boolean isInsert) {
        System.debug('========== START handleReminderTracker ==========');
        System.debug('isInsert: ' + isInsert);
        System.debug('newRecords size: ' + (newRecords == null ? 0 : newRecords.size()));
    
        Set<String> statuses = new Set<String>();
        Set<Id> mappingIds = new Set<Id>();
    
        // ============================================================
        // 1. Identify records whose Status__c changed
        // ============================================================
        for (Reviewer_Mapping__c mapping : newRecords) {
    
            System.debug(
                'Processing Reviewer_Mapping__c: ' + mapping.Id +
                ' | Status: ' + mapping.Status__c
            );
    
            if (String.isBlank(mapping.Status__c)) {
                System.debug(
                    'Skipping mapping because Status__c is blank. Id: ' +
                    mapping.Id
                );
                continue;
            }
    
            Reviewer_Mapping__c oldMapping =
                (!isInsert && oldMap != null) ? oldMap.get(mapping.Id) : null;

            Boolean statusChanged = shouldStartReminderTracker(mapping, oldMapping, isInsert);

            System.debug(
                'Reminder tracker check for ' + mapping.Id +
                ' | Old Status: ' + (oldMapping == null ? null : oldMapping.Status__c) +
                ' | New Status: ' + mapping.Status__c +
                ' | Grant Member Status: ' + mapping.Grant_Member_Status__c +
                ' | Start tracker: ' + statusChanged
            );

            if (statusChanged) {
    
                statuses.add(mapping.Status__c);
                mappingIds.add(mapping.Id);
    
                System.debug(
                    'Mapping added for tracker processing. ' +
                    'Id: ' + mapping.Id +
                    ' | Status: ' + mapping.Status__c
                );
            }
        }
    
        System.debug('Statuses to process: ' + statuses);
        System.debug('Mapping IDs to process: ' + mappingIds);
    
        if (mappingIds.isEmpty()) {
            System.debug('No mappings require tracker processing.');
            System.debug('========== END handleReminderTracker ==========');
            return;
        }
    
        // ============================================================
        // 2. Get Reminder Metadata
        // ============================================================
        Map<String, Reminder__mdt> configByStatus =
            new Map<String, Reminder__mdt>();
    
        for (Reminder__mdt config : [
            SELECT
                DeveloperName,
                Active__c,
                EmailTemplate__c,
                FieldValue__c,
                ObjectName__c,
                FirstReminderGap__c,
                RegularReminderDaysGap__c,
                ReminderCount__c
            FROM Reminder__mdt
            WHERE Active__c = TRUE
            AND ObjectName__c = 'Reviewer_Mapping__c'
            AND FieldValue__c IN :statuses
        ]) {
    
            configByStatus.put(config.FieldValue__c, config);
    
            System.debug(
                'Reminder Metadata Found' +
                ' | DeveloperName: ' + config.DeveloperName +
                ' | FieldValue: ' + config.FieldValue__c +
                ' | FirstReminderGap: ' + config.FirstReminderGap__c +
                ' | RegularReminderGap: ' + config.RegularReminderDaysGap__c +
                ' | ReminderCount: ' + config.ReminderCount__c +
                ' | EmailTemplate: ' + config.EmailTemplate__c
            );
        }
    
        System.debug(
            'Total Reminder Metadata configurations found: ' +
            configByStatus.size()
        );
    
        // ============================================================
        // 3. Query Reviewer Mapping Details
        //
        // Full   -> Peer Deadline
        // Prelim -> Prelim Deadline
        // ============================================================
        Map<Id, Reviewer_Mapping__c> mappingDetails =
            new Map<Id, Reviewer_Mapping__c>([
                SELECT
                    Id,
                    Status__c,
                    Application_Stages__c,
                    Proposal__c,
                    Proposal__r.Yearly_Scheme__r.Peer_Deadline_Date__c,
                    Proposal__r.Yearly_Scheme__r.Prelim_Deadline_Date__c
                FROM Reviewer_Mapping__c
                WHERE Id IN :mappingIds
            ]);
    
        System.debug(
            'Reviewer Mapping detail records queried: ' +
            mappingDetails.size()
        );
    
        // ============================================================
        // 4. Deactivate Existing Active Trackers
        // ============================================================
        List<Reviewer_Reminder_Tracker__c> existingTrackers = [
            SELECT
                Id,
                Reviewer_Mapping__c,
                Active__c
            FROM Reviewer_Reminder_Tracker__c
            WHERE Reviewer_Mapping__c IN :mappingIds
            AND Active__c = TRUE
        ];
    
        System.debug(
            'Existing active trackers found: ' +
            existingTrackers.size()
        );
    
        for (Reviewer_Reminder_Tracker__c tracker : existingTrackers) {
    
            System.debug(
                'Deactivating existing tracker: ' +
                tracker.Id +
                ' | Mapping: ' +
                tracker.Reviewer_Mapping__c
            );
    
            tracker.Active__c = FALSE;
        }
    
        if (!existingTrackers.isEmpty()) {
            update existingTrackers;
    
            System.debug(
                'Existing active trackers deactivated successfully.'
            );
        }
    
        // ============================================================
        // 5. Create New Trackers
        // ============================================================
        List<Reviewer_Reminder_Tracker__c> trackersToInsert =
            new List<Reviewer_Reminder_Tracker__c>();
    
        for (Reviewer_Mapping__c mapping : newRecords) {
    
            if (!mappingIds.contains(mapping.Id)) {
                continue;
            }
    
            System.debug(
                '========== Creating Tracker =========='
            );
    
            System.debug(
                'Mapping Id: ' + mapping.Id +
                ' | Status: ' + mapping.Status__c
            );
    
            Reminder__mdt config =
                configByStatus.get(mapping.Status__c);
    
            if (config == null) {
    
                System.debug(
                    'No active Reminder__mdt configuration found for status: ' +
                    mapping.Status__c
                );
    
                continue;
            }
    
            Reviewer_Mapping__c mappingDetail =
                mappingDetails.get(mapping.Id);
    
            if (mappingDetail == null) {
    
                System.debug(
                    'No Reviewer_Mapping detail found for Id: ' +
                    mapping.Id
                );
    
                continue;
            }
    
            Date startDate = System.today();
            Date nextReminderDate;
    
            Reviewer_Reminder_Tracker__c tracker =
                new Reviewer_Reminder_Tracker__c();
    
            tracker.Reviewer_Mapping__c = mapping.Id;
            tracker.Reminder_Type__c = mapping.Status__c;
            tracker.Status_Value__c = mapping.Status__c;
            tracker.Configuration_Key__c = config.DeveloperName;
            tracker.Start_Date__c = startDate;
            tracker.Reminder_Count__c = 0;
            tracker.Active__c = TRUE;
            tracker.Completed__c = FALSE;
            tracker.Last_Send_Status__c = 'Not Sent';
    
            System.debug(
                'Tracker basic fields initialized.' +
                ' | Start Date: ' + startDate +
                ' | Reminder Type: ' + mapping.Status__c +
                ' | Configuration: ' + config.DeveloperName
            );
    
            // ========================================================
            // IN-PROGRESS
            // ========================================================
            /*if (mapping.Status__c == 'In-Progress') {
    
                System.debug(
                    'In-Progress status detected for Mapping: ' +
                    mapping.Id
                );
    
                Date deadlineDate;
    
                System.debug(
                    'Application Stage: ' +
                    mappingDetail.Application_Stages__c
                );
    
                // ----------------------------------------------------
                // FULL
                // Peer Deadline
                // ----------------------------------------------------
                if (mappingDetail.Application_Stages__c == 'Full') {
    
                    System.debug(
                        'Application Stage is FULL. ' +
                        'Using Peer_Deadline_Date__c.'
                    );
    
                    if (
                        mappingDetail.Proposal__r != null &&
                        mappingDetail.Proposal__r.Yearly_Scheme__r != null
                    ) {
                        deadlineDate =
                            mappingDetail.Proposal__r
                                .Yearly_Scheme__r
                                .Peer_Deadline_Date__c;
    
                        System.debug(
                            'Peer Deadline Date: ' +
                            deadlineDate
                        );
                    }
                    else {
                        System.debug(
                            'Proposal or Yearly Scheme is NULL for Full application.'
                        );
                    }
                }
    
                // ----------------------------------------------------
                // PRELIM
                // Prelim Deadline
                // ----------------------------------------------------
                else if (mappingDetail.Application_Stages__c == 'Prelims') {
    
                    System.debug(
                        'Application Stage is PRELIM. ' +
                        'Using Prelim_Deadline_Date__c.'
                    );
    
                    if (
                        mappingDetail.Proposal__r != null &&
                        mappingDetail.Proposal__r.Yearly_Scheme__r != null
                    ) {
                        deadlineDate =
                            mappingDetail.Proposal__r
                                .Yearly_Scheme__r
                                .Prelim_Deadline_Date__c;
    
                        System.debug(
                            'Prelim Deadline Date: ' +
                            deadlineDate
                        );
                    }
                    else {
                        System.debug(
                            'Proposal or Yearly Scheme is NULL for Prelim application.'
                        );
                    }
                }
                else {
    
                    System.debug(
                        'Unknown Application Stage: ' +
                        mappingDetail.Application_Stages__c
                    );
                }
    
                // ----------------------------------------------------
                // Deadline validation
                // ----------------------------------------------------
                if (deadlineDate == null) {
    
                    System.debug(
                        'Deadline date is NULL. ' +
                        'Tracker will NOT be created for Mapping: ' +
                        mapping.Id
                    );
    
                    continue;
                }
    
                tracker.Deadline_Date__c = deadlineDate;
    
                System.debug(
                    'Final Deadline Date assigned to Tracker: ' +
                    deadlineDate
                );
    
                // ----------------------------------------------------
                // First reminder
                //
                // Email #1 = Start Date / Today
                //
                // Next reminder =
                // Start Date + FirstReminderGap
                // ----------------------------------------------------
                Integer firstReminderGap = 5;
    
                if (config.FirstReminderGap__c != null) {
    
                    firstReminderGap =
                        Integer.valueOf(
                            String.valueOf(
                                config.FirstReminderGap__c
                            )
                        );
                }
                Date firstReminderDate =  deadlineDate.addDays(-firstReminderGap);
                Date secondReminderDate = deadlineDate.addDays(-2);
    
                nextReminderDate =
                    startDate.addDays(firstReminderGap);
    
                tracker.Next_Reminder_Date__c =
                    nextReminderDate;
    
                System.debug(
                    'First Reminder Gap: ' +
                    firstReminderGap
                );
    
                System.debug(
                    'Start Date: ' +
                    startDate +
                    ' | Next Reminder Date: ' +
                    nextReminderDate
                );
    
                // ----------------------------------------------------
                // Reminder phase
                // ----------------------------------------------------
                if (startDate < deadlineDate) {
    
                    tracker.Reminder_Phase__c =
                        'Pre Deadline';
    
                    System.debug(
                        'Reminder Phase: Pre Deadline'
                    );
                }
                else {
    
                    tracker.Reminder_Phase__c =
                        'Post Deadline';
    
                    System.debug(
                        'Reminder Phase: Post Deadline'
                    );
                }
            }*/
    			if (mapping.Status__c == 'In-Progress') {
                    
                        System.debug(
                            'In-Progress status detected for Mapping: ' +
                            mapping.Id
                        );
                    
                        Date deadlineDate;
                    
                        // ========================================================
                        // FULL -> Peer Deadline
                        // ========================================================
                        if (mappingDetail.Application_Stages__c == 'Full') {
                    
                            System.debug(
                                'Application Stage = Full. Using Peer Deadline.'
                            );
                    
                            if (
                                mappingDetail.Proposal__r != null &&
                                mappingDetail.Proposal__r.Yearly_Scheme__r != null
                            ) {
                                deadlineDate =
                                    mappingDetail.Proposal__r
                                        .Yearly_Scheme__r
                                        .Peer_Deadline_Date__c;
                            }
                        }
                    
                        // ========================================================
                        // PRELIM -> Prelim Deadline
                        // ========================================================
                        else if (mappingDetail.Application_Stages__c == 'Prelims') {
                    
                            System.debug(
                                'Application Stage = Prelim. Using Prelim Deadline.'
                            );
                    
                            if (
                                mappingDetail.Proposal__r != null &&
                                mappingDetail.Proposal__r.Yearly_Scheme__r != null
                            ) {
                                deadlineDate =
                                    mappingDetail.Proposal__r
                                        .Yearly_Scheme__r
                                        .Prelim_Deadline_Date__c;
                            }
                        }
                    
                        System.debug(
                            'Resolved Deadline Date: ' + deadlineDate
                        );
                    
                        if (deadlineDate == null) {
                    
                            System.debug(
                                'Deadline is NULL. Tracker will not be created.'
                            );
                    
                            continue;
                        }
                    
                        tracker.Deadline_Date__c = deadlineDate;
                    
                        // ========================================================
                        // FIRST REMINDER = 5 DAYS BEFORE DEADLINE
                        // ========================================================
                        Integer firstReminderGap = 5;
                    
                        if (config.FirstReminderGap__c != null) {
                            firstReminderGap =
                                Integer.valueOf(
                                    String.valueOf(config.FirstReminderGap__c)
                                );
                        }
                    
                        Date firstReminderDate =
                            deadlineDate.addDays(-firstReminderGap);
                    
                        // ========================================================
                        // SECOND REMINDER = 2 DAYS BEFORE DEADLINE
                        // ========================================================
                        Date secondReminderDate =
                            deadlineDate.addDays(-2);
                    
                        // ========================================================
                        // DETERMINE FIRST NEXT REMINDER
                        // ========================================================
                    
                        if (System.today() <= firstReminderDate) {
                    
                            // Example:
                            // Today = 07-Oct
                            // Deadline = 12-Oct
                            // First Reminder = 07-Oct
                    
                            nextReminderDate = firstReminderDate;
                    
                            tracker.Reminder_Phase__c = 'Pre Deadline';
                    
                            System.debug(
                                'Next Reminder = First Reminder Date: ' +
                                nextReminderDate
                            );
                        }
                        else if (System.today() <= secondReminderDate) {
                    
                            // Example:
                            // Today = 08-Oct
                            // First reminder already passed
                            // Next = 10-Oct
                    
                            nextReminderDate = secondReminderDate;
                    
                            tracker.Reminder_Phase__c = 'Pre Deadline';
                    
                            System.debug(
                                'Next Reminder = Second Reminder Date: ' +
                                nextReminderDate
                            );
                        }
                        else if (System.today() < deadlineDate) {
                    
                            // Example:
                            // Today = 11-Oct
                            // Next = Deadline day 12-Oct
                    
                            nextReminderDate = deadlineDate;
                    
                            tracker.Reminder_Phase__c = 'Pre Deadline';
                    
                            System.debug(
                                'Next Reminder = Deadline Date: ' +
                                deadlineDate
                            );
                        }
                        else {
                    
                            // Deadline has already passed.
                            // Send immediately and then continue every 2 days.
                    
                            nextReminderDate = System.today();
                    
                            tracker.Reminder_Phase__c = 'Post Deadline';
                    
                            System.debug(
                                'Deadline already passed. ' +
                                'Next Reminder = Today: ' +
                                nextReminderDate
                            );
                        }
                    
                        tracker.Next_Reminder_Date__c =
                            nextReminderDate;
                    
                        System.debug(
                            'FINAL In-Progress Tracker Schedule' +
                            ' | Start Date: ' + startDate +
                            ' | Deadline: ' + deadlineDate +
                            ' | First Reminder: ' + firstReminderDate +
                            ' | Second Reminder: ' + secondReminderDate +
                            ' | Next Reminder: ' + nextReminderDate +
                            ' | Phase: ' + tracker.Reminder_Phase__c
                        );
                    }
            // ========================================================
            // OTHER STATUS
            // Assigned / Tentative etc.
            // ========================================================
            else {
    
                System.debug(
                    'Non In-Progress status: ' +
                    mapping.Status__c
                );
    
                Integer firstReminderGap = 0;
    
                if (config.FirstReminderGap__c != null) {
    
                    firstReminderGap =
                        Integer.valueOf(
                            String.valueOf(
                                config.FirstReminderGap__c
                            )
                        );
                }
    
                nextReminderDate =
                    startDate.addDays(firstReminderGap);
    
                tracker.Next_Reminder_Date__c =
                    nextReminderDate;
    
                System.debug(
                    'First Reminder Gap: ' +
                    firstReminderGap +
                    ' | Next Reminder Date: ' +
                    nextReminderDate
                );
            }
    
            trackersToInsert.add(tracker);
    
            System.debug(
                'Tracker added to insert list.' +
                ' | Mapping: ' + mapping.Id +
                ' | Reminder Type: ' + tracker.Reminder_Type__c +
                ' | Start Date: ' + tracker.Start_Date__c +
                ' | Deadline: ' + tracker.Deadline_Date__c +
                ' | Next Reminder: ' + tracker.Next_Reminder_Date__c +
                ' | Phase: ' + tracker.Reminder_Phase__c
            );
        }
    
        // ============================================================
        // 6. Insert Trackers
        // ============================================================
        if (!trackersToInsert.isEmpty()) {
    
            System.debug(
                'Inserting ' +
                trackersToInsert.size() +
                ' reminder tracker(s).'
            );
    
            insert trackersToInsert;
    
            System.debug(
                'Reminder trackers inserted successfully.'
            );
    
            for (Reviewer_Reminder_Tracker__c tracker :
                 trackersToInsert) {
    
                System.debug(
                    'Created Tracker' +
                    ' | Id: ' + tracker.Id +
                    ' | Mapping: ' + tracker.Reviewer_Mapping__c +
                    ' | Status: ' + tracker.Reminder_Type__c +
                    ' | Start Date: ' + tracker.Start_Date__c +
                    ' | Deadline: ' + tracker.Deadline_Date__c +
                    ' | Next Reminder: ' + tracker.Next_Reminder_Date__c +
                    ' | Phase: ' + tracker.Reminder_Phase__c
                );
            }
        }
        else {
    
            System.debug(
                'No reminder trackers to insert.'
            );
        }
    
        System.debug('========== END handleReminderTracker ==========');
    }
     
}