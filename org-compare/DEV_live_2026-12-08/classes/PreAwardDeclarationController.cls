/**
 * Read-only backing for the "Pre-Award Declaration" popup (Post-Interview tab, myEligibilityChecks) -
 * mirrors what the applicant sees on the React portal's Pre-Award Formalities page
 * (preAwardFormalitiesAndDeclarationAPI.cls is that page's own read endpoint; this is a separate,
 * internal, @AuraEnabled read for the Grants Team's view - no writes, no file upload here).
 *
 * The Pre-Award page is per-applicant for most sections (PhD viva, mentor, personal support), so
 * this resolves one "primary" Applicant_Proposal_Association__c for the proposal - the Team Lead
 * PI if one exists, else the first Applicant-type APA by CreatedDate - the same rule
 * InterviewDocumentsV2Controller.getInterviewDocuments uses for its lead column.
 */
public with sharing class PreAwardDeclarationController {

    @AuraEnabled(cacheable=true)
    public static ResponseWrapper getPreAwardDetails(Id proposalId) {
        ResponseWrapper response = new ResponseWrapper();
        if (proposalId == null) {
            throw new AuraHandledException('proposalId is required.');
        }

        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Id__c, Project_Title__c, Proposal_Status__c, Application_Stages__c,
                   Yearly_Scheme__c, Yearly_Scheme__r.Scheme_Items__r.Name, Proposed_Start_Date__c,
                   Do_you_agree_with_Proposed_Start_Date__c, Requested_Start_Date__c,
                   Reason_for_Proposed_Date_Change_Remarks__c, Proposed_Start_Date_Confirmed__c,
                   Total_Transfer_Request_Amount__c, Total_Transfer_Approved_Amount__c,
                   Reason_for_Approved_Amount__c, Total_Transfer_Budget_Decision__c,
                   Revised_Budget_Accepted__c,
                   Clarification_for_Request_Discusssion__c,
                   Includes_Human_Participants_Stem_Cells__c, No_Work_on_animals_or_animal_tissue__c,
                   Complete_and_accurate__c, Pre_Award_Formality_Declaration_Captured__c,
                   Pre_Award_Docs_Verification_Status__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            throw new AuraHandledException('Proposal not found.');
        }
        Proposal__c proposal = proposals[0];

        response.proposalId = proposal.Id;
        response.applicationId = proposal.Proposal_Id__c;
        response.projectTitle = proposal.Project_Title__c;
        response.proposalStatus = proposal.Proposal_Status__c;
        response.applicationStage = proposal.Application_Stages__c;
        response.schemeName = proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null
            ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name
            : null;
        response.proposedStartDate = proposal.Proposed_Start_Date__c;
        response.doYouAgreeWithProposedStartDate = proposal.Do_you_agree_with_Proposed_Start_Date__c;
        response.requestedStartDate = proposal.Requested_Start_Date__c;
        response.reasonForProposedDateChangeRemarks = proposal.Reason_for_Proposed_Date_Change_Remarks__c;
        response.proposedStartDateConfirmed = proposal.Proposed_Start_Date_Confirmed__c;
        response.includesHumanParticipantsStemCells = proposal.Includes_Human_Participants_Stem_Cells__c;
        response.noWorkOnAnimalsOrAnimalTissue = proposal.No_Work_on_animals_or_animal_tissue__c;
        response.completeAndAccurate = proposal.Complete_and_accurate__c;
        response.preAwardFormalityDeclarationCaptured = proposal.Pre_Award_Formality_Declaration_Captured__c;
        response.preAwardDocsVerificationStatus = proposal.Pre_Award_Docs_Verification_Status__c;

        if (proposal.Yearly_Scheme__c != null) {
            List<Yearly_Schemes__c> schemes = [
                SELECT Id, Scheme_Start_Date__c, Scheme_End_Date__c
                FROM Yearly_Schemes__c
                WHERE Id = :proposal.Yearly_Scheme__c
                LIMIT 1
            ];
            if (!schemes.isEmpty()) {
                response.schemeStartDate = schemes[0].Scheme_Start_Date__c;
                response.schemeEndDate = schemes[0].Scheme_End_Date__c;
            }
        }

        Applicant_Proposal_Association__c primaryApa = getPrimaryApa(proposal.Id);
        if (primaryApa != null) {
            response.apaId = primaryApa.Id;
            response.currentPhdStatus = primaryApa.Current_PhD_Status__c;
            response.vivaCompletionDate = primaryApa.Viva_Completion_Date__c;
            response.universityInstitution = primaryApa.University_Institution__c;
            response.remarks = primaryApa.Remarks__c;
            response.phdVivaCompletionConfirmed = primaryApa.PhD_Viva_Completion_Confirmed__c;
            response.expectedCompletionVivaDate = primaryApa.Expected_Completion_Viva_Date__c;
            response.agreeToComplyWithTimeCommitment = primaryApa.Agree_to_Comply_with_Time_Commitment__c;
            response.timeCommitmentConfirmed = primaryApa.Time_Commitment_Confirmed__c;
            response.timeCommitmentDeclarationDate = primaryApa.Time_Commitment_Declaration_Date__c;

            PersonalSupportCostWrapper personalSupportCost = new PersonalSupportCostWrapper();
            personalSupportCost.anyChangeInPersonalSalary = primaryApa.Any_change_in_your_personal_salary__c;
            personalSupportCost.currentEmployerInstitution = primaryApa.Current_Employer_Instituition__c;
            personalSupportCost.currentSalarySupport = primaryApa.Current_Salary_Support__c;
            personalSupportCost.supportSource = primaryApa.Support_Source__c;
            personalSupportCost.amountPercentageSupported = primaryApa.Amount_Percentage_Supported__c;
            personalSupportCost.effectiveDate = primaryApa.Effective_Date__c;
            personalSupportCost.supportDocumentLink = primaryApa.Support_Document_Link__c;
            personalSupportCost.supportDocumentUploaded = primaryApa.Support_Document_Uploaded__c;
            personalSupportCost.explanation = primaryApa.Explanation__c;
            response.personalSupportCost = personalSupportCost;

            response.confirmCurrentStatus = primaryApa.I_confirm_current_status__c;
            response.otherFellowshipsGrants = getOtherFellowshipsGrants(primaryApa.Id);
        }

        response.mentors = getMentors(proposal.Id);
        response.revisedBudget = getRevisedBudget(proposal);
        response.humanEthics = getHumanEthics(proposal.Id);
        response.animalEthics = getAnimalEthics(proposal.Id);

        return response;
    }

    // Grants Team marks the applicant's pre-award documents as verified from the popup's "Verified" button.
    @AuraEnabled
    public static void markDocsVerified(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('proposalId is required.');
        }
        update new Proposal__c(Id = proposalId, Pre_Award_Docs_Verification_Status__c = 'Verified');
    }

    // Grants Team sends the pre-award documents back to the applicant from the popup's "Return" button.
    @AuraEnabled
    public static void markDocsReturned(Id proposalId, String comment) {
        if (proposalId == null) {
            throw new AuraHandledException('proposalId is required.');
        }
        String newComment = String.isBlank(comment) ? null : comment.trim();
        Proposal__c proposal = new Proposal__c(Id = proposalId, Pre_Award_Docs_Verification_Status__c = 'Return');
        if (newComment != null) {
            // keep the earlier comment(s) and add the new one after a comma
            String previous = getReturnComment(proposalId);
            String combined = String.isBlank(previous) ? newComment : previous + ', ' + newComment;
            if (combined.length() > 255) {
                throw new AuraHandledException('The comment is too long: all return comments together can be at most 255 characters ('
                    + combined.length() + ' entered).');
            }
            proposal.Pre_Award_Declaration_Return_Comment__c = combined;
        }
        update proposal;
        notifyApplicantsOfReturn(proposalId, newComment);
    }

    // Tells the applicant(s) their Pre-Award Declaration came back: a portal notification plus an email, both with the latest
    // comment (the one just entered, not the earlier ones). Fellowships notify the coordinator APA; Collaborative Grants every APA.
    private static void notifyApplicantsOfReturn(Id proposalId, String latestComment) {
        Proposal__c proposal = [SELECT Id, Proposal_Id__c FROM Proposal__c WHERE Id = :proposalId];
        String applicationId = String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : '';

        List<Notification__c> notifications = new List<Notification__c>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Contact__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND (Is_Coordinator__c = true OR Proposal__r.RecordType.DeveloperName IN :CollaborativeApplicationsController.COLLABORATIVE_GRANTS_RECORD_TYPES)
            AND Contact__c != null
        ]) {
            Notification__c notif = new Notification__c();
            notif.For_all__c = false;
            notif.Contact__c = apa.Contact__c;
            notif.Title__c = 'Pre-Award Declaration Returned';
            notif.Description__c = 'Your Pre-Award Declaration documents for proposal ' + applicationId
                + ' have been returned by the Grants Team.'
                + (String.isNotBlank(latestComment) ? ' Comment: ' + latestComment : '')
                + ' Please recheck and submit again.';
            notif.Expiry_Date__c = Date.today().addDays(10);
            notifications.add(notif);
        }
        if (!notifications.isEmpty()) {
            insert notifications;
        }

        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c) ? reactSiteLink.URL_Value__c.trim() : '';
        while (baseUrl.endsWith('/')) {
            baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
        }
        System.enqueueJob(new EmailNotificationQueueable(
            'PRE_AWARD_DOCS_RETURNED',
            new List<Id>{ proposalId },
            new Map<Id, String>{ proposalId => baseUrl + '/login' },
            'Proposal_Pre_Award_Docs_Returned',
            new Map<Id, String>{ proposalId => String.isBlank(latestComment) ? '' : latestComment }
        ));
    }

    // Comment(s) already given on earlier returns of this proposal (shown in the Return pop-up).
    @AuraEnabled
    public static String getReturnComment(Id proposalId) {
        List<Proposal__c> rows = [SELECT Pre_Award_Declaration_Return_Comment__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1];
        return rows.isEmpty() ? null : rows[0].Pre_Award_Declaration_Return_Comment__c;
    }

    /*
     * Coordinator takes priority - Is_Coordinator__c marks the APA that actually holds the
     * post-interview pre-award answers (PhD viva, time commitment, personal support) for a
     * collaborative/team proposal. Team Lead PI is the fallback for proposals with no
     * coordinator flagged, and the first Applicant-type APA by CreatedDate after that.
     */
    private static Applicant_Proposal_Association__c getPrimaryApa(Id proposalId) {
        Applicant_Proposal_Association__c coordinator;
        Applicant_Proposal_Association__c lead;
        Applicant_Proposal_Association__c first;
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, PI_Role__c, Is_Coordinator__c, Current_PhD_Status__c, Viva_Completion_Date__c,
                   University_Institution__c, Remarks__c, PhD_Viva_Completion_Confirmed__c,
                   Expected_Completion_Viva_Date__c, Agree_to_Comply_with_Time_Commitment__c,
                   Time_Commitment_Confirmed__c, Time_Commitment_Declaration_Date__c,
                   Any_change_in_your_personal_salary__c, Current_Employer_Instituition__c,
                   Current_Salary_Support__c, Support_Source__c, Amount_Percentage_Supported__c,
                   Effective_Date__c, Support_Document_Link__c, Support_Document_Uploaded__c,
                   Explanation__c, I_confirm_current_status__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Type__c != 'Nominee'
            ORDER BY CreatedDate ASC
        ]) {
            if (first == null) {
                first = apa;
            }
            if (apa.Is_Coordinator__c == true && coordinator == null) {
                coordinator = apa;
            }
            if (apa.PI_Role__c == 'Team Lead PI' && lead == null) {
                lead = apa;
            }
        }
        if (coordinator != null) {
            return coordinator;
        }
        return lead != null ? lead : first;
    }

    /*
     * Mirrors reactproject's fundingRowsFrom() - the React page merges BOTH Other_Grants__c
     * buckets into one list for this section: 'Other Grants' (newly applied-for funding, added
     * by the applicant) and 'Previous DBT Grants' (funding declared back on the original
     * application, Step 5's "current status" update). Querying only 'Previous DBT Grants', as
     * this method used to, silently dropped every 'Other Grants' row.
     */
    private static List<OtherFellowshipGrantWrapper> getOtherFellowshipsGrants(Id apaId) {
        List<OtherFellowshipGrantWrapper> rows = new List<OtherFellowshipGrantWrapper>();
        for (Other_Grants__c otherGrant : [
            SELECT Id, Grants_Type__c, Ongoing_Project_Title__c, Name_of_Ongoing_funding_agency_Scheme__c,
                   Type_of_funding__c, Status__c, Current_Status__c, Overlap_with_current_IA_application__c,
                   Expected_date_of_decision__c, Previous_Scheme__c, Previous_Application_Reference_Number__c,
                   Previous_Application_Project_Title__c, Decision_on_previous_application__c,
                   Changes_In_Grants_Funding_Applications__c, I_confirm_no_changes_since_my_IA_Appl__c,
                   Other_Fellowship_Grants_Declared_On__c, Select_the_option_that_applies__c,
                   Application_Date__c, Award_Amount__c, Remarks__c
            FROM Other_Grants__c
            WHERE Applicant_Proposal_Association__c = :apaId
            AND Grants_Type__c IN ('Other Grants', 'Previous DBT Grants')
            ORDER BY CreatedDate ASC
        ]) {
            OtherFellowshipGrantWrapper w = new OtherFellowshipGrantWrapper();
            w.id = otherGrant.Id;
            w.grantsType = otherGrant.Grants_Type__c;
            w.fundingFellowshipName = otherGrant.Ongoing_Project_Title__c;
            w.funder = otherGrant.Name_of_Ongoing_funding_agency_Scheme__c;
            w.typeOfFunding = otherGrant.Type_of_funding__c;
            w.statusAtApplication = otherGrant.Status__c;
            w.currentStatus = otherGrant.Current_Status__c;
            w.overlapWithCurrentIAApplication = otherGrant.Overlap_with_current_IA_application__c;
            w.expectedDateOfDecision = otherGrant.Expected_date_of_decision__c;
            w.previousScheme = otherGrant.Previous_Scheme__c;
            w.previousApplicationReferenceNumber = otherGrant.Previous_Application_Reference_Number__c;
            w.previousApplicationProjectTitle = otherGrant.Previous_Application_Project_Title__c;
            w.decisionOnPreviousApplication = otherGrant.Decision_on_previous_application__c;
            w.changesInGrantsFundingApplications = otherGrant.Changes_In_Grants_Funding_Applications__c;
            w.confirmNoChangesSinceMyIAAppl = otherGrant.I_confirm_no_changes_since_my_IA_Appl__c;
            w.declaredOn = otherGrant.Other_Fellowship_Grants_Declared_On__c;
            w.selectedOptionThatApplies = otherGrant.Select_the_option_that_applies__c;
            w.applicationDate = otherGrant.Application_Date__c;
            w.awardAmount = otherGrant.Award_Amount__c;
            w.remarks = otherGrant.Remarks__c;
            rows.add(w);
        }
        return rows;
    }

    private static List<MentorWrapper> getMentors(Id proposalId) {
        List<MentorWrapper> mentors = new List<MentorWrapper>();
        for (Additional_Partcipant__c mentor : [
            SELECT Id, Title__c, First_Name__c, Last_Name__c, Organisation__c, Email__c,
                   Mentor_agreed_continue_support_fellow__c, Revised_Mentor_Letter_Confirmed__c, Letter_Date__c,
                   (SELECT Id, Document_Link__c FROM User_Documents__r WHERE User_Document_Name__c = 'Revised Mentor Letter')
            FROM Additional_Partcipant__c
            WHERE Proposal__c = :proposalId
            AND Roles__c = 'Mentor'
        ]) {
            MentorWrapper w = new MentorWrapper();
            w.id = mentor.Id;
            w.name = buildName(mentor.Title__c, mentor.First_Name__c, mentor.Last_Name__c);
            w.organisation = mentor.Organisation__c;
            w.email = mentor.Email__c;
            w.mentorAgreedContinueSupportFellow = mentor.Mentor_agreed_continue_support_fellow__c;
            w.revisedMentorLetterConfirmed = mentor.Revised_Mentor_Letter_Confirmed__c;
            w.letterDate = mentor.Letter_Date__c;
            if (!mentor.User_Documents__r.isEmpty()) {
                w.letterDocumentLink = mentor.User_Documents__r[0].Document_Link__c;
            }
            mentors.add(w);
        }
        return mentors;
    }

    private static RevisedBudgetWrapper getRevisedBudget(Proposal__c proposal) {
        RevisedBudgetWrapper revisedBudget = new RevisedBudgetWrapper();
        revisedBudget.totalRequestAmount = proposal.Total_Transfer_Request_Amount__c;
        revisedBudget.totalApprovedAmount = proposal.Total_Transfer_Approved_Amount__c;
        revisedBudget.reasonForApprovedAmount = proposal.Reason_for_Approved_Amount__c;
        revisedBudget.totalTransferBudgetDecision = proposal.Total_Transfer_Budget_Decision__c;
        revisedBudget.revisedBudgetAccepted = proposal.Revised_Budget_Accepted__c;
        revisedBudget.clarificationForRequestDiscussion = proposal.Clarification_for_Request_Discusssion__c;
        revisedBudget.expenseDetails = new List<ExpenseDetailWrapper>();
        for (Expense_Detail__c expense : [
            SELECT Id, Name, Budget_Head__c, Requested_Amount__c, Approved_Amount__c, Reason__c
            FROM Expense_Detail__c
            WHERE Proposal__c = :proposal.Id
            AND Type__c = 'Transferable'
            ORDER BY Name ASC
        ]) {
            ExpenseDetailWrapper w = new ExpenseDetailWrapper();
            w.id = expense.Id;
            w.budgetHead = expense.Budget_Head__c;
            w.requestedAmount = expense.Requested_Amount__c;
            w.approvedAmount = expense.Approved_Amount__c;
            w.difference = (expense.Approved_Amount__c == null ? 0 : expense.Approved_Amount__c)
                - (expense.Requested_Amount__c == null ? 0 : expense.Requested_Amount__c);
            w.reason = expense.Reason__c;
            revisedBudget.expenseDetails.add(w);
        }
        return revisedBudget;
    }

    private static EthicsWrapper getHumanEthics(Id proposalId) {
        List<Human__c> records = [
            SELECT Id, Current_Ethics_Approval_Status__c, Ethics_Committee_Name__c, Approval_Reference__c,
                   Approval_Date__c, Valid_Until__c, Ethics_Approval_Certificate__c
            FROM Human__c
            WHERE Proposal__c = :proposalId
            LIMIT 1
        ];
        if (records.isEmpty()) {
            return null;
        }
        Human__c record = records[0];
        EthicsWrapper w = new EthicsWrapper();
        w.id = record.Id;
        w.status = record.Current_Ethics_Approval_Status__c;
        w.committeeName = record.Ethics_Committee_Name__c;
        w.approvalReference = record.Approval_Reference__c;
        w.approvalDate = record.Approval_Date__c;
        w.validUntil = record.Valid_Until__c;
        w.certificateLink = record.Ethics_Approval_Certificate__c;
        return w;
    }

    private static EthicsWrapper getAnimalEthics(Id proposalId) {
        List<Animals__c> records = [
            SELECT Id, Current_Ethics_Approval_Status__c, IAEC_Committee_Name__c, Approval_Reference__c,
                   Approval_Date__c, Valid_Until__c, IAEC_Approval_Certificate__c
            FROM Animals__c
            WHERE Proposal__c = :proposalId
            LIMIT 1
        ];
        if (records.isEmpty()) {
            return null;
        }
        Animals__c record = records[0];
        EthicsWrapper w = new EthicsWrapper();
        w.id = record.Id;
        w.status = record.Current_Ethics_Approval_Status__c;
        w.committeeName = record.IAEC_Committee_Name__c;
        w.approvalReference = record.Approval_Reference__c;
        w.approvalDate = record.Approval_Date__c;
        w.validUntil = record.Valid_Until__c;
        w.certificateLink = record.IAEC_Approval_Certificate__c;
        return w;
    }

    private static String buildName(String title, String firstName, String lastName) {
        List<String> parts = new List<String>();
        if (String.isNotBlank(title)) {
            parts.add(title);
        }
        if (String.isNotBlank(firstName)) {
            parts.add(firstName);
        }
        if (String.isNotBlank(lastName)) {
            parts.add(lastName);
        }
        return String.join(parts, ' ');
    }

    public class ResponseWrapper {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String applicationId;
        @AuraEnabled public String projectTitle;
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public String applicationStage;
        @AuraEnabled public String schemeName;
        @AuraEnabled public Datetime schemeStartDate;
        @AuraEnabled public Datetime schemeEndDate;
        @AuraEnabled public Id apaId;

        // Section 1 - Start Date (Proposal__c)
        @AuraEnabled public Date proposedStartDate;
        @AuraEnabled public String doYouAgreeWithProposedStartDate;
        @AuraEnabled public Date requestedStartDate;
        @AuraEnabled public String reasonForProposedDateChangeRemarks;
        @AuraEnabled public Boolean proposedStartDateConfirmed;

        // Section 2 - PhD Viva (Applicant_Proposal_Association__c)
        @AuraEnabled public String currentPhdStatus;
        @AuraEnabled public Date vivaCompletionDate;
        @AuraEnabled public String universityInstitution;
        @AuraEnabled public String remarks;
        @AuraEnabled public Boolean phdVivaCompletionConfirmed;
        @AuraEnabled public Date expectedCompletionVivaDate;

        // Section 3 - Time Commitment (Applicant_Proposal_Association__c)
        @AuraEnabled public Boolean agreeToComplyWithTimeCommitment;
        @AuraEnabled public Boolean timeCommitmentConfirmed;
        @AuraEnabled public Date timeCommitmentDeclarationDate;

        // Section 4 - Mentor Letter (Additional_Partcipant__c where Roles__c = 'Mentor')
        @AuraEnabled public List<MentorWrapper> mentors;

        // Section 5 - Other Fellowships & Grants (Other_Grants__c, Grants_Type__c = 'Previous DBT Grants')
        @AuraEnabled public List<OtherFellowshipGrantWrapper> otherFellowshipsGrants;
        // "I confirm" (funding changed) checkbox: Applicant_Proposal_Association__c.I_confirm_current_status__c
        @AuraEnabled public Boolean confirmCurrentStatus;

        // Section 6 - Personal Support (Applicant_Proposal_Association__c)
        @AuraEnabled public PersonalSupportCostWrapper personalSupportCost;

        // Section 7 - Revised Budget (Proposal__c totals + Expense_Detail__c rows)
        @AuraEnabled public RevisedBudgetWrapper revisedBudget;

        // Section 8 - Ethics (Human__c / Animals__c), gated by these two Proposal__c flags
        @AuraEnabled public String includesHumanParticipantsStemCells;
        @AuraEnabled public String noWorkOnAnimalsOrAnimalTissue;
        @AuraEnabled public EthicsWrapper humanEthics;
        @AuraEnabled public EthicsWrapper animalEthics;

        // Section 9 - Declaration (Proposal__c)
        @AuraEnabled public Boolean completeAndAccurate;
        @AuraEnabled public Date preAwardFormalityDeclarationCaptured;

        // Pre-Award docs verification (Grants Team "Verified" button)
        @AuraEnabled public String preAwardDocsVerificationStatus;
    }

    public class PersonalSupportCostWrapper {
        @AuraEnabled public String anyChangeInPersonalSalary;
        @AuraEnabled public String currentEmployerInstitution;
        @AuraEnabled public String currentSalarySupport;
        @AuraEnabled public String supportSource;
        @AuraEnabled public String amountPercentageSupported;
        @AuraEnabled public Date effectiveDate;
        @AuraEnabled public String supportDocumentLink;
        @AuraEnabled public Boolean supportDocumentUploaded;
        @AuraEnabled public String explanation;
    }

    public class RevisedBudgetWrapper {
        @AuraEnabled public Decimal totalRequestAmount;
        @AuraEnabled public Decimal totalApprovedAmount;
        @AuraEnabled public String reasonForApprovedAmount;
        @AuraEnabled public String totalTransferBudgetDecision;
        @AuraEnabled public Boolean revisedBudgetAccepted;
        @AuraEnabled public String clarificationForRequestDiscussion;
        @AuraEnabled public List<ExpenseDetailWrapper> expenseDetails;
    }

    public class ExpenseDetailWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String budgetHead;
        @AuraEnabled public Decimal requestedAmount;
        @AuraEnabled public Decimal approvedAmount;
        @AuraEnabled public Decimal difference;
        @AuraEnabled public String reason;
    }

    public class MentorWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String organisation;
        @AuraEnabled public String email;
        @AuraEnabled public String mentorAgreedContinueSupportFellow;
        @AuraEnabled public Boolean revisedMentorLetterConfirmed;
        @AuraEnabled public Date letterDate;
        @AuraEnabled public String letterDocumentLink;
    }

    public class OtherFellowshipGrantWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String grantsType;
        @AuraEnabled public String fundingFellowshipName;
        @AuraEnabled public String funder;
        @AuraEnabled public String typeOfFunding;
        @AuraEnabled public String statusAtApplication;
        @AuraEnabled public String currentStatus;
        @AuraEnabled public String overlapWithCurrentIAApplication;
        @AuraEnabled public Date expectedDateOfDecision;
        @AuraEnabled public String previousScheme;
        @AuraEnabled public String previousApplicationReferenceNumber;
        @AuraEnabled public String previousApplicationProjectTitle;
        @AuraEnabled public String decisionOnPreviousApplication;
        @AuraEnabled public String changesInGrantsFundingApplications;
        @AuraEnabled public Boolean confirmNoChangesSinceMyIAAppl;
        @AuraEnabled public Date declaredOn;
        @AuraEnabled public String selectedOptionThatApplies;
        @AuraEnabled public Date applicationDate;
        @AuraEnabled public Decimal awardAmount;
        @AuraEnabled public String remarks;
    }

    public class EthicsWrapper {
        @AuraEnabled public Id id;
        @AuraEnabled public String status;
        @AuraEnabled public String committeeName;
        @AuraEnabled public String approvalReference;
        @AuraEnabled public Date approvalDate;
        @AuraEnabled public Date validUntil;
        @AuraEnabled public String certificateLink;
    }
}