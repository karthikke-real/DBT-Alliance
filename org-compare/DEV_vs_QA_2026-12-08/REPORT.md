# DEV (DBTDEV) vs QA (DBT QA ORG) – RM Schemes / RMF comparison, 2026-12-08

Retrieved folders: `DEV/`, `QA/` (same package: classes, triggers, LWC, Aura, flexipages, tabs, layouts, permission sets, flows, objects, quick actions). Raw diff list: `all_diff.txt`. Data counts: `data/counts.txt`.

## 1. RM components that are IDENTICAL in DEV and QA
Apex: RMFApplicationDetailsController, RMGApplicationDetailsController, RMTBApplicationDetailsController, RMSchemesApplicationsController, RMProposalStageService, RMCommitteeEvaluationMatrixController, RMProposalCommitteeListController, RMGrantTeamResponseItemsController, RMGrantTeamResponseSummaryController, SaveRMProposalAPI, SaveRMTBOrRMGProposalAPI.
LWC: rmSchemesApplications, rmfApplicationDetails, rmgApplicationDetails, rmtbApplicationDetails, rmCommitteeEvaluationMatrix, rmGrantTeamResponseSummary, rmGrantsManagerResponseItems, rmProposalCommitteeList.

## 2. RM components that DIFFER
| Component | Difference |
|---|---|
| LWC rmf/rmg/rmtbProposalApplicantDetails (.css) | Only an overlay colour: DEV `rgba(71,79,94,.32)`, QA `rgba(15,8,12,.45)` |
| RecordTypes RM_Fellowships_RMF, RM_Grants_RMG, RM_Travel_Bursaries_RMTB | (a) a default flag flipped (line 62: DEV false, QA true); (b) QA has an extra Proposal picklist value "Eligible for Interview"; (c) DEV has `Human_Current_Ethics_Approval_Status__c` picklist values in the record types, QA does not |
| PermissionSet RM_Schemes_Applications_Access | QA grants extra classes (AddGrantTeamMembersToProposal, GrantTeamResponseItemsController, GrantTeamResponseItemsV2Controller, ProposalApplicantDetailsController, ReviewerMappingController) and the tab RM_Schemes_Application. DEV does not |

## 3. Yearly Schemes / Committee / External participants (metadata)
- Yearly_Schemes__c: DEV-only fields Flexible_Funding_Allowance__c, Travel_Costs__c; DEV-only validation rule Public_Scheme_Requires_Round_Dates; QA-only field Commitee_Deadline_Date__c; DEV-only quick action Add_R_C_Questions, QA-only quick actions Assign_Reviewers_2, Clone1; "All" list view differs (DEV has Scheme_Visibility__c column and Public filter); compact layout form-factor order swapped; flexipage Yearly_Scheme_Record_Page differs; layout differs.
- Committee_Member__c: in QA the member name/email/etc. fields (First_Name, Last_Name, Email, Mobile, Alt Mobile, Organisation, Designation, Department, Title, City, State, Country) are stored values copied from Committee Master. In DEV they are formulas reading `Committee_Master__r.*`. Email is type Email in QA, Text formula in DEV.
- Proposal_Committee__c.Commitee_Member_Name__c formula: DEV goes through Committee_Member__r.Committee_Master__r.*, QA uses Committee_Member__r.* directly.
- Committee_Master__c: QA-only field UUID__c.
- External_Participants__c: object meta same; layout differs in the layout file only.
- Grants_Team_Response__c: DEV-only GT_Member__c, Primary_GT__c; QA-only Recommended_for_Chair_Co_Chair_Stage__c.
- DEV-only objects: Peer_Reviewer_Committee_Question_Items__c, Peer_Reviewers_Committee_Questions__c (+ tab, layouts, AddRCQuestionItems class/LWC).
- DEV-only: Interview__c.Show_Interview_To_Committee_After__c; Proposal__c fields Animal_IAEC_Committee_Name__c, Human_Ethics_Committee_Name__c, Scheme_Year__c, Scheme_and_Year__c; PPA fields Old_PPA_Participant_Name__c / Old_PPA_Roles__c; several validation rules (Proposal_Committee, PPA, Proposal_Questionnaire, Scheme_Section, Grants_Team_Response).
- Layouts that differ: Committee_Master, Committee_Member, External_Participants, Grants_Team_Response(_Item), Proposal_Committee, PPA, Scheme_Items, Scheme_Reviewer, Scheme, Yearly_Scheme_Instructions, Yearly_Schemes.

