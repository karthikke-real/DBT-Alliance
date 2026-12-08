# DEV vs UAT Org Comparison Report
Generated: 2026-11-06 | DEV = DBTDEV (karthik.ke@utildbt.com) | UAT = DBT-UAT (saurabh.rg@utilitarianlabs.com.dbtuat) | API v67.0

Meaning: **Only in DEV** = built in Dev, not in UAT yet (pending deployment). **Only in UAT** = exists in UAT but not Dev (drift / direct changes in UAT). **Different** = exists in both but content differs.

## Summary by metadata type

| Type | Total | Only in DEV | Only in UAT | Different | Same |
|---|---|---|---|---|---|
| ApexClass | 402 | 120 | 0 | 37 | 244 |
| ApexTrigger | 57 | 10 | 0 | 2 | 44 |
| ApprovalProcess | 4 | 2 | 0 | 2 | 0 |
| ContentAsset | 13 | 1 | 0 | 0 | 12 |
| CorsWhitelistOrigin | 8 | 4 | 0 | 2 | 2 |
| CustomApplication | 30 | 2 | 0 | 27 | 1 |
| CustomField | 2682 | 470 | 29 | 20 | 2163 |
| CustomMetadata | 165 | 14 | 0 | 1 | 149 |
| CustomNotificationType | 14 | 5 | 1 | 0 | 8 |
| CustomObject | 162 | 14 | 0 | 6 | 107 |
| CustomSite | 6 | 1 | 0 | 0 | 5 |
| CustomTab | 156 | 15 | 1 | 0 | 140 |
| Dashboard | 14 | 1 | 1 | 0 | 12 |
| DuplicateRule | 6 | 1 | 0 | 3 | 2 |
| EmailTemplate | 135 | 15 | 1 | 21 | 98 |
| FlexiPage | 150 | 17 | 1 | 16 | 115 |
| Flow | 27 | 7 | 1 | 9 | 10 |
| FlowDefinition | 27 | 7 | 1 | 15 | 4 |
| GlobalValueSet | 10 | 2 | 0 | 0 | 8 |
| Group | 3 | 2 | 0 | 0 | 1 |
| Layout | 261 | 16 | 10 | 41 | 194 |
| LightningComponentBundle | 96 | 12 | 0 | 11 | 73 |
| ListView | 147 | 11 | 0 | 3 | 133 |
| PermissionSet | 8 | 4 | 0 | 1 | 3 |
| Profile | 38 | 4 | 0 | 34 | 0 |
| QuickAction | 98 | 1 | 2 | 2 | 93 |
| RecordType | 24 | 0 | 0 | 13 | 11 |
| Report | 180 | 4 | 0 | 8 | 168 |
| ReportType | 15 | 4 | 0 | 3 | 8 |
| Role | 20 | 3 | 9 | 8 | 0 |
| Settings | 156 | 0 | 0 | 11 | 145 |
| SharingRules | 261 | 9 | 0 | 1 | 251 |
| SiteDotCom | 8 | 0 | 0 | 4 | 4 |
| Workflow | 8 | 1 | 0 | 2 | 5 |

Types identical in both orgs: ApexComponent, ApexPage, AssignmentRules, AuraDefinitionBundle, AutoResponseRules, CompactLayout, CustomLabels, EmailServicesFunction, EscalationRules, Letterhead, Network, Other(apexEmailNotifications), PermissionSetGroup, RemoteSiteSetting, StaticResource, ValidationRule, WebLink

## ApexClass

**Only in DEV (120)**

- AddSchemeQuestionItemsControllerTest
- AssignCommitteeControllerTest
- AssignGrantsMembersForYearlySchemeTest
- AwardLetterController
- AwardLetterControllerTest
- BulkCommitteeAssignmentController
- CaseMessagesControllerTest
- checkEligibiltyControllerTest
- CollabBudgetRevisionCtrl
- CollabBudgetRevisionCtrlTest
- CollaborativeTeamComposition
- CollaborativeTeamCompositionTest
- CommitteeEvaluationMatrixControllerTest
- CommitteeMasterInterviewsAPITest
- CommitteeMemberControllerTest
- CreateExpenseWithQuarter
- CreateExpenseWithQuarterAPI
- CreateTransferFundAPI
- CreateTransferFundAPITest
- DynamicCommitteeReminderBatch
- DynamicReviewerReminderBatch
- DynamicReviewerReminderScheduler
- EligibilityControllerTest
- EligibilityFormulaBuilderV2Test
- EligibilityFormulaBuilderV3Test
- ExpenseQuarterValidator
- FinanceInstallmentsController
- FinanceInstallmentsControllerTest
- FinanceMgrInstallmentReviewController
- FinanceMgrInstallmentReviewTest
- FinanceTaskHelper
- FinanceTeamUsers
- GetOutcomeFormDataAPI
- GetOutcomesByProposalAPI
- GetProposalReviewerTemplateAPI
- GetServiceRequestByTypeAPI
- GetServiceRequestByTypeAPITest
- GetServiceRequestHostParticipantAPI
- GrantApplicationSummaryAPI
- GrantApplicationSummaryAPITest
- GrantFundsSummaryAPI
- GrantFundsSummaryAPITest
- GrantTeamResponseItemsControllerTest
- GrantTeamResponseSummaryControllerTest
- GsrExpenseCaptureAPI
- GsrHostReportAPI
- GsrQuarterAPI
- GsrQuarterAPITest
- GsrReportAPI
- HostInstitutionSalaryExpensesAPI
- HostInstitutionSalaryExpensesAPITest
- HostInterestExpensesAPI
- HostInterestExpensesAPITest
- InstallmentPaymentRollupTest
- InstitutionActiveGrantsAPI
- InstitutionActiveGrantsDashboardAPI
- InstitutionFinanceOverviewAPI
- InstitutionFundReceiveDetailsAPI
- InstitutionFundUtilizationAPI
- InstitutionGrantDetailsAPI
- InstitutionHostReportsAPI
- InstitutionProposalNotesAttachmentsAPI
- InterviewInvitationEmailAction
- MonthlySalaryStatementController
- MyEligibilityChecksControllerTest
- OutcomeReviewAPI
- OutcomeReviewEmailQueueable
- OutcomeReviewHandler
- OutcomeReviewOutcomesAPI
- OutcomeReviewScheduler
- OutcomeReviewTest
- OutstandingCommitmentExpensesAPI
- PortalSsoControllerTest
- preAwardFormalitiesAndDeclarationAPI
- ProposalAnnualReportAPI
- ProposalApplicantDetailsControllerTest
- ProposalAwardFinanceHandler
- ProposalAwardStatusTest
- ProposalBudgetRevisionController
- ProposalBudgetRevisionControllerTest
- ProposalCommitteeListControllerTest
- ProposalDocumentControllerTest
- ProposalDocumentGenerationHandler
- ProposalExpenseReportController
- ProposalExpensesController
- ProposalFinancialAPI
- ProposalHostSpentBackfillBatch
- ProposalHostSpentRollup
- ProposalHostSpentRollupTest
- ProposalInstallmentHandler
- ProposalInstallmentsController
- ProposalInstallmentsControllerTest
- ProposalPayloadCleanupJob
- ProposalQuarterScheduleTest
- ProposalReviewerControllerTest
- QuarterReportService
- QuarterTotalsHandler
- QuarterTotalsHandlerTest
- ReviewerMappingControllerTest
- ReviewerQuestionTemplateActionTest
- ReviewerSectionResponseControllerTest
- SaveServiceRequestHostParticipantAPI
- SendAwardEmailController
- SendAwardEmailControllerTest
- SendEmailAPI
- ServiceRequestAcknowledgementAction
- ServiceRequestApprovalController
- ServiceRequestApprovalControllerTest
- ServiceRequestDecisionEmailAction
- ServiceRequestStatusDateHandler
- ServiceRequestStatusDateHandlerTest
- TentativeReviewerReminderScheduler
- WohiVisitModificationAPI
- WohiVisitModificationAPITest
- WOHIYearlyAllowanceAPI
- YearlyInstallmentFinanceHandler
- YearlyInstallmentReviewController
- YearlySchemeApprovalControllerTest
- YearlySchemeCloneChildTest
- YearlySchemeCloneControllerTest

**Different (37)**

