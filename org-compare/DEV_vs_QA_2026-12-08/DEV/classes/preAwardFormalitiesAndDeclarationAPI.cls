/**
 * Portal endpoint for the "Pre-Award Formalities & Declaration" page: returns
 * the Proposal's own details plus its Yearly Scheme's Start/End Date.
 *
 * GET /services/apexrest/PreAwardFormalitiesAndDeclaration/get
 *   ?apaId=<Id>
 *   OR
 *   ?proposalId=<Id>&contactId=<Id>
 */
@RestResource(urlMapping='/PreAwardFormalitiesAndDeclaration/get/*')
global without sharing class preAwardFormalitiesAndDeclarationAPI {

    @HttpGet
    global static ResponseWrapper getPreAwardFormalitiesAndDeclaration() {
        ResponseWrapper response = new ResponseWrapper();

        try {
            RestRequest req = RestContext.request;
            String apaId = req.params.get('apaId');
            String proposalId = req.params.get('proposalId');
            String contactId = req.params.get('contactId');

            Applicant_Proposal_Association__c apaRecord;

            if (String.isNotBlank(apaId)) {
                List<Applicant_Proposal_Association__c> apaList = [
                    SELECT Id, Proposal__c, Current_PhD_Status__c, Viva_Completion_Date__c,
                           University_Institution__c, Remarks__c, Agree_to_Comply_with_Time_Commitment__c,
                           PhD_Viva_Completion_Confirmed__c, Expected_Completion_Viva_Date__c,
                           Time_Commitment_Confirmed__c, Time_Commitment_Declaration_Date__c,
                           Personal_Support_Tab_Cost_Total__c, Personal_Support_Tab_Cost_Year1__c,
                           Personal_Support_Tab_Cost_Year2__c, Personal_Support_Tab_Cost_Year3__c,
                           Personal_Support_Tab_Cost_Year4__c, Personal_Support_Tab_Cost_Year5__c,
                           Any_change_in_your_personal_salary__c, Current_Employer_Instituition__c,
                           Current_Salary_Support__c, Support_Source__c, Amount_Percentage_Supported__c,
                           Effective_Date__c, Support_Document_Link__c, Support_Document_Uploaded__c,
                           Explanation__c, I_confirm_current_status__c, Personal_Support_Confirmed__c,
                           Other_Fellowships_Grants_Status__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Id = :apaId
                    LIMIT 1
                ];
                if (apaList.isEmpty()) {
                    response.success = false;
                    response.message = 'No Applicant Proposal Association found for the given apaId.';
                    return response;
                }
                apaRecord = apaList[0];
                proposalId = apaRecord.Proposal__c;

            } else if (String.isNotBlank(proposalId) && String.isNotBlank(contactId)) {
                List<Applicant_Proposal_Association__c> apaList = [
                    SELECT Id, Proposal__c, Current_PhD_Status__c, Viva_Completion_Date__c,
                           University_Institution__c, Remarks__c, Agree_to_Comply_with_Time_Commitment__c,
                           PhD_Viva_Completion_Confirmed__c, Expected_Completion_Viva_Date__c,
                           Time_Commitment_Confirmed__c, Time_Commitment_Declaration_Date__c,
                           Personal_Support_Tab_Cost_Total__c, Personal_Support_Tab_Cost_Year1__c,
                           Personal_Support_Tab_Cost_Year2__c, Personal_Support_Tab_Cost_Year3__c,
                           Personal_Support_Tab_Cost_Year4__c, Personal_Support_Tab_Cost_Year5__c,
                           Any_change_in_your_personal_salary__c, Current_Employer_Instituition__c,
                           Current_Salary_Support__c, Support_Source__c, Amount_Percentage_Supported__c,
                           Effective_Date__c, Support_Document_Link__c, Support_Document_Uploaded__c,
                           Explanation__c, I_confirm_current_status__c, Personal_Support_Confirmed__c,
                           Other_Fellowships_Grants_Status__c
                    FROM Applicant_Proposal_Association__c
                    WHERE Proposal__c = :proposalId
                    AND Contact__c = :contactId
                    LIMIT 1
                ];
                if (apaList.isEmpty()) {
                    response.success = false;
                    response.message = 'No Applicant Proposal Association found for the given proposalId/contactId combination.';
                    return response;
                }
                apaRecord = apaList[0];

            } else if (String.isBlank(proposalId)) {
                response.success = false;
                response.message = 'Either apaId, or both proposalId and contactId, must be provided.';
                return response;
            }

            List<Proposal__c> proposalList = [
                SELECT Id, Proposal_Id__c, Project_Title__c, Proposal_Status__c, Application_Stages__c,
                       Grant_Start_Date_Formula__c, Yearly_Scheme__c, Yearly_Scheme__r.Scheme_Items__r.Name,
                       Do_you_agree_with_Proposed_Start_Date__c, Requested_Start_Date__c,
                       Reason_for_Proposed_Date_Change_Remarks__c, Proposed_Start_Date_Confirmed__c,
                       Total_Transfer_Request_Amount__c, Total_Transfer_Approved_Amount__c,
                       Reason_for_Approved_Amount__c, Total_Transfer_Budget_Decision__c,
                       Revised_Budget_Accepted__c, Clarification_for_Request_Discusssion__c,Proposed_Start_Date__c, Pre_Award_Documentation_Submitted__c,
                       Proposed_End_Date__c, Submission_Due_Date__c, Requested_Date_Approval_Status__c,
                       Pre_Award_Docs_Verification_Status__c, Pre_Award_Submission_Due_Date__c
                FROM Proposal__c
                WHERE Id = :proposalId
                LIMIT 1
            ];

            if (proposalList.isEmpty()) {
                response.success = false;
                response.message = 'No Proposal found for the given proposalId.';
                return response;
            }

            Proposal__c proposal = proposalList[0];

            response.apaId = apaRecord != null ? apaRecord.Id : null;
            response.proposalId = proposal.Id;
            response.applicationId = proposal.Proposal_Id__c;
            response.projectTitle = proposal.Project_Title__c;
            response.proposalStatus = proposal.Proposal_Status__c;
            response.applicationStage = proposal.Application_Stages__c;
            response.proposedStartDate = proposal.Proposed_Start_Date__c;
            response.proposedEndDate = proposal.Proposed_End_Date__c;
            response.submissionDueDate = proposal.Submission_Due_Date__c;
            response.requestedDateApprovalStatus = proposal.Requested_Date_Approval_Status__c;
            response.preAwardDocsVerificationStatus = proposal.Pre_Award_Docs_Verification_Status__c;
            response.preAwardSubmissionDueDate = proposal.Pre_Award_Submission_Due_Date__c;
            response.schemeName = proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null
                ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name
                : null;
            response.doYouAgreeWithProposedStartDate = proposal.Do_you_agree_with_Proposed_Start_Date__c;
            response.requestedStartDate = proposal.Requested_Start_Date__c;
            response.reasonForProposedDateChangeRemarks = proposal.Reason_for_Proposed_Date_Change_Remarks__c;
            response.proposedStartDateConfirmed = proposal.Proposed_Start_Date_Confirmed__c;
            response.preAwardDocSubmitted = proposal.Pre_Award_Documentation_Submitted__c;

            if (apaRecord != null) {
                response.currentPhdStatus = apaRecord.Current_PhD_Status__c;
                response.vivaCompletionDate = apaRecord.Viva_Completion_Date__c;
                response.universityInstitution = apaRecord.University_Institution__c;
                response.remarks = apaRecord.Remarks__c;
                response.agreeToComplyWithTimeCommitment = apaRecord.Agree_to_Comply_with_Time_Commitment__c;
                response.phdVivaCompletionConfirmed = apaRecord.PhD_Viva_Completion_Confirmed__c;
                response.expectedCompletionVivaDate = apaRecord.Expected_Completion_Viva_Date__c;
                response.timeCommitmentConfirmed = apaRecord.Time_Commitment_Confirmed__c;
                response.timeCommitmentDeclarationDate = apaRecord.Time_Commitment_Declaration_Date__c;
                response.confirmCurrentStatus = apaRecord.I_confirm_current_status__c;
                response.otherFellowshipsGrantsStatus = apaRecord.Other_Fellowships_Grants_Status__c;

                PersonalSupportCostWrapper personalSupportCost = new PersonalSupportCostWrapper();
                personalSupportCost.personalSupportTotal = apaRecord.Personal_Support_Tab_Cost_Total__c;
                personalSupportCost.personalSupportYear1 = apaRecord.Personal_Support_Tab_Cost_Year1__c;
                personalSupportCost.personalSupportYear2 = apaRecord.Personal_Support_Tab_Cost_Year2__c;
                personalSupportCost.personalSupportYear3 = apaRecord.Personal_Support_Tab_Cost_Year3__c;
                personalSupportCost.personalSupportYear4 = apaRecord.Personal_Support_Tab_Cost_Year4__c;
                personalSupportCost.personalSupportYear5 = apaRecord.Personal_Support_Tab_Cost_Year5__c;
                personalSupportCost.anyChangeInPersonalSalary = apaRecord.Any_change_in_your_personal_salary__c;
                personalSupportCost.currentEmployerInstitution = apaRecord.Current_Employer_Instituition__c;
                personalSupportCost.currentSalarySupport = apaRecord.Current_Salary_Support__c;
                personalSupportCost.supportSource = apaRecord.Support_Source__c;
                personalSupportCost.amountPercentageSupported = apaRecord.Amount_Percentage_Supported__c;
                personalSupportCost.effectiveDate = apaRecord.Effective_Date__c;
                personalSupportCost.supportDocumentLink = apaRecord.Support_Document_Link__c;
                personalSupportCost.supportDocumentUploaded = apaRecord.Support_Document_Uploaded__c;
                personalSupportCost.explanation = apaRecord.Explanation__c;
                personalSupportCost.personalSupportConfirmed = apaRecord.Personal_Support_Confirmed__c;
                response.personalSupportCost = personalSupportCost;

                // Single query covering every Other_Grants__c row for this APA, split by
                // Grants_Type__c below - 'Other Grants' feeds the existing otherGrants list,
                // 'Previous DBT Grants' feeds the new Step 5 "Other Fellowships & Grants -
                // Current Status" list. One query instead of two per-type queries.
                List<OtherGrantWrapper> otherGrants = new List<OtherGrantWrapper>();
                List<OtherFellowshipGrantWrapper> otherFellowshipsGrants = new List<OtherFellowshipGrantWrapper>();
                for (Other_Grants__c otherGrant : [
                    SELECT Id, Grants_Type__c, Ongoing_Project_Title__c, Name_of_Ongoing_funding_agency_Scheme__c,
                           Type_of_funding__c, Status__c, Expected_date_of_decision__c, Abstract_Ongoing__c,
                           Overlap_with_current_IA_application__c, Your_Role_on_the_Application__c, URL__c,
                           Previous_Scheme__c, Previous_Application_Reference_Number__c,
                           Previous_Application_Project_Title__c, Decision_on_previous_application__c,
                           Key_difference_from_previous_application__c, Changes_In_Grants_Funding_Applications__c,
                           I_confirm_no_changes_since_my_IA_Appl__c, Other_Fellowship_Grants_Declared_On__c,
                           Select_the_option_that_applies__c, Application_Date__c, Award_Amount__c,
                           Current_Status__c, Remarks__c, Application_Award_Reference__c, Project_Title__c,
                           Applicants_Role__c, Award_Date__c, Start_Date__c, End_Date__c,
                           Reason_for_not_activating__c, Reason__c, Self_Declaration__c, Overlap_Choice__c,
                           Overlap_Details__c, Overlap_Management__c, Resignation_Date__c,
                           Effective_Resignation_Date__c, Completion_Date__c, Withdrawn__c
                    FROM Other_Grants__c
                    WHERE Applicant_Proposal_Association__c = :apaRecord.Id
                    AND Grants_Type__c IN ('Other Grants', 'Previous DBT Grants')
                ]) {
                    if (otherGrant.Grants_Type__c == 'Previous DBT Grants') {
                        OtherFellowshipGrantWrapper fellowshipGrantWrapper = new OtherFellowshipGrantWrapper();
                        fellowshipGrantWrapper.id = otherGrant.Id;
                        fellowshipGrantWrapper.grantsType = otherGrant.Grants_Type__c;
                        fellowshipGrantWrapper.fundingFellowshipName = otherGrant.Ongoing_Project_Title__c;
                        fellowshipGrantWrapper.funder = otherGrant.Name_of_Ongoing_funding_agency_Scheme__c;
                        fellowshipGrantWrapper.typeOfFunding = otherGrant.Type_of_funding__c;
                        fellowshipGrantWrapper.statusAtApplication = otherGrant.Status__c;
                        fellowshipGrantWrapper.currentStatus = otherGrant.Current_Status__c;
                        fellowshipGrantWrapper.overlapWithCurrentIAApplication = otherGrant.Overlap_with_current_IA_application__c;
                        fellowshipGrantWrapper.expectedDateOfDecision = otherGrant.Expected_date_of_decision__c;
                        fellowshipGrantWrapper.abstractOngoing = otherGrant.Abstract_Ongoing__c;
                        fellowshipGrantWrapper.yourRoleOnTheApplication = otherGrant.Your_Role_on_the_Application__c;
                        fellowshipGrantWrapper.url = otherGrant.URL__c;
                        fellowshipGrantWrapper.previousScheme = otherGrant.Previous_Scheme__c;
                        fellowshipGrantWrapper.previousApplicationReferenceNumber = otherGrant.Previous_Application_Reference_Number__c;
                        fellowshipGrantWrapper.previousApplicationProjectTitle = otherGrant.Previous_Application_Project_Title__c;
                        fellowshipGrantWrapper.decisionOnPreviousApplication = otherGrant.Decision_on_previous_application__c;
                        fellowshipGrantWrapper.keyDifferenceFromPreviousApplication = otherGrant.Key_difference_from_previous_application__c;
                        fellowshipGrantWrapper.changesInGrantsFundingApplications = otherGrant.Changes_In_Grants_Funding_Applications__c;
                        fellowshipGrantWrapper.confirmNoChangesSinceMyIAAppl = otherGrant.I_confirm_no_changes_since_my_IA_Appl__c;
                        fellowshipGrantWrapper.declaredOn = otherGrant.Other_Fellowship_Grants_Declared_On__c;
                        fellowshipGrantWrapper.selectedOptionThatApplies = otherGrant.Select_the_option_that_applies__c;
                        fellowshipGrantWrapper.applicationDate = otherGrant.Application_Date__c;
                        fellowshipGrantWrapper.awardAmount = otherGrant.Award_Amount__c;
                        fellowshipGrantWrapper.remarks = otherGrant.Remarks__c;
                        fellowshipGrantWrapper.applicationAwardReference = otherGrant.Application_Award_Reference__c;
                        fellowshipGrantWrapper.awardProjectTitle = otherGrant.Project_Title__c;
                        fellowshipGrantWrapper.applicantsRole = otherGrant.Applicants_Role__c;
                        fellowshipGrantWrapper.awardDate = otherGrant.Award_Date__c;
                        fellowshipGrantWrapper.startDate = otherGrant.Start_Date__c;
                        fellowshipGrantWrapper.endDate = otherGrant.End_Date__c;
                        fellowshipGrantWrapper.reasonForNotActivating = otherGrant.Reason_for_not_activating__c;
                        fellowshipGrantWrapper.reason = otherGrant.Reason__c;
                        fellowshipGrantWrapper.selfDeclaration = otherGrant.Self_Declaration__c;
                        fellowshipGrantWrapper.overlapChoice = otherGrant.Overlap_Choice__c;
                        fellowshipGrantWrapper.overlapDetails = otherGrant.Overlap_Details__c;
                        fellowshipGrantWrapper.overlapManagement = otherGrant.Overlap_Management__c;
                        fellowshipGrantWrapper.resignationDate = otherGrant.Resignation_Date__c;
                        fellowshipGrantWrapper.effectiveResignationDate = otherGrant.Effective_Resignation_Date__c;
                        fellowshipGrantWrapper.completionDate = otherGrant.Completion_Date__c;
                        fellowshipGrantWrapper.withdrawn = otherGrant.Withdrawn__c;
                        otherFellowshipsGrants.add(fellowshipGrantWrapper);
                        continue;
                    }

                    OtherGrantWrapper otherGrantWrapper = new OtherGrantWrapper();
                    otherGrantWrapper.id = otherGrant.Id;
                    otherGrantWrapper.grantsType = otherGrant.Grants_Type__c;
                    otherGrantWrapper.projectTitle = otherGrant.Ongoing_Project_Title__c;
                    otherGrantWrapper.fundingAgencyScheme = otherGrant.Name_of_Ongoing_funding_agency_Scheme__c;
                    otherGrantWrapper.typeOfFunding = otherGrant.Type_of_funding__c;
                    otherGrantWrapper.status = otherGrant.Status__c;
                    otherGrantWrapper.currentStatus = otherGrant.Current_Status__c;
                    otherGrantWrapper.expectedDateOfDecision = otherGrant.Expected_date_of_decision__c;
                    otherGrantWrapper.abstractOngoing = otherGrant.Abstract_Ongoing__c;
                    otherGrantWrapper.overlapWithCurrentIAApplication = otherGrant.Overlap_with_current_IA_application__c;
                    otherGrantWrapper.yourRoleOnTheApplication = otherGrant.Your_Role_on_the_Application__c;
                    otherGrantWrapper.url = otherGrant.URL__c;
                    otherGrantWrapper.previousScheme = otherGrant.Previous_Scheme__c;
                    otherGrantWrapper.previousApplicationReferenceNumber = otherGrant.Previous_Application_Reference_Number__c;
                    otherGrantWrapper.previousApplicationProjectTitle = otherGrant.Previous_Application_Project_Title__c;
                    otherGrantWrapper.decisionOnPreviousApplication = otherGrant.Decision_on_previous_application__c;
                    otherGrantWrapper.keyDifferenceFromPreviousApplication = otherGrant.Key_difference_from_previous_application__c;
                    otherGrantWrapper.applicationAwardReference = otherGrant.Application_Award_Reference__c;
                    otherGrantWrapper.awardProjectTitle = otherGrant.Project_Title__c;
                    otherGrantWrapper.applicantsRole = otherGrant.Applicants_Role__c;
                    otherGrantWrapper.awardDate = otherGrant.Award_Date__c;
                    otherGrantWrapper.startDate = otherGrant.Start_Date__c;
                    otherGrantWrapper.endDate = otherGrant.End_Date__c;
                    otherGrantWrapper.reasonForNotActivating = otherGrant.Reason_for_not_activating__c;
                    otherGrantWrapper.reason = otherGrant.Reason__c;
                    otherGrantWrapper.selfDeclaration = otherGrant.Self_Declaration__c;
                    otherGrantWrapper.overlapChoice = otherGrant.Overlap_Choice__c;
                    otherGrantWrapper.overlapDetails = otherGrant.Overlap_Details__c;
                    otherGrantWrapper.overlapManagement = otherGrant.Overlap_Management__c;
                    otherGrantWrapper.resignationDate = otherGrant.Resignation_Date__c;
                    otherGrantWrapper.effectiveResignationDate = otherGrant.Effective_Resignation_Date__c;
                    otherGrantWrapper.completionDate = otherGrant.Completion_Date__c;
                    otherGrantWrapper.withdrawn = otherGrant.Withdrawn__c;
                    otherGrantWrapper.remarks = otherGrant.Remarks__c;
                    otherGrantWrapper.applicationDate = otherGrant.Application_Date__c;
                    otherGrantWrapper.awardAmount = otherGrant.Award_Amount__c;
                    otherGrants.add(otherGrantWrapper);
                }
                response.otherGrants = otherGrants;
                response.otherFellowshipsGrants = otherFellowshipsGrants;

                // Existing_Grants__c of this APA (same keys as getPatentsPublicationsGrantsDetails "existingGrants")
                List<ExistingGrantWrapper> existingGrants = new List<ExistingGrantWrapper>();
                for (Existing_Grants__c grant : [
                    SELECT Id, Name, Applicant_Proposal_Association__c, Title__c, Funding_Agency__c, Type__c,
                           Role_of_Applicant__c, Start_Date__c, End_Date__c, Duration_In_Months__c, Total_Award_Amount__c,
                           Currency__c, Other_Currency__c, Abstracts_of_ongoing_grants_fellowship__c,
                           Role_in_the_Project__c, Added_in_PreInterview__c, Submitted_in_Preinterview__c
                    FROM Existing_Grants__c
                    WHERE Applicant_Proposal_Association__c = :apaRecord.Id
                    ORDER BY CreatedDate ASC
                ]) {
                    ExistingGrantWrapper existingGrantWrapper = new ExistingGrantWrapper();
                    existingGrantWrapper.id = grant.Id;
                    existingGrantWrapper.name = grant.Name;
                    existingGrantWrapper.apaId = grant.Applicant_Proposal_Association__c;
                    existingGrantWrapper.title = grant.Title__c;
                    existingGrantWrapper.fundingAgency = grant.Funding_Agency__c;
                    existingGrantWrapper.type = grant.Type__c;
                    existingGrantWrapper.roleOfApplicant = grant.Role_of_Applicant__c;
                    existingGrantWrapper.roleInTheProject = grant.Role_in_the_Project__c;
                    existingGrantWrapper.startDate = grant.Start_Date__c;
                    existingGrantWrapper.endDate = grant.End_Date__c;
                    existingGrantWrapper.durationInMonths = grant.Duration_In_Months__c;
                    existingGrantWrapper.totalAwardAmount = grant.Total_Award_Amount__c;
                    existingGrantWrapper.currencyPicklist = grant.Currency__c;
                    existingGrantWrapper.otherCurrency = grant.Other_Currency__c;
                    existingGrantWrapper.abstractOfOngoingGrant = grant.Abstracts_of_ongoing_grants_fellowship__c;
                    existingGrantWrapper.addedInPreInterview = grant.Added_in_PreInterview__c;
                    existingGrantWrapper.submittedInPreinterview = grant.Submitted_in_Preinterview__c;
                    existingGrants.add(existingGrantWrapper);
                }
                response.existingGrants = existingGrants;
            }

            if (proposal.Yearly_Scheme__c != null) {
                List<Yearly_Schemes__c> schemeList = [
                    SELECT Id, Scheme_Start_Date__c, Scheme_End_Date__c
                    FROM Yearly_Schemes__c
                    WHERE Id = :proposal.Yearly_Scheme__c
                    LIMIT 1
                ];
                if (!schemeList.isEmpty()) {
                    response.yearlySchemeId = schemeList[0].Id;
                    response.schemeStartDate = schemeList[0].Scheme_Start_Date__c;
                    response.schemeEndDate = schemeList[0].Scheme_End_Date__c;
                }
            }

            List<MentorWrapper> mentors = new List<MentorWrapper>();
            List<Additional_Partcipant__c> mentorRecords = [
                SELECT Id, Title__c, First_Name__c, Last_Name__c, Nationality__c, Gender__c,
                       Designation__c, Department__c, Organisation__c, Telephone__c, Email__c,
                       What_guidance_from_chosen_mentor__c, Document_Uploaded_for_Full__c,
                       Mentor_agreed_continue_support_fellow__c, Revised_Mentor_Letter_Confirmed__c,
                       Letter_Date__c,
                       (SELECT Id, User_Document_Name__c, Document_Link__c, Upload_Status__c FROM User_Documents__r)
                FROM Additional_Partcipant__c
                WHERE Proposal__c = :proposal.Id
                AND Roles__c = 'Mentor'
            ];

            for (Additional_Partcipant__c mentor : mentorRecords) {
                MentorWrapper mentorWrapper = new MentorWrapper();
                mentorWrapper.id = mentor.Id;
                mentorWrapper.title = mentor.Title__c;
                mentorWrapper.firstName = mentor.First_Name__c;
                mentorWrapper.lastName = mentor.Last_Name__c;
                mentorWrapper.nationality = mentor.Nationality__c;
                mentorWrapper.gender = mentor.Gender__c;
                mentorWrapper.designation = mentor.Designation__c;
                mentorWrapper.department = mentor.Department__c;
                mentorWrapper.organisation = mentor.Organisation__c;
                mentorWrapper.telephone = mentor.Telephone__c;
                mentorWrapper.email = mentor.Email__c;
                mentorWrapper.guidanceExpected = mentor.What_guidance_from_chosen_mentor__c;
                mentorWrapper.documentUploadedForFull = mentor.Document_Uploaded_for_Full__c;
                mentorWrapper.mentorAgreedContinueSupportFellow = mentor.Mentor_agreed_continue_support_fellow__c;
                mentorWrapper.revisedMentorLetterConfirmed = mentor.Revised_Mentor_Letter_Confirmed__c;
                mentorWrapper.letterDate = mentor.Letter_Date__c;
                mentorWrapper.documents = new List<DocumentWrapper>();
                for (User_Documents__c doc : mentor.User_Documents__r) {
                    DocumentWrapper docWrapper = new DocumentWrapper();
                    docWrapper.id = doc.Id;
                    docWrapper.name = doc.User_Document_Name__c;
                    docWrapper.url = doc.Document_Link__c;
                    docWrapper.status = doc.Upload_Status__c;
                    mentorWrapper.documents.add(docWrapper);
                }
                mentors.add(mentorWrapper);
            }
            response.mentors = mentors;

            RevisedBudgetWrapper revisedBudget = new RevisedBudgetWrapper();
            revisedBudget.proposalId = proposal.Id;
            revisedBudget.totalRequestAmount = proposal.Total_Transfer_Request_Amount__c;
            revisedBudget.totalApprovedAmount = proposal.Total_Transfer_Approved_Amount__c;
            revisedBudget.reasonForApprovedAmount = proposal.Reason_for_Approved_Amount__c;
            revisedBudget.totalTransferBudgetDecision = proposal.Total_Transfer_Budget_Decision__c;
            revisedBudget.revisedBudgetAccepted = proposal.Revised_Budget_Accepted__c;
            revisedBudget.clarificationForRequestDiscussion = proposal.Clarification_for_Request_Discusssion__c;
            revisedBudget.expenseDetails = new List<ExpenseDetailWrapper>();
            for (Expense_Detail__c expense : [
                SELECT Id, Name, Budget_Head__c,Type__c, Requested_Amount__c, Approved_Amount__c,
                       Difference__c, Reason__c
                FROM Expense_Detail__c
                WHERE Proposal__c = :proposal.Id And Type__c='Transferable'
                ORDER BY Name ASC
            ]) {
                ExpenseDetailWrapper expenseWrapper = new ExpenseDetailWrapper();
                expenseWrapper.id = expense.Id;
                expenseWrapper.name = expense.Name;
                expenseWrapper.budgetHead = expense.Budget_Head__c;
                //expenseWrapper.type = expense.Type__c;
                expenseWrapper.requestedAmount = expense.Requested_Amount__c;
                expenseWrapper.approvedAmount = expense.Approved_Amount__c;
                expenseWrapper.difference = expense.Difference__c;
                expenseWrapper.reason = expense.Reason__c;
                revisedBudget.expenseDetails.add(expenseWrapper);
            }
            response.revisedBudget = revisedBudget;

            response.success = true;
            response.message = 'Pre-award formalities and declaration details retrieved successfully.';

        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving pre-award formalities and declaration details: ' + ex.getMessage();
        }

        return response;
    }

    global class ResponseWrapper {
        global Boolean success;
        global String message;
        global String apaId;
        global String proposalId;
        global String applicationId;
        global String projectTitle;
        global String proposalStatus;
        global String applicationStage;
        global Date proposedStartDate;
        global Date proposedEndDate;
        global Date submissionDueDate;
        global String requestedDateApprovalStatus;
        // Proposal__c.Pre_Award_Docs_Verification_Status__c (picklist)
        global String preAwardDocsVerificationStatus;
        // Proposal__c.Pre_Award_Submission_Due_Date__c (formula date)
        global Date preAwardSubmissionDueDate;
        global String schemeName;
        global String yearlySchemeId;
        global Datetime schemeStartDate;
        global Datetime schemeEndDate;

        // Proposal__c - Pre-Award Entry Details & Proposed Start Date
        global String doYouAgreeWithProposedStartDate;
        global Date requestedStartDate;
        global String reasonForProposedDateChangeRemarks;
        global Boolean proposedStartDateConfirmed;
        global Boolean preAwardDocSubmitted;
        global String otherFellowshipsGrantsStatus;

        // Applicant_Proposal_Association__c - PhD Viva Completion
        global String currentPhdStatus;
        global Date vivaCompletionDate;
        global String universityInstitution;
        global String remarks;
        global Boolean phdVivaCompletionConfirmed;
        global Date expectedCompletionVivaDate;

        // Applicant_Proposal_Association__c - Time Commitment
        global Boolean agreeToComplyWithTimeCommitment;
        global Boolean timeCommitmentConfirmed;
        global Date timeCommitmentDeclarationDate;

        // Applicant_Proposal_Association__c - confirms current status (Yes branch) of
        // Other Grants and Funding Applications declaration
        global Boolean confirmCurrentStatus;

        // Additional_Partcipant__c where Roles__c = 'Mentor'
        global List<MentorWrapper> mentors;

        // Other_Grants__c where Grants_Type__c = 'Other Grants'
        global List<OtherGrantWrapper> otherGrants;

        // Other_Grants__c where Grants_Type__c = 'Previous DBT Grants' - Step 5
        // "Other Fellowships & Grants - Current Status"
        global List<OtherFellowshipGrantWrapper> otherFellowshipsGrants;

        // Existing_Grants__c of the APA
        global List<ExistingGrantWrapper> existingGrants;

        // Proposal__c totals + Expense_Detail__c rows (GT Member's revised budget)
        global RevisedBudgetWrapper revisedBudget;

        // Applicant_Proposal_Association__c - Personal Support Tab cost (total + per year)
        global PersonalSupportCostWrapper personalSupportCost;
    }

    global class PersonalSupportCostWrapper {
        global Decimal personalSupportTotal;
        global Decimal personalSupportYear1;
        global Decimal personalSupportYear2;
        global Decimal personalSupportYear3;
        global Decimal personalSupportYear4;
        global Decimal personalSupportYear5;

        // Salary / support arrangement change declaration
        global String anyChangeInPersonalSalary;
        global String currentEmployerInstitution;
        global String currentSalarySupport;
        global String supportSource;
        global String amountPercentageSupported;
        global Date effectiveDate;
        global String supportDocumentLink;
        global Boolean supportDocumentUploaded;
        global String explanation;
        global Boolean personalSupportConfirmed;
    }

    global class RevisedBudgetWrapper {
         global String proposalId;
        global Decimal totalRequestAmount;
        global Decimal totalApprovedAmount;
        global String reasonForApprovedAmount;
        global String totalTransferBudgetDecision;
        global Boolean revisedBudgetAccepted;
        global String clarificationForRequestDiscussion;
        global List<ExpenseDetailWrapper> expenseDetails;
    }

    global class ExpenseDetailWrapper {
        global Id id;
        global String name;
        global String budgetHead;
       // global String type;
        global Decimal requestedAmount;
        global Decimal approvedAmount;
        global Decimal difference;
        global String reason;
    }

    global class MentorWrapper {
        global Id id;
        global String title;
        global String firstName;
        global String lastName;
        global String nationality;
        global String gender;
        global String designation;
        global String department;
        global String organisation;
        global String telephone;
        global String email;
        global String guidanceExpected;
        global Boolean documentUploadedForFull;
        global String mentorAgreedContinueSupportFellow;
        global Boolean revisedMentorLetterConfirmed;
        global Date letterDate;
        // User_Documents__c records looked up directly to this Mentor
        global List<DocumentWrapper> documents;
    }

    global class DocumentWrapper {
        global Id id;
        global String name;
        global String url;
        global String status;
    }

    global class OtherGrantWrapper {
        global Id id;
        global String grantsType;
        global String projectTitle;
        global String fundingAgencyScheme;
        global String typeOfFunding;
        global String status;
        global String currentStatus;
        global Date expectedDateOfDecision;
        global String abstractOngoing;
        global String overlapWithCurrentIAApplication;
        global String yourRoleOnTheApplication;
        global String url;
        global String previousScheme;
        global String previousApplicationReferenceNumber;
        global String previousApplicationProjectTitle;
        global String decisionOnPreviousApplication;
        global String keyDifferenceFromPreviousApplication;
        // Award activation / resignation / withdrawal declaration fields
        global String applicationAwardReference;
        global String awardProjectTitle;
        global String applicantsRole;
        global Date awardDate;
        global Date startDate;
        global Date endDate;
        global String reasonForNotActivating;
        global String reason;
        global Boolean selfDeclaration;
        global String overlapChoice;
        global String overlapDetails;
        global String overlapManagement;
        global Date resignationDate;
        global Date effectiveResignationDate;
        global Date completionDate;
        global Boolean withdrawn;
        global String remarks;
        global Date applicationDate;
        global Decimal awardAmount;
    }

    // Existing_Grants__c
    global class ExistingGrantWrapper {
        global Id id;
        global String name;
        global Id apaId;
        global String title;
        global String fundingAgency;
        global String type;
        global String roleOfApplicant;
        global String roleInTheProject;
        global Date startDate;
        global Date endDate;
        global Decimal durationInMonths;
        global Decimal totalAwardAmount;
        global String currencyPicklist;
        global String otherCurrency;
        global String abstractOfOngoingGrant;
        global Boolean addedInPreInterview;
        global Boolean submittedInPreinterview;
    }

    global class OtherFellowshipGrantWrapper {
        global Id id;
        global String grantsType;
        global String fundingFellowshipName;
        global String funder;
        global String typeOfFunding;
        global String statusAtApplication;
        global String currentStatus;
        global String overlapWithCurrentIAApplication;
        global Date expectedDateOfDecision;
        global String abstractOngoing;
        global String yourRoleOnTheApplication;
        global String url;
        global String previousScheme;
        global String previousApplicationReferenceNumber;
        global String previousApplicationProjectTitle;
        global String decisionOnPreviousApplication;
        global String keyDifferenceFromPreviousApplication;
        // Section-level declaration fields (stored per Other_Grants__c row)
        global String changesInGrantsFundingApplications;
        global Boolean confirmNoChangesSinceMyIAAppl;
        global Date declaredOn;
        global String selectedOptionThatApplies;
        global Date applicationDate;
        global Decimal awardAmount;
        global String remarks;
        // Award activation / resignation / withdrawal declaration fields
        global String applicationAwardReference;
        global String awardProjectTitle;
        global String applicantsRole;
        global Date awardDate;
        global Date startDate;
        global Date endDate;
        global String reasonForNotActivating;
        global String reason;
        global Boolean selfDeclaration;
        global String overlapChoice;
        global String overlapDetails;
        global String overlapManagement;
        global Date resignationDate;
        global Date effectiveResignationDate;
        global Date completionDate;
        global Boolean withdrawn;
    }
}