## 4. Committee / API classes that DIFFER
- CommitteeEvaluationMatrixControllerV2: DEV only marks the proposal (GT_Chair_Co_Chair_Decision__c = 'Eligible for Interview' / GT_Committee_Evaluation_Response__c) and a Grants Team user moves it with a bulk button. QA moves Proposal_Status__c directly to 'Peer Review' / 'Chair/Co-Chair'.
- CommitteeMemberController and AssignCommitteeController: QA copies member fields onto Committee_Member__c (see above); DEV does not.
- CommitteeInterviewDetailsAPI: DEV also returns allCommitteeRatingSubmitted.
- InterviewProposalsByCommitteeAPI: DEV also returns committeeInviteSentAt and showToCommitteeMember.
- LWC committeeEvaluationMatrixV2.js differs. Triggers ProposalCommiteeTrigger, ProposalTrigger, InterviewTrigger, ApplicantProposalAssociationTrigger differ.
- Other changed classes: ApplicantHostInfoBasicService, CollaborativeApplicationsController, CollaborativeSponsorAPI, FinanceInstallmentsController, FinanceMgrInstallmentReviewController, GetOutcomeFormDataAPI, GetProposalDeclarationAPI, GetProposalParticipantFullAPI, GetServiceRequestByTypeAPI, GetServiceRequestHostParticipantAPI, GlobalPicklistValues, GrantApplicationSummaryAPI, GrantFundsSummaryAPI, GsrHostReportAPI, GsrQuarterAPI, Institution*API (6), PeerEvaluationMatrixControllerV2, ProposalDetailsBasicAPI, ProposalDocumentController, ProposalExpenseReportController, ProposalInstallment*, RegistrationAPI, SaveServiceRequestHostParticipantAPI, ServiceRequestApprovalController, YearlyInstallmentReviewController, additionalParticipantTriggerHandler, saveApplicantCVDetailsAPI, savePatentsPublicationsGrantsDetails (+ matching tests). Flows changed: AfterCreate_ServiceRequest, AfterUpdateProposalCreateNotificationFor_TaskunderProposal, Collaborator_Document_Creation_on_Proposal_Document, Create_User_Document_from_Custom_Metadata_under_APA, Flow_on_Proposal_Document_Creation, Send_Email_To_Applicant_For_Pre_Interview.

## 5. Present ONLY in DEV (not in QA)
API classes: EquipmentModificationRequestAPI, EquipmentStaffBudgetAPI, GrantStatementAPI, GsrYearlyQuarterAPI, OutstandingCommitmentExpensesAPI, ProposalDatesAPI, ProposalExtensionAPI, ProposalFinancialAPI, ProposalHostDeleteAPI, ProposalSpentReportAPI, SaveExtensionRequestAPI, ServiceRequestPostAPI, StaffModificationRequestAPI, WohiCollaborationByProposalAPI, WohiVisitModificationAPI, YearlyInstallmentExpensesAPI, getProposalYearlyInstallments.
Others: CommitteeRatingsCompletedHandler, AddRCQuestionItemsController, FinancePaymentReviewController, HeadWiseInstallmentService, MonthlySalaryStatementController, PaymentEmailNotifier, PreAward/PreInterview DocsSubmittedHandler, Project/Quarter jobs and notifiers, ServiceRequest*Action classes, RejoinDateReminderBatch, YearlyInstallmentInternshipRollup + ~35 test classes.
LWC: addRCQuestionItemsAction, financeManagerInstallments, financeManagerPaymentReview, monthlySalaryStatement, serviceRequest{DateChange,Extension,HostTransfer,ParticipantChange,VisitModification}View.
Triggers: ExpenseDetailHeadWiseTrigger, PaymentsEmailTrigger, ProposalClosureEmailTrigger, QuarterInternshipSpentTrigger, QuarterReportEmailTrigger. Flows: NotificationForFinanceManager, PPA_Set_Sponsor_Supervisor_Same, calculateAvgInterviewScoreOnProposal.
Present ONLY in QA: flow SendEmailToReviewerWhenReviewerSubmits; layout Proposal_Committee_Interview_Evaluation.

## 6. Data (record counts)
| Object | DEV | QA |
|---|---|---|
| Scheme__c | 5 | 3 (DEV extra: "Default", "Test Scheme") |
| Yearly_Schemes__c | 14 | 13 |
| Yearly_Scheme_Instructions__c | 169 | 302 |
| Scheme_Section__c | 20229 | 16305 |
| Scheme_Items__c | 11 | 10 |
| Scheme_Questionnaire__c | 280 | 245 |
| Scheme_Question_Items__c | 33 | 50 |
| RM_Questionnaire__c | 93 | 116 |
| Proposal_Questionnaire__c | 967 | 1052 |
| External_Participants__c | 69 | 83 |
| Committee_Master__c | 21 | 11 |
| Committee_Member__c | 142 | 81 |
| Proposal_Committee__c | 1097 | 319 |
| Scheme_Reviewer__c | 47 | 29 |
| Proposal__c | 195 | 224 |
| Proposal_Participant_Association__c | 528 | 456 |

Committee_Master: CMS-00030..32 are different people in each org (DEV ankitcommitte*, QA raju/gaurav/dhruv); QA also has CMS-00033..40 that DEV lacks; DEV has CMS-00001..18 that QA lacks.
Yearly schemes: record names (YS-xxxxx) differ between orgs, so there is no 1:1 mapping. YS-00011 is Public in DEV but Restricted in QA.
Record-by-record data comparison was not done for Questionnaire / External Participants (the counts differ and the IDs are org-specific).