- AssignDocumentsForYearlySchemeTest (DEV +144 / UAT +1 lines)
- BulkEligibilityCheckControllerTest (DEV +143 / UAT +63 lines)
- ContactRegistrationEmailHandler (DEV +0 / UAT +1 lines)
- ContactWelcomeEmailQueueable (DEV +1 / UAT +1 lines)
- createProposalAPI (DEV +34 / UAT +0 lines)
- DashboardAPI (DEV +16 / UAT +14 lines)
- EmailNotificationQueueable (DEV +225 / UAT +57 lines)
- GetProposalAdditionalRoleParticipantsAPI (DEV +1 / UAT +1 lines)
- GetProposalBudgetAPI (DEV +1 / UAT +1 lines)
- GetProposalParticipantFullAPI (DEV +64 / UAT +643 lines)
- GetProposalReviewerResponseFullAPI (DEV +1 / UAT +1 lines)
- GetRegisterDataforHostAPI (DEV +1 / UAT +1 lines)
- GetSupervisorOrSponsorAPI (DEV +4 / UAT +2 lines)
- GlobalPicklistValues (DEV +33 / UAT +0 lines)
- InstitutionApplicationsAPI (DEV +3 / UAT +1 lines)
- InstitutionDashboardAPI (DEV +6 / UAT +2 lines)
- InterviewDocumentsController (DEV +3 / UAT +3 lines)
- MCGTeamPIInvitationJob (DEV +1 / UAT +1 lines)
- MyEligibilityChecksController (DEV +25 / UAT +0 lines)
- NotificationHandler (DEV +10 / UAT +2 lines)
- OTPExpirationJob (DEV +1 / UAT +1 lines)
- PeerEvaluationMatrixController (DEV +2 / UAT +1 lines)
- ProposalDetailsBasicAPI (DEV +0 / UAT +259 lines)
- ProposalDocumentController (DEV +2 / UAT +2 lines)
- ProposalParticipantTriggerHandler (DEV +2 / UAT +2 lines)
- ProposalTriggerHandler (DEV +69 / UAT +4 lines)
- ReviewerController (DEV +9 / UAT +10 lines)
- ReviewerController_Test (DEV +355 / UAT +27 lines)
- ReviewerMappingProposalAPI (DEV +4 / UAT +4 lines)
- ReviewerMappingTriggerHandler (DEV +42 / UAT +8 lines)
- savePatentsPublicationsGrantsDetails (DEV +1 / UAT +1 lines)
- SaveProposalDeclarationAPI (DEV +16 / UAT +16 lines)
- SaveProposalParticipantFullAPI (DEV +111 / UAT +12 lines)
- SaveSupervisorOrSponsorAPI (DEV +1 / UAT +1 lines)
- SchemeAndSchemeItemsAPI (DEV +36 / UAT +11 lines)
- UpdateRegisterDataforHostAPI (DEV +1 / UAT +1 lines)
- WOHI_CollaborationTriggerHandler (DEV +59 / UAT +0 lines)

## ApexTrigger

**Only in DEV (10)**

- CollaborativeTeamCompositionMembership
- CollaborativeTeamCompositionSubmission
- ExpenseHostSpentTrigger
- ExpenseQuarterValidationTrigger
- PaymentsQuarterTagTrigger
- PaymentsQuarterTotalsTrigger
- ProjectMilestoneTrigger
- wohiCollabVisitTrigger
- YearlyInstallmentHostSpentTrigger
- YearlyInstallmentTrigger

**Different (2)**

- ProposalTrigger (DEV +11 / UAT +0 lines)
- ReviewerMappingTrigger (DEV +4 / UAT +0 lines)

## ApprovalProcess

**Only in DEV (2)**

- Proposal__c.Approve_Yearly_Installment
- Proposal__c.RequestedStartDateApproval

**Different (2)**

- Account.Account_approval (DEV +1 / UAT +1 lines)
- Yearly_Schemes__c.Yearly_Scheme_Approval (DEV +1 / UAT +1 lines)

## ContentAsset

**Only in DEV (1)**

- businessfinancelogotemplateillustra

## CorsWhitelistOrigin

**Only in DEV (4)**

- http_localhost_5175
- https_ia_scheme_management_dev_firebaseapp_com
- https_ia_scheme_management_dev_web_app
- https_ia_scheme_management_stagging_firebaseapp_com

**Different (2)**

- https_dbt (DEV +1 / UAT +1 lines)
- https_ia_scheme_management_stagging_web_app (DEV +1 / UAT +1 lines)

## CustomApplication

**Only in DEV (2)**

- Finance
- standard__SalesforceContracts

**Different (27)**

- Admin (DEV +746 / UAT +0 lines)
- DBT (DEV +703 / UAT +3 lines)
- Grants_Management (DEV +746 / UAT +0 lines)
- India_Alliance (DEV +14 / UAT +0 lines)
- Lead_Generation (DEV +14 / UAT +0 lines)
- Relationship_Management (DEV +14 / UAT +0 lines)
- Sales_Leadership (DEV +14 / UAT +0 lines)
- Sales_Operations (DEV +14 / UAT +0 lines)
- standard__AppLauncher (DEV +83 / UAT +0 lines)
- standard__Approvals (DEV +336 / UAT +0 lines)
- standard__Chatter (DEV +84 / UAT +0 lines)
- standard__Community (DEV +84 / UAT +0 lines)
- standard__DataGovernanceConsole (DEV +84 / UAT +0 lines)
- standard__FlowsApp (DEV +84 / UAT +0 lines)
- standard__LightningBolt (DEV +84 / UAT +0 lines)
- standard__LightningSales (DEV +84 / UAT +0 lines)
- standard__LightningSalesConsole (DEV +336 / UAT +0 lines)
- standard__LightningService (DEV +336 / UAT +0 lines)
- standard__Marketing (DEV +84 / UAT +0 lines)
- standard__MSJApp (DEV +336 / UAT +0 lines)
- standard__OnlineSales (DEV +84 / UAT +0 lines)
- standard__Platform (DEV +84 / UAT +0 lines)
- standard__Sales (DEV +84 / UAT +0 lines)
- standard__SalesCloudMobile (DEV +84 / UAT +0 lines)
- standard__SalesforceCMS (DEV +336 / UAT +0 lines)
- standard__Service (DEV +84 / UAT +0 lines)
- standard__ServiceConsole (DEV +336 / UAT +0 lines)

## CustomField

**Only in UAT (29)**

- Applicant_Proposal_Association__c.Alternative_arrangements_for_facility__c
- Applicant_Proposal_Association__c.Decision_on_previous_application__c
- Applicant_Proposal_Association__c.Expected_date_of_decision__c
- Applicant_Proposal_Association__c.Key_difference_from_previous_application__c
- Applicant_Proposal_Association__c.Name_of_the_Ongoing_funding_agency__c
- Applicant_Proposal_Association__c.Ongoing_Project_Title__c
- Applicant_Proposal_Association__c.Overlap_with_current_IA_application__c
- Applicant_Proposal_Association__c.Previous_Application_Project_Title__c
- Applicant_Proposal_Association__c.Previous_Application_Reference_Number__c
- Applicant_Proposal_Association__c.Type_of_funding__c
- Applicant_Proposal_Association__c.Your_Role_on_the_Application__c
- Committee_Master__c.UUID__c
- Grants_Team_Response__c.Recommended_for_Chair_Co_Chair_Stage__c
- Human__c.Regulatory_bodies_for_ethical_review__c
- Peer_Evaluation__c.External_Peer_Evaluation_Id__c
- Proposal__c.Approved_Grant_Total__c
- Proposal__c.Grant_End_Date__c
- Proposal__c.Grant_Start_Date__c
- Proposal__c.Proposed_source_of_the_animals__c
- Proposal__c.Protocol_for_waste_management__c
- Proposal__c.Require_Informed_Consent_from_Study_Pop__c
- Proposal__c.Sample_Size_Justif_Power_Calc_Incl_Excl__c
- Proposal__c.Severity_of_Procedures_on_Animals__c
- Proposal__c.What_other_animals_are_to_be_used__c
- Proposal__c.Which_of_the_following_species_are_used__c
- Proposal__c.Why_Animal_Use_Necessary_Other_Approach__c
- Proposal__c.Why_these_species_are_most_appropriate__c
- Reviewer_Mapping__c.Project_Summary__c
- Yearly_Schemes__c.Commitee_Deadline_Date__c

**Only in DEV (470)**

- Additional_Partcipant__c.Letter_Date__c
- Additional_Partcipant__c.Mentor_agreed_continue_support_fellow__c
- Additional_Partcipant__c.Revised_Mentor_Letter_Confirmed__c
- Animals__c.Approval_Date__c
- Animals__c.Approval_Reference__c
- Animals__c.Current_Ethics_Approval_Status__c
- Animals__c.Ethics_Approvals_For_Animal__c
- Animals__c.IAEC_Approval_Certificate__c
- Animals__c.IAEC_Committee_Name__c
- Animals__c.Valid_Until__c
- Applicant_Host_Association__c.Added_at_Service_Request__c
- Applicant_Proposal_Association__c.Agree_to_Comply_with_Time_Commitment__c
- Applicant_Proposal_Association__c.Amount_Percentage_Supported__c
- Applicant_Proposal_Association__c.Any_change_in_your_personal_salary__c
- Applicant_Proposal_Association__c.Current_Employer_Instituition__c
- Applicant_Proposal_Association__c.Current_PhD_Status__c
- Applicant_Proposal_Association__c.Current_Salary_Support__c
- Applicant_Proposal_Association__c.Effective_Date__c
- Applicant_Proposal_Association__c.Expected_Completion_Viva_Date__c
- Applicant_Proposal_Association__c.Explanation__c
- Applicant_Proposal_Association__c.I_confirm_current_status__c
- Applicant_Proposal_Association__c.Personal_Support_Confirmed__c
- Applicant_Proposal_Association__c.PhD_Viva_Completion_Confirmed__c
- Applicant_Proposal_Association__c.Remarks__c
- Applicant_Proposal_Association__c.Support_Document_Link__c
- Applicant_Proposal_Association__c.Support_Document_Uploaded__c
- Applicant_Proposal_Association__c.Support_Source__c
- Applicant_Proposal_Association__c.Time_Commitment_Confirmed__c
- Applicant_Proposal_Association__c.Time_Commitment_Declaration_Date__c
- Applicant_Proposal_Association__c.Total_Ring_Fenced_Amount__c
- Applicant_Proposal_Association__c.Total_Transfer_Amount__c
- Applicant_Proposal_Association__c.University_Institution__c
- Applicant_Proposal_Association__c.Viva_Completion_Date__c
- Bank_Details__c.Account__c
- Bank_Details__c.Account_Number__c
- Bank_Details__c.Bank_Name__c
- Bank_Details__c.Branch__c
- Bank_Details__c.IFSC_Code__c
- DaysAfterFirstInstallment__mdt.Days__c
- Eligibility_Check_List__c.Section_Wise__c
- Equipment__c.Change_Request__c
- Equipment__c.Old_Equipment_Id__c
- Equipment__c.Status__c
- Expense__c.Amount_INR__c
- Expense__c.Bank_Account_Instrument_Details__c
- Expense__c.Budget_Head__c
- Expense__c.Commitment_Amount__c
- Expense__c.Commitment_Date__c
- Expense__c.Commitment_Description__c
- Expense__c.Commitment_Status__c
- Expense__c.Description__c
- Expense__c.Document_Uploaded__c
- Expense__c.Employer_Contribution_NPS_PF__c
- Expense__c.Expense_Category__c
- Expense__c.Expense_Date__c
- Expense__c.GST_Tax__c
- Expense__c.IA_Cap__c
- Expense__c.Interest_Amount__c
- Expense__c.Invoice_Date__c
- Expense__c.Invoice_Link__c
- Expense__c.Invoice_Number__c
- Expense__c.Leave_Encashment__c
- Expense__c.LTC__c
- Expense__c.Other_Irregular_Benefits__c
- Expense__c.Paid_By__c
- Expense__c.Payment_Mode__c
- Expense__c.Proposal__c
- Expense__c.Quarter__c
- Expense__c.Quarterly_Master__c
- Expense__c.Rent_Free_Accommodation_Value__c
- Expense__c.Source_of_Interest__c
- Expense__c.Transaction_Type__c
- Expense__c.Type__c
- Expense__c.Vendor_Name__c
- Expense__c.Voucher_Number__c
- Expense__c.Yearly_Installment__c
- Expense_Detail__c.Approved_Amount__c
- Expense_Detail__c.Budget_Head__c
- Expense_Detail__c.Difference__c
- Expense_Detail__c.Proposal__c
- Expense_Detail__c.Reason__c
- Expense_Detail__c.Requested_Amount__c
- Expense_Detail__c.Type__c
- Grant_Financial_Year_Rule__mdt.Start_Month__c
- Grants_Team_Response_Item__c.Display_Question__c
- Grants_Team_Response_Item__c.Section_Wise__c
- Human__c.Approval_Date__c
- Human__c.Approval_Reference__c
- Human__c.Current_Ethics_Approval_Status__c
- Human__c.Ethics_Approval_Certificate__c
- Human__c.Ethics_Approval_For_Human__c
- Human__c.Ethics_Committee_Name__c
- Human__c.Valid_Until__c
- Other_Grants__c.Application_Date__c
- Other_Grants__c.Award_Amount__c
- Other_Grants__c.Changes_In_Grants_Funding_Applications__c
- Other_Grants__c.Current_Status__c
- Other_Grants__c.I_confirm_no_changes_since_my_IA_Appl__c
- Other_Grants__c.Other_Fellowship_Grants_Declared_On__c
- Other_Grants__c.Remarks__c
- Other_Grants__c.Select_the_option_that_applies__c
- Outcome_Items__c.Completion_Status__c
- Outcome_Items__c.Duration_Days__c
- Outcome_Items__c.Full_Name__c
- Outcome_Items__c.Institution_Organisation__c
- Outcome_Items__c.Outcomes__c
- Outcome_Items__c.Sr_No__c
- Outcome_Items__c.Training_Date_From__c
- Outcome_Items__c.Training_Date_To__c
- Outcome_Items__c.Type__c
- Outcomes__c.Abstract_Description__c
- Outcomes__c.Acknowledges_Funding__c
- Outcomes__c.Activity_Title__c
- Outcomes__c.Activity_Type__c
- Outcomes__c.Article_Title__c
- Outcomes__c.Authors__c
- Outcomes__c.Authorship_Position__c
- Outcomes__c.Collaboration_Type__c
- Outcomes__c.Collaborator_Organisation__c
- Outcomes__c.Contribution_of_Collaborator__c
- Outcomes__c.Contribution_Title__c
- Outcomes__c.Contribution_Type__c
- Outcomes__c.Country__c
- Outcomes__c.DOI__c
- Outcomes__c.Filing_Date__c
- Outcomes__c.From__c
- Outcomes__c.Funding__c
- Outcomes__c.Grant_Tagged_on_EuroPMC__c
- Outcomes__c.IA_Grant_Reference_Mentioned__c
- Outcomes__c.Journal_Source_Name__c
- Outcomes__c.Link_To_Grant__c
- Outcomes__c.Media_Type__c
- Outcomes__c.Meeting_Location__c
- Outcomes__c.Meeting_Publication_Date__c
- Outcomes__c.Mentions_Awardee_Name__c
- Outcomes__c.Mentions_IA_Funding__c
- Outcomes__c.New_Collaborator_Name__c
- Outcomes__c.Number_of_People_Trained__c
- Outcomes__c.Patent_Grant_Date__c
- Outcomes__c.Patent_Status__c
- Outcomes__c.Patent_Title__c
- Outcomes__c.Peer_Reviewed__c
- Outcomes__c.Policy_Area_Topic__c
- Outcomes__c.Proposal__c
- Outcomes__c.Publication_Date__c
- Outcomes__c.Publication_Outlet_Name__c
- Outcomes__c.Publication_Type__c
- Outcomes__c.Publication_Year__c
- Outcomes__c.Publisher_Issuing_Body__c
- Outcomes__c.Role__c
- Outcomes__c.Target_Audience__c
- Outcomes__c.Title_of_the_Paper__c
- Outcomes__c.To__c
- Outcomes__c.Type__c
- Outcomes__c.URL_Link__c
- Outcomes__c.Volume_Issue_Page_Number__c
- Payments__c.Amount__c
- Payments__c.Payment_Date__c
- Payments__c.Payment_Mode__c
- Payments__c.Quarter__c
- Payments__c.Status__c
- Payments__c.UTR_Number__c
- Payments__c.Yearly_Installment__c
- Project_Milestone__c.New_End_Date__c
- Project_Milestone__c.New_Start_Date__c
- Project_Milestone__c.Project_Milestone_Status__c
- Project_Milestone__c.Service_Request_Status__c
- Project_Milestone__c.Service_Request_Status_Updated_Date__c
- Project_Milestone__c.Status__c
- Proposal__c.APA_Equipment_Total__c
- Proposal__c.APA_Equipment_Travel_WOHI_Total__c
- Proposal__c.APA_Travel_to_Meeting_Cost_Total__c
- Proposal__c.Award_Date__c
- Proposal__c.Award_Status__c
- Proposal__c.Clarification_for_Request_Discusssion__c
- Proposal__c.Complete_and_accurate__c
- Proposal__c.Do_you_agree_with_Proposed_Start_Date__c
- Proposal__c.Extended_Date__c
- Proposal__c.Extended_End_Date__c
- Proposal__c.Final_Submission_Date__c
- Proposal__c.Grant_Closing_Soon__c
- Proposal__c.Grant_End_Date_Formula__c
- Proposal__c.Grant_Start_Date_Formula__c
- Proposal__c.Grant_Status__c
- Proposal__c.Installment_Approval_Status__c
- Proposal__c.Installment_Base_Amount__c
- Proposal__c.Interest_Amount__c
- Proposal__c.Leave_Duration_in_Days__c
- Proposal__c.Outcome_Applicant_Notified_Date__c
- Proposal__c.Outcome_Notification_Review_Date__c
- Proposal__c.Outcome_Review_Date__c
- Proposal__c.Outcome_Review_Status__c
- Proposal__c.Overall_Spent_Access_Charges__c
- Proposal__c.Overall_Spent_Access_Charges_Host__c
- Proposal__c.Overall_Spent_Animal_Assoc_Cost_Host__c
- Proposal__c.Overall_Spent_Animal_Associated_Cost__c
- Proposal__c.Overall_Spent_Animal_Exp_Cost_Host__c
- Proposal__c.Overall_Spent_Animal_Experimental_Cost__c
- Proposal__c.Overall_Spent_Animal_Maint_Cost_Host__c
- Proposal__c.Overall_Spent_Animal_Maintenance_Cost__c
- Proposal__c.Overall_Spent_Animal_Purchase_Cost__c
- Proposal__c.Overall_Spent_Animal_Purchase_Cost_Host__c
- Proposal__c.Overall_Spent_Equipment__c
- Proposal__c.Overall_Spent_Equipment_Host__c
- Proposal__c.Overall_Spent_Flexible_Funding__c
- Proposal__c.Overall_Spent_Flexible_Funding_Host__c
- Proposal__c.Overall_Spent_Host_Inst_Salary_Host__c
- Proposal__c.Overall_Spent_Host_Institution_Salary__c
- Proposal__c.Overall_Spent_IA_Salary__c
- Proposal__c.Overall_Spent_IA_Salary_Host__c
- Proposal__c.Overall_Spent_Materials_and_Consumables__c
- Proposal__c.Overall_Spent_Materials_Consumables_Host__c
- Proposal__c.Overall_Spent_Miscellaneous__c
- Proposal__c.Overall_Spent_Miscellaneous_Host__c
- Proposal__c.Overall_Spent_Staff__c
- Proposal__c.Overall_Spent_Staff_Host__c
- Proposal__c.Overall_Spent_Training__c
- Proposal__c.Overall_Spent_Training_Host__c
- Proposal__c.Overall_Spent_Travel_to_Meeting__c
- Proposal__c.Overall_Spent_Travel_to_Meeting_Host__c
- Proposal__c.Overall_Spent_WOHI_Allowance__c
- Proposal__c.Overall_Spent_WOHI_Allowance_Host__c
- Proposal__c.Overall_Spent_WOHI_Period_Salary__c
- Proposal__c.Overall_Spent_WOHI_Period_Salary_Host__c
- Proposal__c.Pre_Award_Formality_Declaration_Captured__c
- Proposal__c.Proposed_End_Date__c
- Proposal__c.Proposed_Start_Date_Confirmed__c
- Proposal__c.Reason_for_Approved_Amount__c
- Proposal__c.Reason_for_Ring_Fenced_Approved_Amount__c
- Proposal__c.ReasonForRejectingYearlyInstruction__c
- Proposal__c.Requested_Date_Approval_Status__c
- Proposal__c.Total_Approved_Amount__c
- Proposal__c.Total_Released_Amount__c
- Proposal__c.Total_Remaining_Amount__c
- Proposal__c.Total_Remaining_Amount_Host__c
- Proposal__c.Total_Ring_Fenced_Approved_Amount__c
- Proposal__c.Total_Ring_Fenced_Requested_Amount__c
- Proposal__c.Total_Spent_Amount__c
- Proposal__c.Total_Spent_Amount_Host__c
- Proposal__c.Total_Transfer_Approved_Amount__c
- Proposal__c.Total_Transfer_Budget_Decision__c
- Proposal__c.Total_Transfer_Request_Amount__c
- Proposal__c.WOHI_Allowance_Total__c
- Proposal_Participant_Association__c.Added_at_Service_Request__c
- Quarter__c.Amount_In_Process__c
- Quarter__c.Amount_Released__c
- Quarter__c.Approved_Amount__c
- Quarter__c.Balance_To_Release__c
- Quarter__c.Finance_Comments__c
- Quarter__c.Financial_Status__c
- Quarter__c.Financial_Year__c
- Quarter__c.FY_Quarter__c
- Quarter__c.In_Grant_Period__c
- Quarter__c.Interest_Amount__c
- Quarter__c.Last_Paid_On__c
- Quarter__c.Period_End_Date__c
- Quarter__c.Period_Start_Date__c
- Quarter__c.Proposal__c
- Quarter__c.Quarter_Number__c
- Quarter__c.Release_Due_Date__c
- Quarter__c.Release_Status__c
- Quarter__c.Report_Decision_By__c
- Quarter__c.Report_Decision_Date__c
- Quarter__c.Report_Stage__c
- Quarter__c.Report_Stage_Host__c
- Quarter__c.Report_Status__c
- Quarter__c.Report_Status_Host__c
- Quarter__c.Report_Submitted_On__c
- Quarter__c.Report_Submitted_On_Host__c
- Quarter__c.Scheduled_Release_Amount__c
- Quarter__c.Spent_Access_Charges__c
- Quarter__c.Spent_Access_Charges_Host__c
- Quarter__c.Spent_Amount__c
- Quarter__c.Spent_Amount_Host__c
- Quarter__c.Spent_Animal_Associated_Cost__c
- Quarter__c.Spent_Animal_Associated_Cost_Host__c
- Quarter__c.Spent_Animal_Exp_Procedure_Cost_Host__c
- Quarter__c.Spent_Animal_Experimental_Cost__c
- Quarter__c.Spent_Animal_Maintenance_Cost__c
- Quarter__c.Spent_Animal_Maintenance_Cost_Host__c
- Quarter__c.Spent_Animal_Purchase_Cost__c
- Quarter__c.Spent_Animal_Purchase_Cost_Host__c
- Quarter__c.Spent_Equipment__c
- Quarter__c.Spent_Equipment_Host__c
- Quarter__c.Spent_Flexible_Funding__c
- Quarter__c.Spent_Flexible_Funding_Host__c
- Quarter__c.Spent_Host_Institution_Salary__c
- Quarter__c.Spent_Host_Institution_Salary_Host__c
- Quarter__c.Spent_IA_Salary__c
- Quarter__c.Spent_IA_Salary_Host__c
- Quarter__c.Spent_Materials_and_Consumables__c
- Quarter__c.Spent_Materials_and_Consumables_Host__c
- Quarter__c.Spent_Miscellaneous__c
- Quarter__c.Spent_Miscellaneous_Host__c
- Quarter__c.Spent_Staff__c
- Quarter__c.Spent_Staff_Host__c
- Quarter__c.Spent_Training__c
- Quarter__c.Spent_Training_Host__c
- Quarter__c.Spent_Travel_to_Meeting__c
- Quarter__c.Spent_Travel_to_Meeting_Host__c
- Quarter__c.Spent_WOHI_Allowance__c
- Quarter__c.Spent_WOHI_Allowance_Host__c
- Quarter__c.Spent_WOHI_Period_Salary__c
- Quarter__c.Spent_WOHI_Period_Salary_Host__c
- Quarter__c.Status__c
- Quarter__c.Unspent_Amount__c
- Quarter__c.Unspent_Amount_Host__c
- Quarter__c.Yearly_Installment__c
- Quarterly_Master__c.QuarterNumber__c
- Quarterly_Master__c.Quaterly_Month__c
- Reviewer_Mapping__c.Outcome_Review_Comments__c
- Reviewer_Mapping__c.Outcome_Review_Recommendation__c
- Reviewer_Mapping__c.Outcome_Review_Status__c
- Reviewer_Mapping__c.Outcome_Review_Submitted_Date__c
- Service_Request__c.Acknowledgement_Declaration__c
- Service_Request__c.Active_Grant__c
- Service_Request__c.additional_funds_required_for_change__c
- Service_Request__c.Amount_INR__c
- Service_Request__c.Any_fund_re_allocation__c
- Service_Request__c.Applicant__c
- Service_Request__c.Change_proposed_for_staff__c
- Service_Request__c.City_Town__c
- Service_Request__c.Considerations_led_for_this_institution__c
- Service_Request__c.Country__c
- Service_Request__c.Department__c
- Service_Request__c.Designation__c
- Service_Request__c.Detail_Justification_for_staff_change__c
- Service_Request__c.Details__c
- Service_Request__c.Details_of_change_requested__c
- Service_Request__c.Drop_replace_external_sponsor__c
- Service_Request__c.Enter_the_amount_required__c
- Service_Request__c.Equipment__c
- Service_Request__c.Existing_infrastructure_useful__c
- Service_Request__c.Extension_requested_From__c
- Service_Request__c.Extension_requested_To__c
- Service_Request__c.Fellowship_Closure_date__c
- Service_Request__c.From__c
- Service_Request__c.FromBudgetHead__c
- Service_Request__c.General_Request_Type__c
- Service_Request__c.Gross_monthly_salary__c
- Service_Request__c.Joined_Date__c
- Service_Request__c.Justification_for_Extension__c
- Service_Request__c.Justification_Reason__c
- Service_Request__c.Justification_the_extension_request__c
- Service_Request__c.Leave_Duration_in_Days__c
- Service_Request__c.lFellowship_Supervisor_Name_at_NHI__c
- Service_Request__c.Name_of_organization__c
- Service_Request__c.Name_of_Proposed_New_Host_institution__c
- Service_Request__c.Name_of_Sponsor_at_NHI__c
- Service_Request__c.Name_of_the_Institution_where_the_work__c
- Service_Request__c.Nature_of_Work_Type_of_Study__c
- Service_Request__c.Project_Milestone__c
- Service_Request__c.Proposed_Start_Date_in_NHI__c
- Service_Request__c.Provide_an_explanation_for_delay__c
- Service_Request__c.Reallocation_Plan_Impact__c
- Service_Request__c.Ref_No_Communication_no_of_Final_IEC__c
- Service_Request__c.Rejection_Reason__c
- Service_Request__c.Rejoin_Date__c
- Service_Request__c.Request_Type__c
- Service_Request__c.Staff_Budget__c
- Service_Request__c.State__c
- Service_Request__c.Status__c
- Service_Request__c.Support_Joining_at__c
- Service_Request__c.Target_Budget_Head_for_Reallocation__c
- Service_Request__c.To__c
- Service_Request__c.To_Budget_Head__c
- Service_Request__c.Transition_plan_of_research_activity__c
- Service_Request__c.What_is_the_change_proposed__c
- Service_Request__c.What_specific_change_is_being_proposed__c
- Service_Request__c.WOHI_Collaboration__c
- Service_Request__c.WOHI_Collaborator_Visit__c
- Service_Request__c.Work_plan_summary__c
- Staff_Budget__c.Change_Request__c
- Staff_Budget__c.End_Date__c
- Staff_Budget__c.Staff_Budget_replaced_with__c
- Staff_Budget__c.Start_Date__c
- Transfer_Funds__c.Amount_INR__c
- Transfer_Funds__c.From_Budget_Head__c
- Transfer_Funds__c.Justification__c
- Transfer_Funds__c.To_Budget_Head__c
- Transfer_Funds__c.Yearly_Installment__c
- User_Documents__c.Animals__c
- User_Documents__c.Service_Request__c
- WOHI_Collaboration__c.Any_other_remuneration_received__c
- WOHI_Collaboration__c.Change_Request__c
- WOHI_Collaboration__c.Funds_transferred_to_External_Sponsor_In__c
- WOHI_Collaboration__c.Provide_Details__c
- WOHI_Collaboration__c.Service_Request_Status__c
- WOHI_Collaboration__c.WOHI_Collaboration_Replace_With__c
- WOHI_Collaboration__c.WOHI_Status__c
- WOHI_Collaborator_Visit__c.Change_Request__c
- WOHI_Collaborator_Visit__c.Duration_in_Months__c
- WOHI_Collaborator_Visit__c.Fellow_Grantee_Joining_Back_Date__c
- WOHI_Collaborator_Visit__c.New_End_Date__c
- WOHI_Collaborator_Visit__c.New_Start_Date__c
- WOHI_Collaborator_Visit__c.Service_Request_Status__c
- WOHI_Collaborator_Visit__c.Service_Request_Status_Updated_Date__c
- WOHI_Collaborator_Visit__c.Service_Request_Status2__c
- WOHI_Collaborator_Visit__c.WOHI_Collaborator_Visit_Replaced_With__c
- WOHI_Collaborator_Visit_History__c.Changed_By__c
- WOHI_Collaborator_Visit_History__c.Changed_On__c
- WOHI_Collaborator_Visit_History__c.Field_Name__c
- WOHI_Collaborator_Visit_History__c.New_Value__c
- WOHI_Collaborator_Visit_History__c.Old_Value__c
- WOHI_Collaborator_Visit_History__c.WOHI_Collaborator_Visit__c
- Yearly_Installments__c.Active_Status__c
- Yearly_Installments__c.Additional_Amount_Total__c
- Yearly_Installments__c.Amount_Approved__c
- Yearly_Installments__c.Amount_In_Process__c
- Yearly_Installments__c.Amount_Released__c
- Yearly_Installments__c.Balance_Amount__c
- Yearly_Installments__c.Base_Installment_Amount__c
- Yearly_Installments__c.Carried_Forward_Amount__c
- Yearly_Installments__c.Due_Amount__c
- Yearly_Installments__c.Equipment_Amount__c
- Yearly_Installments__c.Full_Payment_Paid__c
- Yearly_Installments__c.Full_Payment_Released__c
- Yearly_Installments__c.Interest_Amount__c
- Yearly_Installments__c.Name__c
- Yearly_Installments__c.Payment_Status__c
- Yearly_Installments__c.Proposal__c
- Yearly_Installments__c.Quarters_Approved_Amount__c
- Yearly_Installments__c.Reason__c
- Yearly_Installments__c.Revised_Amount__c
- Yearly_Installments__c.Scheduled_Amount__c
- Yearly_Installments__c.Spent_Access_Charges__c
- Yearly_Installments__c.Spent_Access_Charges_Host__c
- Yearly_Installments__c.Spent_Amount__c
- Yearly_Installments__c.Spent_Amount_Host__c
- Yearly_Installments__c.Spent_Animal_Associated_Cost__c
- Yearly_Installments__c.Spent_Animal_Associated_Cost_Host__c
- Yearly_Installments__c.Spent_Animal_Exp_Procedure_Cost_Host__c
- Yearly_Installments__c.Spent_Animal_Experimental_Cost__c
- Yearly_Installments__c.Spent_Animal_Maintenance_Cost__c
- Yearly_Installments__c.Spent_Animal_Maintenance_Cost_Host__c
- Yearly_Installments__c.Spent_Animal_Purchase_Cost__c
- Yearly_Installments__c.Spent_Animal_Purchase_Cost_Host__c
- Yearly_Installments__c.Spent_Equipment__c
- Yearly_Installments__c.Spent_Equipment_Host__c
- Yearly_Installments__c.Spent_Flexible_Funding__c
- Yearly_Installments__c.Spent_Flexible_Funding_Host__c
- Yearly_Installments__c.Spent_Host_Institution_Salary__c
- Yearly_Installments__c.Spent_Host_Institution_Salary_Host__c
- Yearly_Installments__c.Spent_IA_Salary__c
- Yearly_Installments__c.Spent_IA_Salary_Host__c
- Yearly_Installments__c.Spent_Materials_and_Consumables__c
- Yearly_Installments__c.Spent_Materials_and_Consumables_Host__c
- Yearly_Installments__c.Spent_Miscellaneous__c
- Yearly_Installments__c.Spent_Miscellaneous_Host__c
- Yearly_Installments__c.Spent_Staff__c
- Yearly_Installments__c.Spent_Staff_Host__c
- Yearly_Installments__c.Spent_Training__c
- Yearly_Installments__c.Spent_Training_Host__c
- Yearly_Installments__c.Spent_Travel_to_Meeting__c
- Yearly_Installments__c.Spent_Travel_to_Meeting_Host__c
- Yearly_Installments__c.Spent_WOHI_Allowance__c
- Yearly_Installments__c.Spent_WOHI_Allowance_Host__c
- Yearly_Installments__c.Spent_WOHI_Period_Salary__c
- Yearly_Installments__c.Spent_WOHI_Period_Salary_Host__c
- Yearly_Installments__c.Status__c
- Yearly_Installments__c.Travel_to_Meeting_Amount__c
- Yearly_Installments__c.Unspent_Amount__c
- Yearly_Installments__c.Unspent_Amount_Host__c
- Yearly_Installments__c.WOHI_Allowance_Amount__c
- Yearly_Installments__c.Year_Number__c
- Yearly_Installments__c.Yearly_Installment_End_Date__c
- Yearly_Installments__c.Yearly_Installment_Start_Date__c
- Yearly_Schemes__c.Cycle_Type__c
- Yearly_Schemes__c.First_Installment_After__c
- Yearly_Schemes__c.Installment_Type__c

**Different (20)**

- Applicant_Host_Association__c.Status__c (DEV +2 / UAT +2 lines)
- Committee_Member_Evaluation__c.Answer__c (DEV +1 / UAT +1 lines)
- Eligibility_Check_List__c.Sort_Order__c (DEV +2 / UAT +0 lines)
- Other_Grants__c.URL__c (DEV +3 / UAT +2 lines)
- Patents__c.Status__c (DEV +5 / UAT +0 lines)
- Patents__c.URL__c (DEV +3 / UAT +2 lines)
- Proposal__c.Abstract_of_proposed_work__c (DEV +1 / UAT +1 lines)
- Proposal__c.Acronym__c (DEV +1 / UAT +1 lines)
- Proposal__c.Co_Investigator_Expertise__c (DEV +1 / UAT +1 lines)
- Proposal__c.Collaborative_Resource_Sharing__c (DEV +1 / UAT +1 lines)
- Proposal__c.Funding_Transition_Plan__c (DEV +1 / UAT +1 lines)
- Proposal__c.Interview_Stage__c (DEV +0 / UAT +6 lines)
- Proposal__c.Investigator_Time_Commitment__c (DEV +1 / UAT +1 lines)
- Proposal__c.Keywords__c (DEV +0 / UAT +1 lines)
- Proposal__c.Proposed_Start_Date__c (DEV +1 / UAT +0 lines)
- Proposal__c.Team_Structure_Management__c (DEV +0 / UAT +1 lines)
- Proposal_Participant_Association__c.Status__c (DEV +2 / UAT +2 lines)
- Publications__c.URL__c (DEV +3 / UAT +2 lines)
- User_Documents__c.Upload_Status__c (DEV +1 / UAT +0 lines)
- Yearly_Scheme_Instructions__c.Pages_Name__c (DEV +0 / UAT +25 lines)

## CustomMetadata

**Only in DEV (14)**

- DaysAfterFirstInstallment.Half_Yearly
- DaysAfterFirstInstallment.Monthly
- DaysAfterFirstInstallment.Quarterly
- DaysAfterFirstInstallment.Yearly
- Financial_Year_Rule.Default
- Grant_Financial_Year_Rule.Default
- Reminder.AssignedReminder
- Reminder.CommiteeMasterReminder
- Reminder.InProgressReminder
- Reminder.TentativeReminder
- Tracked_Field.Proposal_Proposal_Status
- Tracked_Field.Proposal_Requested_Start_Date
- Tracked_Field.WCV_EndDate
- Tracked_Field.WCV_startdate

**Different (1)**

- URL_s.React_Site_Link (DEV +1 / UAT +1 lines)

## CustomNotificationType

**Only in UAT (1)**

- Full_Application_Notification_to_Applicant

**Only in DEV (5)**

- Finance_Manager_Notification
- Finance_Officer_Notification
- NotificationForGmToChangeProposalStartdate
- Outcome_Review_Submitted
- Service_Request_Alert

## CustomObject

**Only in DEV (14)**

- Bank_Details__c
- DaysAfterFirstInstallment__mdt
- Expense__c
- Expense_Detail__c
- Grant_Financial_Year_Rule__mdt
- Outcome_Items__c
- Outcomes__c
- Payments__c
- Quarter__c
- Quarterly_Master__c
- Service_Request__c
- Transfer_Funds__c
- WOHI_Collaborator_Visit_History__c
- Yearly_Installments__c

**Different (6)**

- Account_Document__c (DEV +8 / UAT +2 lines)
- Applicant_Proposal_Association_History__c (DEV +1 / UAT +1 lines)
- Committee_Master__c (DEV +0 / UAT +5 lines)
- Equipment__c (DEV +8 / UAT +2 lines)
- Grants__c (DEV +1 / UAT +3 lines)
- Proposal_Committee_Interview_Evaluation__c (DEV +1 / UAT +1 lines)

## CustomSite

**Only in DEV (1)**

- DBT_Site

## CustomTab

**Only in UAT (1)**

- My_Eligibility_Checks

**Only in DEV (15)**

- Bank_Details__c
- Expense__c
- Expense_Detail__c
- Finance_View
- Instalments
- Monthly_Salary_Statement
- Outcome_Items__c
- Outcomes__c
- Payments__c
- Quarterly_Master__c
- Service_Request__c
- Service_Request_Approval
- Training_Budget__c
- Transfer_Funds__c
- Yearly_Installments__c

## Dashboard

**Only in UAT (1)**

- DBTReportsDashboard/hAIYNOiEoWbAUDQOsoEmfVxomHLlqE

**Only in DEV (1)**

- PrelimPeerReviewerComments/peBDZwMrtGuRUEVfLXfJXNsNFrjXfK

## DuplicateRule

**Only in DEV (1)**

- Year__c.One_record_per_Year

**Different (3)**

- Contact.Standard_Rule_for_Contacts_with_Duplicate_Leads (DEV +1 / UAT +1 lines)
- Lead.Standard_Lead_Duplicate_Rule (DEV +1 / UAT +1 lines)
- Lead.Standard_Rule_for_Leads_with_Duplicate_Contacts (DEV +1 / UAT +1 lines)

## EmailTemplate

**Only in UAT (1)**

- Collaborative_Emails/Nominee_CV_Completed_Supervisor_Email_Template

**Only in DEV (15)**

- DBT_Email_Template_Client/Applicant_Installment_Approved
- DBT_Email_Template_Client/Finance_Manager_Installment_Reviewed
- DBT_Email_Template_Client/Finance_Officer_Installment_Approved
- DBT_Email_Template_Client/Finance_Officer_Installment_ReEvaluate
- DBT_Email_Template_Client/Finance_Officer_Proposal_Awarded
- DBT_Email_Templates/Nominee_CV_Completed_Supervisor_Email_Template
- DBT_Email_Templates/Outcome_Review_Applicant_Notice
- DBT_Email_Templates/Outcome_Review_Reviewer_Invitation
- DBT_Email_Templates/Service_Request_Acknowledgement
- DBT_Email_Templates/Service_Request_Decision
- DBT_Email_Templates/Supervisor_Final_Submit_Request_Email_Template
- Remainder_Email/CMForCommitteeReviewereminder
- Remainder_Email/CMForCommitteeReviewereminderAssignment
- Remainder_Email/Rejected_Email
- Remainder_Email/Tentative_Email_Reminder

**Different (21)**

- DBT_Email_Template_Client/Inform_About_Changes (DEV +1 / UAT +2 lines)
- DBT_Email_Template_Client/X19ReviewInvitation (DEV +3 / UAT +3 lines)
- DBT_Email_Template_Client/X2_Approve_Scheme_before_publishing (DEV +1 / UAT +2 lines)
- DBT_Email_Template_Client/X28_Committee_Meeting (DEV +1 / UAT +1 lines)
- DBT_Email_Template_Client/X3_Inform_interanl_users (DEV +1 / UAT +2 lines)
- DBT_Email_Template_Client/X32_Interview_Panel_Notif (DEV +1 / UAT +2 lines)
- DBT_Email_Template_Client/X35AwardRelatedDocument (DEV +1 / UAT +2 lines)
- DBT_Email_Template_Client/X36AwardActivated (DEV +1 / UAT +2 lines)
- DBT_Email_Template_Client/X4_UserRegistration (DEV +1 / UAT +2 lines)
- DBT_Email_Template_Client/X5_PasswordReset (DEV +1 / UAT +2 lines)
- DBT_Email_Templates/Acknowledge_Email (DEV +2 / UAT +2 lines)
- DBT_Email_Templates/New_Proposal_Assignment_commitee (DEV +2 / UAT +2 lines)
- DBT_Email_Templates/Proposal_Participant_Host_Invitation (DEV +1 / UAT +6 lines)
- DBT_Email_Templates/Proposal_Submission_Confirmation (DEV +14 / UAT +18 lines)
- DBT_Email_Templates/Reopen_Section_Detail (DEV +39 / UAT +133 lines)
- DBT_Email_Templates/Section_Reopen_Email_Template (DEV +45 / UAT +161 lines)
- DBT_Email_Templates/Supervisor_Full_Submission_Email_Template (DEV +2 / UAT +2 lines)
- DBT_Email_Templates/WOHI_Collaboration_Invitation (DEV +2 / UAT +2 lines)
- unfiled$public/New_Proposal_Assignment (DEV +29 / UAT +49 lines)
- unfiled$public/OTP_Verification_Email (DEV +3 / UAT +3 lines)
- unfiled$public/SendEmailToIntlReviewer (DEV +9 / UAT +5 lines)

## FlexiPage

**Only in UAT (1)**

- CPHI_Record_Page

**Only in DEV (17)**

- Account_Document_Record_Page
- CPHE_Record_Page1
- Equipment_Record_Page
- Expense_Record_Page
- Finance_UtilityBar
- IF_Record_Page
- MC_Record_Page
- MCG_RECORD_PAGE
- Monthly_Salary_Report
- Monthly_Salary_Report1
- Outcome_Items_Record_Page
- Outcomes_Record_Page
- Payments_Record_Page
- Quarter_Record_Page
- Quarterly_Master_Record_Page
- Service_Request_Record_Page
- Yearly_Installment_Record_Page

**Different (16)**

- Additional_Partcipant_Record_Page (DEV +74 / UAT +0 lines)
- Animals_Record_Page (DEV +197 / UAT +0 lines)
- Applicant_Host_Association_Record_Page (DEV +6 / UAT +0 lines)
- Applicant_Proposal_Association_Record_Page (DEV +360 / UAT +39 lines)
- Contact_Record_Page (DEV +10 / UAT +0 lines)
- ECF_Record_Page (DEV +728 / UAT +2 lines)
- Eligibility_Check_List_Record_Page (DEV +26 / UAT +4 lines)
- Human_Record_Page (DEV +109 / UAT +3 lines)
- Interview_Evaluation_Record_Page (DEV +238 / UAT +2 lines)
- Project_Milestone_Record_Page (DEV +110 / UAT +6 lines)
- Proposal_Participant_Association_Record_Page (DEV +6 / UAT +0 lines)
- Proposal_Record_Page (DEV +1540 / UAT +12 lines)
- Reviewer_Mapping_Record_Page (DEV +141 / UAT +1 lines)
- WOHI_Collaboration_Record_Page (DEV +962 / UAT +2 lines)
- WOHI_Collaborator_Visit_Record_Page (DEV +460 / UAT +2 lines)
- Yearly_Scheme_Record_Page (DEV +316 / UAT +21 lines)

## Flow

**Only in UAT (1)**

- SendEmailToReviewerWhenReviewerSubmits

**Only in DEV (7)**

- AfterCreate_ServiceRequest
- AfterUpdateProposalCreateNotificationFor_TaskunderProposal
- Create_Case_Message_Record_on_Case_Creation
- Create_Document_Under_Account
- Create_User_Document_from_Custom_Metadata_under_APA
- RequestedApprovalProcess
- Send_Email_To_Applicant_For_Pre_Interview

**Different (9)**

- AfterInsert_Proposal (DEV +1 / UAT +1 lines)
- AfterUpdate_ProposalIdReplace_OldProposalId (DEV +1 / UAT +1 lines)
- Collaborator_Document_Creation_on_Proposal_Document (DEV +1 / UAT +1 lines)
- Contact_Registration_Confirmation_Email (DEV +2 / UAT +2 lines)
- Flow_on_Proposal_Document_Creation (DEV +1 / UAT +1 lines)
- Notification_for_Grant_Manager_If_Committee_Member_Rejects_The_Application (DEV +1 / UAT +66 lines)
- SubmitForApproval_YearlyScheme (DEV +136 / UAT +71 lines)
- Update_Proposal_Id_When_Application_Stage_is_updated_to_FULL (DEV +1 / UAT +1 lines)
- UpdateValidField_After30Min (DEV +1 / UAT +1 lines)

## FlowDefinition

**Only in UAT (1)**

- SendEmailToReviewerWhenReviewerSubmits

**Only in DEV (7)**

- AfterCreate_ServiceRequest
- AfterUpdateProposalCreateNotificationFor_TaskunderProposal
- Create_Case_Message_Record_on_Case_Creation
- Create_Document_Under_Account
- Create_User_Document_from_Custom_Metadata_under_APA
- RequestedApprovalProcess
- Send_Email_To_Applicant_For_Pre_Interview

**Different (15)**

- After_Insert_Notification_Create_Notification_Status (DEV +1 / UAT +1 lines)
- After_Update_WOHI_Wohi_Notification (DEV +1 / UAT +1 lines)
- AfterInsertApplicantProposalAssociation (DEV +1 / UAT +1 lines)
- AfterUpdate_ProposalIdReplace_OldProposalId (DEV +1 / UAT +1 lines)
- Bulk_Eligibility_Check (DEV +1 / UAT +1 lines)
- Collaborator_Document_Creation_on_Proposal_Document (DEV +1 / UAT +3 lines)
- Contact_Registration_Confirmation_Email (DEV +3 / UAT +1 lines)
- Flow_on_Proposal_Document_Creation (DEV +1 / UAT +1 lines)
- Notification_for_Grant_Manager_If_Committee_Member_Rejects_The_Application (DEV +1 / UAT +1 lines)
- Proposal_Id_Population (DEV +1 / UAT +1 lines)
- Proposal_Rejected_After_Chair_Co_Chair (DEV +1 / UAT +1 lines)
- ReviewerMappingStatusUpdateToRejected (DEV +1 / UAT +1 lines)
- SchedularFlowToUpdateProposal (DEV +1 / UAT +1 lines)
- SubmitForApproval_YearlyScheme (DEV +1 / UAT +1 lines)
- UpdateValidField_After30Min (DEV +1 / UAT +1 lines)

## GlobalValueSet

**Only in DEV (2)**

- Budget_Heads
- Transferable_Funds

## Group

**Only in DEV (2)**

- Grant_Team
- Proposal_Owner

## Layout

**Only in UAT (10)**

- Applicant_Host_Association__c-Applicant Host Association Layout
- ApprovalAlertContentDef-%5F%5FMISSING LABEL%5F%5F PropertyFile - val ApprovalAlertContentDef not found in section StandardLayouts
- Eligibility_Check_List__c-Eligibility Check List Layout
- Grants_Team_Response__c-Grants Team Response Layout
- Grants_Team_Response_Item__c-Grants Team Response Item Layout
- Interview__c-Interview Layout
- Proposal_Committee_Interview_Evaluation__c-Proposal Committee Interview Evaluation Layout
- Publications__c-Publications Layout
- Scheme_Items__c-Sub-Scheme Layout
- Section_Details__c-Section Details Master Layout

**Only in DEV (16)**

- ApprovalAlertContentDef-Approval Alert Content Definition Layout
- Bank_Details__c-Bank Details Layout
- DaysAfterFirstInstallment__mdt-DaysAfterFirst Layout
- Expense__c-Expense Layout
- Expense_Detail__c-Expense Detail Layout
- GeneratedDocument-Generated Document Layout
- Grant_Financial_Year_Rule__mdt-Grant Financial Year Rule Layout
- Outcome_Items__c-Outcome Items Layout
- Outcomes__c-Outcomes Layout
- Payments__c-Payments Layout
- Quarter__c-Quarter Layout
- Quarterly_Master__c-Quaterly Master Layout
- Service_Request__c-Service Request Layout
- Transfer_Funds__c-Transfer Funds Layout
- WOHI_Collaborator_Visit_History__c-WOHI-Collaborator Visit History Layout
- Yearly_Installments__c-Yearly Installment Layout

**Different (41)**

- Account-Account Layout (DEV +9 / UAT +5 lines)
- Additional_Partcipant__c-Additional Partcipant Layout (DEV +12 / UAT +0 lines)
- Animals__c-Animals Layout (DEV +32 / UAT +0 lines)
- Applicant_Host_Association__c-Account Contact Association Layout (DEV +4 / UAT +0 lines)
- Applicant_Proposal_Association__c-Applicant Proposal Association Layout (DEV +156 / UAT +0 lines)
- AWS_Configuration__mdt-AWS Configuration Layout (DEV +0 / UAT +2 lines)
- Case-Case Layout (DEV +48 / UAT +1 lines)
- CaseClose-Close Case Layout (DEV +24 / UAT +0 lines)
- CaseInteraction-Case Feed Layout (DEV +28 / UAT +0 lines)
- Contact-Contact Layout (DEV +30 / UAT +0 lines)
- Document_for_Account__mdt-Document for Application Layout (DEV +0 / UAT +2 lines)
- Document_for_Collaborator__mdt-Document for Collaborator Layout (DEV +35 / UAT +2 lines)
- DocumentforApplication__mdt-Document for Account Layout (DEV +0 / UAT +2 lines)
- Eligibility_Check_List__c-Eligibility Criteria Layout (DEV +1 / UAT +9 lines)
- Eligibility_Question__c-Eligibility Question Layout (DEV +44 / UAT +3 lines)
- Eligibility_Response__c-Eligibility Response Layout (DEV +20 / UAT +3 lines)
- Equipment__c-Equipment Layout (DEV +16 / UAT +0 lines)
- Event-Event Layout (DEV +0 / UAT +6 lines)
- Existing_Grants__c-Existing Grants Layout (DEV +8 / UAT +0 lines)
- Field_Master_MDT__mdt-Field Master MDT Layout (DEV +0 / UAT +2 lines)
- FlowInterview-Flow Interview Layout (DEV +0 / UAT +2 lines)
- FlowRecord-Flow Layout (DEV +0 / UAT +2 lines)
- Grants_Team_Response_Item__c-Grants Manager Response Item Layout (DEV +31 / UAT +0 lines)
- Human__c-Human Layout (DEV +28 / UAT +0 lines)
- Interview__c-Interview Evaluation Layout (DEV +12 / UAT +0 lines)
- Other_Grants__c-Other Grants Layout (DEV +40 / UAT +0 lines)
- Patents__c-Patents Layout (DEV +8 / UAT +0 lines)
- Project_Milestone__c-Project Milestone Layout (DEV +28 / UAT +0 lines)
- Proposal__c-Proposal Layout (DEV +152 / UAT +5 lines)
- Proposal_Participant_Association__c-Proposal Participant Association Layout (DEV +4 / UAT +0 lines)
- Publications__c-Publications %2F Patents Layout (DEV +8 / UAT +0 lines)
- Reminder__mdt-Reminder Layout (DEV +0 / UAT +2 lines)
- Section__mdt-Section Layout (DEV +0 / UAT +2 lines)
- Staff_Budget__c-Staff Budget Layout (DEV +32 / UAT +0 lines)
- Task-Task Layout (DEV +0 / UAT +6 lines)
- Tracked_Field__mdt-Tracked Field Layout (DEV +0 / UAT +2 lines)
- URL_s__mdt-URL%27s Layout (DEV +0 / UAT +2 lines)
- User_Documents__c-User Documents Layout (DEV +8 / UAT +0 lines)
- WOHI_Collaboration__c-WOHI-Collaboration Layout (DEV +36 / UAT +0 lines)
- WOHI_Collaborator_Visit__c-WOHI-Collaborator Visit Layout (DEV +48 / UAT +0 lines)
- Yearly_Schemes__c-Yearly Scheme Layout (DEV +16 / UAT +0 lines)

## LightningComponentBundle

**Only in DEV (12)**

- bulkCommitteeAssignment
- collaborativeBudgetRevision
- financeManagerInstallmentReview
- monthlySalaryStatement
- proposalBudgetRevisionAction
- proposalExpenseReport
- proposalExpenses
- proposalInstallments
- proposalInstallmentsTab
- sendAwardEmail
- serviceRequestApproval
- yearlyInstallmentReview

**Different (11)**

- collaborativeApplicationsLWC (DEV +69 / UAT +3 lines)
- myEligibilityChecks (DEV +212 / UAT +13 lines)
- peerEvaluationMatrix (DEV +16 / UAT +5 lines)
- proposalApplicantDetails (DEV +1 / UAT +1 lines)
- proposalApplicationForm (DEV +56 / UAT +4 lines)
- proposalApplicationFormCphiIf (DEV +26 / UAT +4 lines)
- proposalApplicationFormFull (DEV +26 / UAT +4 lines)
- proposalReviewComponent (DEV +1 / UAT +1 lines)
- rmfProposalApplicantDetails (DEV +1 / UAT +1 lines)
- rmgProposalApplicantDetails (DEV +1 / UAT +1 lines)
- rmtbProposalApplicantDetails (DEV +1 / UAT +1 lines)

## ListView

**Only in DEV (11)**

- Bank_Details__c.All
- Expense__c.All
- Expense_Detail__c.All
- Outcome_Items__c.All
- Outcomes__c.All
- Payments__c.All
- Quarterly_Master__c.All
- Service_Request__c.All
- Training_Budget__c.All
- Transfer_Funds__c.All
- Yearly_Installments__c.All

**Different (3)**

- Proposal__c.Submitted_Proposals (DEV +0 / UAT +5 lines)
- Scheme_Questionnaire__c.All (DEV +0 / UAT +2 lines)
- Yearly_Schemes__c.All (DEV +1 / UAT +0 lines)

## PermissionSet

**Only in DEV (4)**

- Collaborative_Outcome_Field_Access
- Contact_Permission_to_Guest_User
- Eligibility_Question_Role_Access
- Proposal_Application_Form_Access

**Different (1)**

- RM_Schemes_Applications_Access (DEV +2 / UAT +10 lines)

## Profile

**Only in DEV (4)**

- DBT Site Profile
- Finance Manager
- Finance Officer
- Not in use Finance Manager

**Different (34)**

- Admin (DEV +3455 / UAT +194 lines)
- Analytics Cloud Integration User (DEV +3204 / UAT +213 lines)
- Analytics Cloud Security User (DEV +3219 / UAT +38 lines)
- Anypoint Integration (DEV +3180 / UAT +33 lines)
- Applicant Member based (DEV +3199 / UAT +32 lines)
- Applicant Profile (DEV +3200 / UAT +32 lines)
- Chatter External User (DEV +3229 / UAT +52 lines)
- Chatter Free User (DEV +3229 / UAT +52 lines)
- Chatter Moderator User (DEV +3229 / UAT +52 lines)
- ContractManager (DEV +3216 / UAT +39 lines)
- CPQ Integration User (DEV +3205 / UAT +38 lines)
- Custom Customer Community Plus Login User (DEV +3200 / UAT +32 lines)
- Customer Community Plus Login User (DEV +3209 / UAT +32 lines)
- Customer Community Plus User (DEV +3209 / UAT +32 lines)
- Grant Member (DEV +3232 / UAT +53 lines)
- Grants Manager (DEV +3322 / UAT +145 lines)
- Guest License User (DEV +3179 / UAT +32 lines)
- IA Internal Reviewer (DEV +3193 / UAT +36 lines)
- IA Peer Review Team (DEV +3199 / UAT +32 lines)
- IA Screening Committee (DEV +3199 / UAT +32 lines)
- Identity User (DEV +3180 / UAT +33 lines)
- India Alliance Applicant Portal for CRC Profile (DEV +3188 / UAT +41 lines)
- India Alliance Applicant Portal Profile (DEV +3208 / UAT +41 lines)
- India Alliance Peer Reviewers Profile (DEV +3188 / UAT +41 lines)
- India Alliance Screening Committee Profile (DEV +3188 / UAT +41 lines)
- MarketingProfile (DEV +3216 / UAT +39 lines)
- Minimum Access - API Only Integrations (DEV +3175 / UAT +32 lines)
- Minimum Access - Salesforce (DEV +3176 / UAT +33 lines)
- peerreviewer Profile (DEV +3188 / UAT +41 lines)
- Read Only (DEV +3213 / UAT +36 lines)
- Sales Insights Integration User (DEV +3208 / UAT +221 lines)
- Salesforce API Only System Integrations (DEV +3182 / UAT +35 lines)
- SolutionManager (DEV +3216 / UAT +39 lines)
- Standard (DEV +3216 / UAT +39 lines)

## QuickAction

**Only in UAT (2)**

- Yearly_Schemes__c.Assign_Reviewers_2
- Yearly_Schemes__c.Clone1

**Only in DEV (1)**

- Proposal__c.Budget_Revision

**Different (2)**

- Yearly_Schemes__c.Assign_Committee_Members (DEV +1 / UAT +1 lines)
- Yearly_Schemes__c.Assign_Reviewers (DEV +1 / UAT +1 lines)

## RecordType

**Different (13)**

- Proposal__c.Career_Development_Grants_CDG (DEV +100 / UAT +9 lines)
- Proposal__c.Catalytic_Collaborative_Grants_CCG (DEV +116 / UAT +9 lines)
- Proposal__c.Clinical_and_Public_Health_Early_Career_Research_Fellowship_CPHE (DEV +100 / UAT +9 lines)
- Proposal__c.Clinical_and_Public_Health_Intermediate_Research_Fellowship_CPHI (DEV +100 / UAT +9 lines)
- Proposal__c.Early_Career_Fellowship_Basic_ECF (DEV +100 / UAT +9 lines)
- Proposal__c.Intermediate_Fellowship_Basic (DEV +100 / UAT +9 lines)
- Proposal__c.Multi_institutional_Collaborative_Grants_MCG (DEV +100 / UAT +9 lines)
- Proposal__c.RM_Fellowships_RMF (DEV +100 / UAT +9 lines)
- Proposal__c.RM_Grants_RMG (DEV +100 / UAT +9 lines)
- Proposal__c.RM_Travel_Bursaries_RMTB (DEV +100 / UAT +9 lines)
- Staff_Budget__c.Access_Charges (DEV +15 / UAT +0 lines)
- Staff_Budget__c.Materials_and_Consumables (DEV +15 / UAT +0 lines)
- Staff_Budget__c.Staff (DEV +15 / UAT +0 lines)

## Report

**Only in DEV (4)**

- DBTReports/Copy_of_MONTHLY_SALARY_STATEMENT_Ibw
- OutcomeReviewReports/Outcome_Review_Report_Initiate_gU1
- OutcomeReviewReports/Outcome_Review_Report_Proposal_RM_79n
- OutcomeReviewReports/Outcome_Reviewer_By_Reviewers_iBV

**Different (8)**

- Service_Dashboards_Reports/Average_Case_Resolution_Time_1 (DEV +1 / UAT +1 lines)
- Service_Dashboards_Reports/Average_Case_Resolution_Time_MTD (DEV +1 / UAT +1 lines)
- Service_Dashboards_Reports/Avg_Case_Resolution_Time_MTD_by_Agen (DEV +1 / UAT +1 lines)
- Service_Dashboards_Reports/Case_Resolution_Time_MTD_by_Origin (DEV +1 / UAT +1 lines)
- Service_Dashboards_Reports/Cases_Closed_MTD (DEV +1 / UAT +1 lines)
- Service_Dashboards_Reports/Cases_Closed_MTD_by_Agent (DEV +1 / UAT +1 lines)
- Service_Dashboards_Reports/Trend_of_Case_Resolution_Time (DEV +1 / UAT +1 lines)
- Service_Dashboards_Reports/Trend_of_Cases_Closed (DEV +1 / UAT +1 lines)

## ReportType

**Only in DEV (4)**

- ExpenseRT
- Proposals_and_Reviewers_Mapping
- Proposals_with_Animals_with_Animal_Associated_costs
- Reviewer_Mapping_Outcome_Reviewed

**Different (3)**

- ProposalXPCXCE (DEV +198 / UAT +13 lines)
- ProposalXReviewerMappingXReviewerMappingSection (DEV +214 / UAT +14 lines)
- ProposalXRmXPe (DEV +216 / UAT +16 lines)

## Role

**Only in UAT (9)**

- Admin
- Chief_Operating_Officer
- Data_Science_Consultant
- Grants_Lead
- IT_Manager
- Manager_HR_Operations
- Office_Executive
- Sr_Executive_Assistant
- Sr_Executive_HR

**Only in DEV (3)**

- CEO
- Finance_Consultant
- Sr_Accounts_Executive

**Different (8)**

- Accounts_Officer (DEV +1 / UAT +1 lines)
- Finance_Manager (DEV +1 / UAT +1 lines)
- Grants_Adviser (DEV +1 / UAT +1 lines)
- Grants_Manager (DEV +1 / UAT +1 lines)
- IndiaAllianceCustomerUser (DEV +2 / UAT +2 lines)
- IT_Administrator (DEV +1 / UAT +1 lines)
- ParigCustomerPersonAccount (DEV +2 / UAT +2 lines)
- Sr_Grants_Adviser (DEV +1 / UAT +1 lines)

## Settings

**Different (11)**

- Account (DEV +1 / UAT +1 lines)
- Case (DEV +3 / UAT +2 lines)
- DxGlobalTerms (DEV +1 / UAT +1 lines)
- Industries (DEV +1 / UAT +1 lines)
- IndustriesContext (DEV +3 / UAT +1 lines)
- MyDomain (DEV +1 / UAT +1 lines)
- Search (DEV +72 / UAT +0 lines)
- Security (DEV +1 / UAT +1 lines)
- Sharing (DEV +1 / UAT +0 lines)
- Territory2 (DEV +2 / UAT +2 lines)
- UserManagement (DEV +2 / UAT +2 lines)

## SharingRules

**Only in DEV (9)**

- ContextDefinitionSync
- ObjectStateActionDefinition
- ObjectStateTransitionAction
- Outcome_Items__c
- Outcomes__c
- Quarterly_Master__c
- Service_Request__c
- Transfer_Funds__c
- WOHI_Collaborator_Visit_History__c

**Different (1)**

- Contact (DEV +16 / UAT +1 lines)

## SiteDotCom

**Different (4)**

- India_Alliance_Applicant_Portal_for_CRC1.site (DEV +400 / UAT +404 lines)
- India_Alliance_Applicant_Portal1.site (DEV +398 / UAT +416 lines)
- India_Alliance_Peer_Reviewers1.site (DEV +437 / UAT +373 lines)
- India_Alliance_Screening_Committee1.site (DEV +375 / UAT +371 lines)

## Workflow

**Only in DEV (1)**

- Proposal__c

**Different (2)**

- Assigned_Reviewer__c (DEV +0 / UAT +15 lines)
- Yearly_Schemes__c (DEV +1 / UAT +0 lines)


