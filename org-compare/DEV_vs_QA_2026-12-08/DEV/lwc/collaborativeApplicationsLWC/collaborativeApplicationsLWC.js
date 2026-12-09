import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { refreshApex } from '@salesforce/apex';
import getMyEligibilityChecks from '@salesforce/apex/CollaborativeApplicationsController.getMyEligibilityChecks';
import markEligibleForFull from '@salesforce/apex/CollaborativeApplicationsController.markEligibleForFull';
import bulkMoveToCommitteeReview from '@salesforce/apex/CollaborativeApplicationsController.bulkMoveToCommitteeReview';
import bulkMoveToChairCoChair from '@salesforce/apex/CollaborativeApplicationsController.bulkMoveToChairCoChair';
import bulkMoveToPeerReviewFromChair from '@salesforce/apex/CollaborativeApplicationsController.bulkMoveToPeerReviewFromChair';
import bulkMoveToInterview from '@salesforce/apex/CollaborativeApplicationsController.bulkMoveToInterview';
// Interview sub-tabs / Pre-Award actions are the same server methods the Fellowship Applications tab uses.
import sendInterviewInvitationEmails from '@salesforce/apex/MyEligibilityChecksController.sendInterviewInvitationEmails';
import sendPostInterviewEligibilityEmails from '@salesforce/apex/MyEligibilityChecksController.sendPostInterviewEligibilityEmails';
import sendPreAwardTabEmails from '@salesforce/apex/CollaborativeApplicationsController.sendPreAwardTabEmails';
import emailCommitteeMembers from '@salesforce/apex/CollaborativeApplicationsController.emailCommitteeMembers';
import moveToInterviewDecision from '@salesforce/apex/CollaborativeApplicationsController.moveToInterviewDecision';
import moveToAward from '@salesforce/apex/CollaborativeApplicationsController.moveToAward';
import bulkProceedToPreAward from '@salesforce/apex/CommitteeEvaluationMatrixController.bulkProceedToPreAward';
import getAwardLetterDocumentIds from '@salesforce/apex/AwardLetterController.getAwardLetterDocumentIds';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';

// FA Eligibility sub-tabs (same sub-tabs as the Fellowship Applications > Eligibility Check screen). The proposal-level result is
// row.proposalEligibility (Proposal Eligible_For_Full__c for a Full-stage proposal); row.eligibility is MY verdict.
//   both     - eligible: the required Grants Team members said Eligible (bulk 'Move to Committee Review' lives here)
//   pending  - not eligible yet and fewer submissions than the scheme requires
//   other    - another member said Eligible, I did not
//   mine     - only my own verdict is Eligible (no other member said Eligible)
//   conflict - my own verdict is Conflict
const DEFAULT_ELIGIBILITY_SUB_TAB = 'both';
const ELIGIBILITY_SUB_TABS = [
    {
        key: 'all',
        label: 'All',
        tooltip: 'Every proposal under FA Eligibility that is assigned to me (all sub-tabs below combined).',
        test: () => true
    },
    {
        key: 'both',
        label: 'Eligible by Both GTs',
        tooltip: "Proposal Eligible_For_Full__c = 'Eligible', i.e. the required number of Grants Team members have submitted 'Eligible'. Select proposals here and click Move to Committee Review.",
        test: (r) => r.proposalEligibility === 'Eligible'
    },
    {
        key: 'pending',
        label: 'Pending GT Submissions',
        tooltip: 'Proposal is not Eligible yet and fewer Grants Team members than the scheme requires (default 2) have submitted Eligible / Not Eligible. Conflict responses are not counted.',
        test: (r) => r.proposalEligibility !== 'Eligible' && r.submittedNonConflictCount < (r.requiredResponses || 2)
    },
    {
        key: 'other',
        label: 'Eligible by Other GT',
        tooltip: "Another Grants Team member submitted 'Eligible' but my own verdict is not 'Eligible' yet.",
        test: (r) => r.eligibleFromOthers && r.eligibility !== 'Eligible'
    },
    {
        key: 'mine',
        label: 'Eligible by Me',
        tooltip: "My verdict is 'Eligible' and no other Grants Team member has said 'Eligible' yet.",
        test: (r) => r.eligibility === 'Eligible' && !r.eligibleFromOthers
    },
    {
        key: 'conflict',
        label: 'Conflict Declared by Me',
        tooltip: "My own verdict on the proposal is 'Conflict'.",
        test: (r) => r.eligibility === 'Conflict'
    }
];

const COLUMN_DEFS = [
    { key: 'proposalIdDisplay', label: 'Proposal Id', sortable: true },
    { key: 'applicantName', label: 'Applicant', sortable: true },
    { key: 'yearlyScheme', label: 'Yearly Scheme', sortable: true },
    { key: 'schemeItemName', label: 'Scheme Item', sortable: true },
    { key: 'proposalStatus', label: 'Proposal Status', sortable: true },
    { key: 'applicationStage', label: 'Application Stage', sortable: true },
    { key: 'status', label: 'Status', sortable: true },
    { key: 'eligibility', label: 'My Verdict', sortable: true },
    { key: 'assignedDateLabel', label: 'Assigned On', sortable: true },
    // { key: 'dueDateLabel', label: 'Due Date', sortable: false },
    { key: 'action', label: 'Action', sortable: false }
];

const BADGE_CLASS_BY_VALUE = {
    Approved: 'slds-badge slds-badge_success',
    Rejected: 'slds-badge slds-badge_error',
    Prelims: 'slds-badge slds-badge_purple',
    'In Review': 'slds-badge slds-badge_warning',
    Submitted: 'slds-badge slds-badge_success',
    Draft: 'slds-badge slds-badge_neutral',
    Eligible: 'slds-badge slds-badge_success',
    'Not Eligible': 'slds-badge slds-badge_error',
    Conflict: 'slds-badge slds-badge_warning',
    Full: 'slds-badge slds-badge_lightblue',
    Verified: 'slds-badge slds-badge_success',
    Returned: 'slds-badge slds-badge_error',
    'Re-Submitted': 'slds-badge slds-badge_warning',
    Return: 'slds-badge slds-badge_error',
    Assigned: 'slds-badge slds-badge_success'
};

export default class CollaborativeApplicationsLWC extends NavigationMixin(LightningElement) {
    data = [];
    isLoading = true;
    error;
    searchKey = '';
    selectedSchemeItem = '';
    selectedApplicationStage = '';
    sortBy;
    sortDirection;
    pageNumber = 1;
    pageSize = 10;
    isSchemeItemDropdownOpen = false;
    isApplicationStageDropdownOpen = false;
    activeListTab = 'assigned';
    selectedProposalIds = new Set();
    showMoveToDecisionConfirm = false;
    isMovingToDecision = false;
    showEmailCommitteeConfirm = false;
    isEmailingCommittee = false;
    isMarkingEligible = false;
    wiredResult;
    showGrantTeamResponseModal = false;
    selectedProposalIdForGrantTeamResponse;
    useV2GrantTeamResponseSummary = false;
    showCheckEligibilityModal = false;
    selectedProposalIdForCheckEligibility;
    showVerifyDocsModal = false;
    selectedProposalIdForVerifyDocs;
    showScheduleInterviewModal = false;
    selectedProposalIdForScheduleInterview;
    showBudgetRevisionModal = false;
    selectedProposalIdForBudgetRevision;
    showReviewerResponseModal = false;
    selectedProposalIdForReviewerResponse;
    showReviewerSectionResponseModal = false;
    selectedProposalIdForReviewerSectionResponse;
    hideReviewerSectionResponseDecisionPanel = false;
    reviewerSectionResponseUsesPeerEvaluation = false;
    reviewerSectionResponseSimpleFeedbackMode = false;
    reviewerSectionResponseHideSectionRows = false;
    showAssignReviewersModal = false;
    selectedProposalIdForAssignReviewers;
    showPeerEvaluationModal = false;
    selectedProposalIdForPeerEvaluation;
    showReviewerMappingModal = false;
    selectedProposalIdForReviewerMapping;
    reviewerMappingApplicationStage;
    showProposalReviewerModal = false;
    proposalReviewerInitialStatusFilter = 'PRELIM';
    showCommitteeListModal = false;
    selectedProposalIdForCommitteeList;
    showCommitteeEvaluationModal = false;
    selectedProposalIdForCommitteeEvaluation;
    committeeEvaluationChairCoChairOnly = false;
    isRefreshing = false;
    showSendEmailModal = false;
    selectedProposalIdForSendEmail;
    activeInterviewSubTab = 'scheduleInterview';
    activeEligibilitySubTab = DEFAULT_ELIGIBILITY_SUB_TAB;
    showBulkMoveCommitteeConfirm = false;
    isSavingBulkMoveCommittee = false;
    // Committee Review > bulk Move to Chair/Co-Chair
    showBulkMoveChairConfirm = false;
    isSavingBulkMoveChair = false;
    // Chair/Co-Chair > bulk Move to Peer Review
    showBulkMovePeerFromChairConfirm = false;
    isSavingBulkMovePeerFromChair = false;
    // Peer Review > bulk Move to Interview
    showBulkMoveInterviewConfirm = false;
    isSavingBulkMoveInterview = false;
    showSendInterviewConfirm = false;
    isSendingInterviewEmail = false;
    showSendPreInterviewConfirm = false;
    isSendingPreInterviewEmail = false;
    showBulkProceedToPreAwardConfirm = false;
    isSavingBulkProceedToPreAward = false;
    showSendPreAwardConfirm = false;
    isSendingPreAwardEmail = false;
    showMoveToAwardConfirm = false;
    isMovingToAward = false;
    showAssignDcmModal = false;
    selectedProposalIdForAssignDcm;
    showPanelRatingsModal = false;
    selectedProposalIdForPanelRatings;
    showInterviewHistoryModal = false;
    selectedProposalIdForInterviewHistory;
    showPreAwardDeclarationModal = false;
    selectedProposalIdForPreAwardDeclaration;
    selectedProposalEligibleForPostInterviewPreAward = false;

    connectedCallback() {
        this._handleWindowClick = () => {
            this.isSchemeItemDropdownOpen = false;
            this.isApplicationStageDropdownOpen = false;
        };
        window.addEventListener('click', this._handleWindowClick);
    }

    disconnectedCallback() {
        window.removeEventListener('click', this._handleWindowClick);
    }

    @wire(getMyEligibilityChecks)
    wiredResponses(result) {
        this.wiredResult = result;
        const { error, data } = result;
        this.isLoading = false;
        if (data) {
            this.data = data.map((row) => {
                const assigned = this.formatDateParts(row.createdDate);
                return {
                    ...row,
                    proposalSubLabel: 'Proposal',
                    yearlySchemeSubLabel: 'Yearly Scheme',
                    schemeItemNameLabel: row.schemeItemName || '—',
                    applicantNameLabel: row.applicantName || '—',
                    assignedDateLabel: assigned.date,
                    assignedTimeLabel: assigned.time,
                    dueDateLabel: row.dueDate || '—',
                    dueDateSubLabel: '',
                    proposalStatusBadgeClass: this.getBadgeClass(row.proposalStatus),
                    appStageBadgeClass: this.getBadgeClass(row.applicationStage),
                    interviewStatusLabel: row.interviewStatus || '—',
                    interviewStatusBadgeClass: this.getBadgeClass(row.interviewStatus),
                    budgetRevisionStatusLabel: row.budgetRevisionStatus || '—',
                    budgetRevisionStatusBadgeClass: this.getBadgeClass(row.budgetRevisionStatus),
                    preInterviewDocumentationVerifiedLabel: row.preInterviewDocumentationVerified || 'Pending',
                    preInterviewDocumentationVerifiedBadgeClass: this.getBadgeClass(row.preInterviewDocumentationVerified),
                    preAwardDocsVerificationStatusLabel: row.preAwardDocsVerificationStatus || 'Pending',
                    preAwardDocsVerificationStatusBadgeClass: this.getBadgeClass(row.preAwardDocsVerificationStatus),
                    dcmAssignmentStatusLabel: row.dcmAssignmentStatus || 'Pending',
                    dcmAssignmentStatusBadgeClass: this.getBadgeClass(row.dcmAssignmentStatus),
                    nonConflictedRatingLabel: row.allCommitteeRatingSubmitted === true ? 'Yes' : 'No',
                    interviewRecordStatusLabel: row.interviewRecordStatus || '—',
                    committeeAvgScoreLabel: row.committeeAvgScore === null || row.committeeAvgScore === undefined
                        ? '—'
                        : row.committeeAvgScore,
                    interviewStartDateTimeLabel: this.formatDateTimeLabel(row.interviewStartDateTime),
                    statusLabel: row.status || '—',
                    statusBadgeClass: this.getBadgeClass(row.status),
                    eligibilityLabel: row.eligibility || '—',
                    eligibilityBadgeClass: this.getBadgeClass(row.eligibility),
                    proposalEligibilityLabel: row.proposalEligibility || 'Pending',
                    gtCommitteeEvaluationResponseLabel: row.gtCommitteeEvaluationResponse || '—',
                    recommendedForInterviewLabel: row.recommendedForCommitteeReview === 'Yes' ? 'Eligible for Interview' : '—',
                    // the mark for Eligible for Peer Review is the existing 'Eligible for Interview' picklist value
                    gtChairCoChairDecisionLabel: row.gtChairCoChairDecision === 'Eligible for Interview'
                        ? 'Eligible for Peer Review'
                        : (row.gtChairCoChairDecision || '—'),
                    proposalEligibilityBadgeClass: this.getBadgeClass(row.proposalEligibility)
                };
            });
            this.error = undefined;
        } else if (error) {
            this.data = [];
            this.error = this.getErrorMessage(error);
            this.showToast('Error', this.error, 'error');
        }
    }

    getBadgeClass(value) {
        return BADGE_CLASS_BY_VALUE[value] || 'slds-badge slds-badge_neutral';
    }

    formatDateParts(isoString) {
        if (!isoString) {
            return { date: '—', time: '' };
        }
        const parsed = new Date(isoString);
        const date = parsed.toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: '2-digit' });
        const time = parsed.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
        return { date, time };
    }

    get schemeItemOptions() {
        const uniqueNames = [...new Set(this.data.map((row) => row.schemeItemName).filter(Boolean))].sort();
        return [
            { label: 'All Scheme Items', value: '' },
            ...uniqueNames.map((name) => ({ label: name, value: name }))
        ];
    }

    get applicationStageOptions() {
        const uniqueStages = [...new Set(this.data.map((row) => row.applicationStage).filter(Boolean))].sort();
        return [
            { label: 'All Application Stages', value: '' },
            ...uniqueStages.map((stage) => ({ label: stage, value: stage }))
        ];
    }

    get selectedSchemeItemLabel() {
        const match = this.schemeItemOptions.find((opt) => opt.value === this.selectedSchemeItem);
        return match ? match.label : 'All Scheme Items';
    }

    get selectedApplicationStageLabel() {
        const match = this.applicationStageOptions.find((opt) => opt.value === this.selectedApplicationStage);
        return match ? match.label : 'All Application Stages';
    }

    get schemeItemMenuOptions() {
        return this.schemeItemOptions.map((opt) => ({
            ...opt,
            itemClass: opt.value === this.selectedSchemeItem ? 'myec-dd-item myec-dd-item_selected' : 'myec-dd-item'
        }));
    }

    get applicationStageMenuOptions() {
        return this.applicationStageOptions.map((opt) => ({
            ...opt,
            itemClass:
                opt.value === this.selectedApplicationStage ? 'myec-dd-item myec-dd-item_selected' : 'myec-dd-item'
        }));
    }

    get schemeItemTriggerClass() {
        return this.isSchemeItemDropdownOpen ? 'myec-dd-trigger myec-dd-trigger_open' : 'myec-dd-trigger';
    }

    get applicationStageTriggerClass() {
        return this.isApplicationStageDropdownOpen ? 'myec-dd-trigger myec-dd-trigger_open' : 'myec-dd-trigger';
    }

    handleToggleSchemeItemDropdown(event) {
        event.stopPropagation();
        this.isApplicationStageDropdownOpen = false;
        this.isSchemeItemDropdownOpen = !this.isSchemeItemDropdownOpen;
    }

    handleToggleApplicationStageDropdown(event) {
        event.stopPropagation();
        this.isSchemeItemDropdownOpen = false;
        this.isApplicationStageDropdownOpen = !this.isApplicationStageDropdownOpen;
    }

    handleSelectSchemeItem(event) {
        event.stopPropagation();
        this.selectedSchemeItem = event.currentTarget.dataset.value;
        this.pageNumber = 1;
        this.isSchemeItemDropdownOpen = false;
    }

    handleSelectApplicationStage(event) {
        event.stopPropagation();
        this.selectedApplicationStage = event.currentTarget.dataset.value;
        this.pageNumber = 1;
        this.isApplicationStageDropdownOpen = false;
    }

    // Shared by every *TabClass getter below: the active tab keeps its solid highlight; while a
    // search is active, any OTHER tab whose own (already search-filtered) count is non-zero gets
    // a lighter "match found" highlight, so the user can see at a glance which tabs hold the
    // proposal they searched for without clicking through each one.
    tabClass(tabKey, count) {
        if (this.activeListTab === tabKey) {
            return 'myec-tab-btn myec-tab-btn_active';
        }
        if (this.searchKey && count > 0) {
            return 'myec-tab-btn myec-tab-btn_match';
        }
        return 'myec-tab-btn';
    }

    get assignedTasksTabClass() {
        return this.tabClass('assigned', this.assignedTasksCount);
    }

    get underEligibilityCheckTabClass() {
        return this.tabClass('underEligibilityCheck', this.underEligibilityCheckCount);
    }

    get eligibilityCheckedTabClass() {
        return this.tabClass('checked', this.eligibilityCheckedCount);
    }

    get inProgressTabClass() {
        return this.tabClass('inProgress', this.inProgressCount);
    }

    get interviewTabClass() {
        return this.tabClass('interview', this.interviewCount);
    }

    get awardTabClass() {
        return this.tabClass('award', this.awardCount);
    }

    get needsReviewersTabClass() {
        return this.tabClass('needsReviewers', this.needsReviewersCount);
    }

    get fullApplicationTabClass() {
        return this.tabClass('fullApplication', this.fullApplicationCount);
    }

    get peerReviewTabClass() {
        return this.tabClass('peerReview', this.peerReviewCount);
    }

    get peerShortlistingTabClass() {
        return this.tabClass('peerShortlisting', this.peerShortlistingCount);
    }

    get committeeReviewTabClass() {
        return this.tabClass('committeeReview', this.committeeReviewCount);
    }

    get assignChairCoChairTabClass() {
        return this.tabClass('assignChairCoChair', this.assignChairCoChairCount);
    }

    get peerEligibilityTabClass() {
        return this.tabClass('peerEligibility', this.peerEligibilityCount);
    }

    get assignedTasksLabel() {
        return `Assigned Schemes (${this.assignedTasksCount})`;
    }

    get underEligibilityCheckLabel() {
        return `Eligibility Check (${this.underEligibilityCheckCount})`;
    }

    get eligibilityCheckedLabel() {
        return `Prelim Review (${this.eligibilityCheckedCount})`;
    }

    get inProgressLabel() {
        return `Shortlisting (${this.inProgressCount})`;
    }

    get interviewLabel() {
        return `Interview (${this.interviewCount})`;
    }

    get awardLabel() {
        return `Award (${this.awardCount})`;
    }

    get needsReviewersLabel() {
        return `Not Eligible (${this.needsReviewersCount})`;
    }

    get fullApplicationLabel() {
        return `Full Application (${this.fullApplicationCount})`;
    }

    get peerReviewLabel() {
        return `Peer Review (${this.peerReviewCount})`;
    }

    get peerShortlistingLabel() {
        return `Peer Shortlisting (${this.peerShortlistingCount})`;
    }

    get committeeReviewLabel() {
        return `Committee Review (${this.committeeReviewCount})`;
    }

    get assignChairCoChairLabel() {
        return `Chair/Co-Chair (${this.assignChairCoChairCount})`;
    }

    get peerEligibilityLabel() {
        return `FA Eligibility (${this.peerEligibilityCount})`;
    }

    // Row-predicate methods - single source of truth for each tab's condition, used by
    // both the *Count getters (tab badge numbers) and filteredData (actual rows shown).
    isAssignedSchemeRow(row) {
        return row.proposalStatus === 'Peer_Eligibility_Check' && (row.status === 'Pending' || row.status === 'Draft');
    }

    isUnderEligibilityCheckRow(row) {
        return row.proposalStatus === 'Eligibility Check' && row.status === 'Submitted';
    }

    isPrelimReviewResultRow(row) {
        return row.proposalStatus === 'Prelim Review' && row.status === 'Submitted';
    }

    isShortlistingRow(row) {
        return row.proposalStatus === 'Shortlisting' && row.prelimReviewerEligibilityStatus === 'Submitted';
    }

    isNeedsReviewersRow(row) {
        return row.proposalStatus === 'Rejected' && row.eligibleForPrelim === 'Not Eligible';
    }

    isInterviewRow(row) {
        return row.proposalStatus === 'Interview';
    }

    // Interview tab's own sub-tabs, gated on Interview_Stage__c (row.interviewStatus) on top of
    // the Interview tab's own Proposal_Status__c = 'Interview' condition above.
    isScheduleInterviewRow(row) {
        return this.isInterviewRow(row) && row.interviewStatus === 'Schedule Interview';
    }

    // Once Pre_Interview_Documentation_Verified__c is set to 'Verified' (the "Verified" button in
    // collaborativePreInterviewDocs), the row moves out of Pre-Interview into Committee Pack below -
    // Interview_Stage__c itself is untouched by that button, so the split has to be on this flag.
    isPreInterviewRow(row) {
        return this.isInterviewRow(row) && row.interviewStatus === 'Pre-Interview'
            && row.preInterviewDocumentationVerified !== 'Verified';
    }

    // Shared base of Committee Pack and Committee Results.
    isCommitteePackBaseRow(row) {
        return this.isInterviewRow(row) && row.interviewStatus === 'Pre-Interview'
            && row.preInterviewDocumentationVerified === 'Verified';
    }

    // Committee Pack: base + not yet moved to Interview Decision (Moved_To_Interview_Decision__c = false).
    // Assigning a DCM no longer moves the row; the "Move to Interview Decision" button does.
    isCommitteePackRow(row) {
        return this.isCommitteePackBaseRow(row) && row.movedToInterviewDecision !== true;
    }

    // Committee Results (Interview Decision): base + DCM assigned + moved with the Committee Pack button.
    isCommitteeResultsRow(row) {
        return this.isCommitteePackBaseRow(row) && row.dcmAssignmentStatus === 'Assigned'
            && row.movedToInterviewDecision === true;
    }

    isPostInterviewRow(row) {
        return this.isInterviewRow(row) && row.interviewStatus === 'Post-Interview'
            && row.eligibleForPostInterviewPreAward === true;
    }

    isInterviewScheduledRow(row) {
        return this.isInterviewRow(row) && row.interviewStatus === 'Interview Scheduled';
    }

    // Pre-Award tab: like the Post-Interview sub-tab but without the Proposal_Status__c = 'Interview' condition,
    // and proposals already at Award are not listed.
    isPreAwardRow(row) {
        return row.proposalStatus !== 'Award'
            && row.interviewStatus === 'Post-Interview' && row.eligibleForPostInterviewPreAward === true;
    }

    isAwardRow(row) {
        return row.proposalStatus === 'Award';
    }

    isFullApplicationRow(row) {
        return row.proposalStatus === 'Full Application'
            && row.movedToFullStageByGrantTeamMember === true;
    }

    isPeerReviewRow(row) {
        return row.proposalStatus === 'Peer Review';
    }

    isPeerShortlistingRow(row) {
        return row.proposalStatus === 'Peer Shortlisting' && row.peerReviewerEligibilityStatus === 'Submitted';
    }

    // Collaborative Grants: Proposal_Committee__c records are created when the proposal reaches
    // Committee Review (right after FA Eligibility), so this tab shows only that status.
    isCommitteeReviewRow(row) {
        return row.proposalStatus === 'Committee Review';
    }

    // Recommended_for_Chair_Co_Chair_Stage__c is set to 'Yes' by the manual "Proceed to Assign
    // Chair/Co-Chair" decision (CommitteeEvaluationMatrixController.saveCommitteeDecision),
    // alongside the Proposal_Status__c change - checking both mirrors the isCommitteeReviewRow
    // pattern above (status + its own "Recommended" flag).
    isAssignChairCoChairRow(row) {
        return row.proposalStatus === 'Chair/Co-Chair' && row.recommendedForChairCoChairStage === 'Yes';
    }

    isPeerEligibilityRow(row) {
        return row.proposalStatus === 'Peer_Eligibility_Check' && row.status === 'Submitted';
    }

    get assignedTasksTooltip() {
        return "Proposal_Status__c = 'Peer_Eligibility_Check' AND Grants_Team_Response__c.Status__c = 'Pending' or 'Draft' (Newly Assigned Proposal, or answers saved as a draft)";
    }

    get underEligibilityCheckTooltip() {
        return "Proposal_Status__c = 'Eligibility Check' AND Grants_Team_Response__c.Status__c = 'Submitted'";
    }

    get eligibilityCheckedTooltip() {
        return "Proposal_Status__c = 'Prelim Review' AND Grants_Team_Response__c.Status__c = 'Submitted' (Waiting for Reviewers to submit their response)";
    }

    get inProgressTooltip() {
        return "Proposal_Status__c = 'Shortlisting' AND Prelim_Reviewer_Eligibility_Status__c = 'Submitted' (when both reviewers submit their response)";
    }

    get interviewTooltip() {
        return "Proposal_Status__c = 'Interview'";
    }

    get awardTooltip() {
        return "Proposal_Status__c = 'Award'";
    }

    get needsReviewersTooltip() {
        return "Proposal_Status__c = 'Rejected' AND Proposal__r.Eligible_For_Prelim__c = 'Not Eligible' (rejected at the Prelim eligibility check stage)";
    }

    get fullApplicationTooltip() {
        return "Proposal_Status__c = 'Full Application' AND Proposal__r.Moved_to_Full_Stage_By_Grant_Team_Member__c = true";
    }

    get peerReviewTooltip() {
        return "Proposal_Status__c = 'Peer Review'";
    }

    get peerShortlistingTooltip() {
        return "Proposal_Status__c = 'Peer Shortlisting' AND Proposal__r.Peer_Reviewer_Eligibility_Status__c = 'Submitted'";
    }

    get committeeReviewTooltip() {
        return "Proposal_Status__c = 'Committee Review'";
    }

    get assignChairCoChairTooltip() {
        return "Proposal_Status__c = 'Chair/Co-Chair' AND Proposal__r.Recommended_for_Chair_Co_Chair_Stage__c = 'Yes'";
    }

    get peerEligibilityTooltip() {
        return "Proposal_Status__c = 'Peer_Eligibility_Check' AND Grants_Team_Response__c.Status__c = 'Submitted'";
    }

    get assignedTasksCount() {
        return this.baseFilteredRows.filter((row) => this.isAssignedSchemeRow(row)).length;
    }

    get underEligibilityCheckCount() {
        return this.baseFilteredRows.filter((row) => this.isUnderEligibilityCheckRow(row)).length;
    }

    get eligibilityCheckedCount() {
        return this.baseFilteredRows.filter((row) => this.isPrelimReviewResultRow(row)).length;
    }

    get inProgressCount() {
        return this.baseFilteredRows.filter((row) => this.isShortlistingRow(row)).length;
    }

    get interviewCount() {
        return this.baseFilteredRows.filter((row) => this.isInterviewRow(row)).length;
    }

    get awardCount() {
        return this.baseFilteredRows.filter((row) => this.isAwardRow(row)).length;
    }

    get needsReviewersCount() {
        return this.baseFilteredRows.filter((row) => this.isNeedsReviewersRow(row)).length;
    }

    get fullApplicationCount() {
        return this.baseFilteredRows.filter((row) => this.isFullApplicationRow(row)).length;
    }

    get peerReviewCount() {
        return this.baseFilteredRows.filter((row) => this.isPeerReviewRow(row)).length;
    }

    get peerShortlistingCount() {
        return this.baseFilteredRows.filter((row) => this.isPeerShortlistingRow(row)).length;
    }

    get committeeReviewCount() {
        return this.baseFilteredRows.filter((row) => this.isCommitteeReviewRow(row)).length;
    }

    get assignChairCoChairCount() {
        return this.baseFilteredRows.filter((row) => this.isAssignChairCoChairRow(row)).length;
    }

    get peerEligibilityCount() {
        return this.baseFilteredRows.filter((row) => this.isPeerEligibilityRow(row)).length;
    }

    // Same highlight behavior as tabClass() above, but keyed off activeInterviewSubTab - the
    // Interview tab's own secondary row of sub-tabs (Schedule Interview / Pre-Interview / Post-Interview).
    interviewSubTabClass(subTabKey, count) {
        if (this.activeInterviewSubTab === subTabKey) {
            return 'myec-tab-btn myec-tab-btn_active';
        }
        if (this.searchKey && count > 0) {
            return 'myec-tab-btn myec-tab-btn_match';
        }
        return 'myec-tab-btn';
    }

    get scheduleInterviewTabClass() {
        return this.interviewSubTabClass('scheduleInterview', this.scheduleInterviewCount);
    }

    get interviewScheduledTabClass() {
        return this.interviewSubTabClass('interviewScheduled', this.interviewScheduledCount);
    }

    get preInterviewTabClass() {
        return this.interviewSubTabClass('preInterview', this.preInterviewCount);
    }

    get committeePackTabClass() {
        return this.interviewSubTabClass('committeePack', this.committeePackCount);
    }

    get committeeResultsTabClass() {
        return this.interviewSubTabClass('committeeResults', this.committeeResultsCount);
    }

    get preAwardTabClass() {
        return this.tabClass('preAward', this.preAwardCount);
    }

    get scheduleInterviewLabel() {
        return `Schedule Interview (${this.scheduleInterviewCount})`;
    }

    get interviewScheduledLabel() {
        return `Interview Scheduled (${this.interviewScheduledCount})`;
    }

    get preInterviewLabel() {
        return `Pre-Interview (${this.preInterviewCount})`;
    }

    get committeePackLabel() {
        return `Committee Pack (${this.committeePackCount})`;
    }

    get committeeResultsLabel() {
        return `Interview Decision (${this.committeeResultsCount})`;
    }

    get preAwardLabel() {
        return `Pre-Award (${this.preAwardCount})`;
    }

    get scheduleInterviewTooltip() {
        return "Proposal_Status__c = 'Interview' AND Interview_Stage__c = 'Schedule Interview'";
    }

    get interviewScheduledTooltip() {
        return "Proposal_Status__c = 'Interview' AND Interview_Stage__c = 'Interview Scheduled'";
    }

    get preInterviewTooltip() {
        return "Proposal_Status__c = 'Interview' AND Interview_Stage__c = 'Pre-Interview' AND Pre_Interview_Documentation_Verified__c != 'Verified'";
    }

    get committeePackTooltip() {
        return "Proposal_Status__c = 'Interview' AND Interview_Stage__c = 'Pre-Interview' AND Pre_Interview_Documentation_Verified__c = 'Verified' AND Moved_To_Interview_Decision__c = false";
    }

    get committeeResultsTooltip() {
        return "Proposal_Status__c = 'Interview' AND Interview_Stage__c = 'Pre-Interview' AND Pre_Interview_Documentation_Verified__c = 'Verified' AND DCM_Assignment_Status__c = 'Assigned' AND Moved_To_Interview_Decision__c = true";
    }

    get preAwardTooltip() {
        return "Proposal_Status__c != 'Award' AND Interview_Stage__c = 'Post-Interview' AND Eligible_For_Post_Interview_Pre_Award__c = 'Approved'";
    }

    get interviewRows() {
        return this.baseFilteredRows.filter((row) => this.isInterviewRow(row));
    }

    get scheduleInterviewCount() {
        return this.interviewRows.filter((row) => this.isScheduleInterviewRow(row)).length;
    }

    get interviewScheduledCount() {
        return this.interviewRows.filter((row) => this.isInterviewScheduledRow(row)).length;
    }

    get preInterviewCount() {
        return this.interviewRows.filter((row) => this.isPreInterviewRow(row)).length;
    }

    get committeePackCount() {
        return this.interviewRows.filter((row) => this.isCommitteePackRow(row)).length;
    }

    get committeeResultsCount() {
        return this.interviewRows.filter((row) => this.isCommitteeResultsRow(row)).length;
    }

    get preAwardCount() {
        return this.baseFilteredRows.filter((row) => this.isPreAwardRow(row)).length;
    }

    // ---- FA Eligibility sub-tabs + bulk "Move to Committee Review" ----
    get eligibilitySubTabs() {
        const rows = this.baseFilteredRows.filter((row) => this.isPeerEligibilityRow(row));
        return ELIGIBILITY_SUB_TABS.map((tab) => {
            const count = rows.filter(tab.test).length;
            const active = this.activeEligibilitySubTab === tab.key;
            return {
                key: tab.key,
                tooltip: tab.tooltip,
                label: `${tab.label} (${count})`,
                className: active
                    ? 'myec-tab-btn myec-tab-btn_active'
                    : this.searchKey && count > 0 ? 'myec-tab-btn myec-tab-btn_match' : 'myec-tab-btn'
            };
        });
    }

    handleSelectEligibilitySubTab(event) {
        this.activeEligibilitySubTab = event.currentTarget.dataset.subtab;
        this.pageNumber = 1;
        this.selectedProposalIds = new Set();
    }

    // Eligible by Both GTs: rows get a checkbox and the Move to Committee Review button.
    get isEligibleByBothSubTab() {
        return this.activeListTab === 'peerEligibility' && this.activeEligibilitySubTab === 'both';
    }

    // ---- Committee Review: bulk "Move to Chair/Co-Chair" ----
    // The Committee Evaluation screen's "Eligible for Chair/Co-Chair" only marks the proposal; this button moves the marked ones.
    get committeeReviewBulkHelp() {
        return "Only proposals marked Eligible for Chair/Co-Chair (via the Committee Evaluation button) can be selected. On click, updates Proposal_Status__c = 'Chair/Co-Chair' for every selected proposal.";
    }

    get showGtCommitteeResponseColumn() {
        return this.isCommitteeReviewTab;
    }

    // ---- Chair/Co-Chair: bulk "Move to Peer Review" ----
    // The Chair/Co-Chair Evaluation screen's "Eligible for Peer Review" only marks the proposal; this button moves the marked ones.
    get chairBulkHelp() {
        return "Only proposals marked Eligible for Peer Review (via the Chair/Co-Chair Evaluation button) can be selected. On click, updates Proposal_Status__c = 'Peer Review' for every selected proposal.";
    }

    get showGtChairDecisionColumn() {
        return this.isAssignChairCoChairTab;
    }

    // ---- Peer Review: bulk "Move to Interview" ----
    // The Peer Evaluation screen's "Eligible for Interview" only marks the proposal; this button moves the marked ones.
    get peerBulkHelp() {
        return "Only proposals marked Eligible for Interview (via the Reviewer Response / Peer Evaluation screen) can be selected. On click, updates Proposal_Status__c = 'Interview' and Interview_Stage__c = 'Schedule Interview' for every selected proposal.";
    }

    get showPeerDecisionColumn() {
        return this.isPeerReviewTab;
    }

    get bulkMoveInterviewLabel() {
        return `Move to Interview (${this.selectedProposalCount})`;
    }

    get isBulkMoveInterviewDisabled() {
        return this.isSavingBulkMoveInterview || this.selectedProposalCount === 0;
    }

    get bulkMoveInterviewConfirmMessage() {
        return `You are about to move ${this.selectedProposalCount} selected proposal(s) to the Interview stage (Schedule Interview).`;
    }

    handleBulkMoveInterview() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showBulkMoveInterviewConfirm = true;
    }

    handleCancelBulkMoveInterviewConfirm() {
        if (this.isSavingBulkMoveInterview) {
            return;
        }
        this.showBulkMoveInterviewConfirm = false;
    }

    async handleConfirmBulkMoveInterview() {
        if (this.selectedProposalIds.size === 0) {
            this.showBulkMoveInterviewConfirm = false;
            return;
        }
        this.isSavingBulkMoveInterview = true;
        try {
            const result = await bulkMoveToInterview({ proposalIds: Array.from(this.selectedProposalIds) });
            if (result.movedCount > 0) {
                this.showToast('Success', `${result.movedCount} proposal(s) moved to Interview stage.`, 'success');
            }
            if (result.errors && result.errors.length) {
                this.showToast('Some proposals were not moved', result.errors.join(' | '), 'warning');
            }
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSavingBulkMoveInterview = false;
            this.showBulkMoveInterviewConfirm = false;
        }
    }

    get bulkMovePeerFromChairLabel() {
        return `Move to Peer Review (${this.selectedProposalCount})`;
    }

    get isBulkMovePeerFromChairDisabled() {
        return this.isSavingBulkMovePeerFromChair || this.selectedProposalCount === 0;
    }

    get bulkMovePeerFromChairConfirmMessage() {
        return `You are about to move ${this.selectedProposalCount} selected proposal(s) to the Peer Review stage.`;
    }

    handleBulkMovePeerFromChair() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showBulkMovePeerFromChairConfirm = true;
    }

    handleCancelBulkMovePeerFromChairConfirm() {
        if (this.isSavingBulkMovePeerFromChair) {
            return;
        }
        this.showBulkMovePeerFromChairConfirm = false;
    }

    async handleConfirmBulkMovePeerFromChair() {
        if (this.selectedProposalIds.size === 0) {
            this.showBulkMovePeerFromChairConfirm = false;
            return;
        }
        this.isSavingBulkMovePeerFromChair = true;
        try {
            const result = await bulkMoveToPeerReviewFromChair({ proposalIds: Array.from(this.selectedProposalIds) });
            if (result.movedCount > 0) {
                this.showToast('Success', `${result.movedCount} proposal(s) moved to Peer Review stage.`, 'success');
            }
            if (result.errors && result.errors.length) {
                this.showToast('Some proposals were not moved', result.errors.join(' | '), 'warning');
            }
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSavingBulkMovePeerFromChair = false;
            this.showBulkMovePeerFromChairConfirm = false;
        }
    }

    get bulkMoveChairLabel() {
        return `Move to Chair/Co-Chair (${this.selectedProposalCount})`;
    }

    get isBulkMoveChairDisabled() {
        return this.isSavingBulkMoveChair || this.selectedProposalCount === 0;
    }

    get bulkMoveChairConfirmMessage() {
        return `You are about to move ${this.selectedProposalCount} selected proposal(s) to the Chair/Co-Chair stage.`;
    }

    handleBulkMoveChair() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showBulkMoveChairConfirm = true;
    }

    handleCancelBulkMoveChairConfirm() {
        if (this.isSavingBulkMoveChair) {
            return;
        }
        this.showBulkMoveChairConfirm = false;
    }

    async handleConfirmBulkMoveChair() {
        if (this.selectedProposalIds.size === 0) {
            this.showBulkMoveChairConfirm = false;
            return;
        }
        this.isSavingBulkMoveChair = true;
        try {
            const result = await bulkMoveToChairCoChair({ proposalIds: Array.from(this.selectedProposalIds) });
            if (result.movedCount > 0) {
                this.showToast('Success', `${result.movedCount} proposal(s) moved to Chair/Co-Chair stage.`, 'success');
            }
            if (result.errors && result.errors.length) {
                this.showToast('Some proposals were not moved', result.errors.join(' | '), 'warning');
            }
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSavingBulkMoveChair = false;
            this.showBulkMoveChairConfirm = false;
        }
    }

    get bulkMoveCommitteeLabel() {
        return `Move to Committee Review (${this.selectedProposalCount})`;
    }

    get isBulkMoveCommitteeDisabled() {
        return this.isSavingBulkMoveCommittee || this.selectedProposalCount === 0;
    }

    get bulkMoveCommitteeHelp() {
        return "Proposal_Status__c = 'Peer_Eligibility_Check' AND Eligible_For_Full__c = 'Eligible' (required Grants Team members said Eligible). "
            + 'Only a Grants Team member of the proposal without a conflict can move it. The move is manual - nothing moves by itself any more.';
    }

    get bulkMoveCommitteeConfirmMessage() {
        return `You are about to move ${this.selectedProposalCount} selected proposal(s) to Committee Review. The committee members will be assigned automatically.`;
    }

    handleBulkMoveCommittee() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showBulkMoveCommitteeConfirm = true;
    }

    handleCancelBulkMoveCommitteeConfirm() {
        if (this.isSavingBulkMoveCommittee) {
            return;
        }
        this.showBulkMoveCommitteeConfirm = false;
    }

    async handleConfirmBulkMoveCommittee() {
        if (this.selectedProposalIds.size === 0) {
            this.showBulkMoveCommitteeConfirm = false;
            return;
        }
        this.isSavingBulkMoveCommittee = true;
        try {
            const result = await bulkMoveToCommitteeReview({ proposalIds: Array.from(this.selectedProposalIds) });
            const errors = result.errors || [];
            if (result.movedCount > 0) {
                this.showToast('Success', `${result.movedCount} proposal(s) moved to Committee Review.`, 'success');
            }
            if (errors.length > 0) {
                this.showToast('Some proposals were not moved', errors.slice(0, 3).join(' | '), result.movedCount > 0 ? 'warning' : 'error');
            }
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSavingBulkMoveCommittee = false;
            this.showBulkMoveCommitteeConfirm = false;
        }
    }

    // "Check Eligibility" pop-up opens in peer mode (answers read-only) on the Eligible by Both GTs / Eligible by Me sub-tabs.
    get showSubTabCheckEligibilityButton() {
        return this.activeListTab === 'peerEligibility'
            && (this.activeEligibilitySubTab === 'both' || this.activeEligibilitySubTab === 'mine');
    }

    // Move to Committee Review in the Check Eligibility pop-up footer: only for a proposal already Eligible, same rules as the bulk button.
    get canMoveToCommitteeFromModal() {
        if (!this.isPeerEligibilityTab || !this.selectedProposalIdForCheckEligibility) {
            return false;
        }
        const row = (this.data || []).find((r) => r.proposalId === this.selectedProposalIdForCheckEligibility);
        // every Grants Team member has submitted and MY verdict is Eligible (the other members' verdicts do not matter);
        // on Eligible by Both GTs the proposal is already officially Eligible, so the button is available there as well
        if (!row || !this.isPeerEligibilityRow(row) || row.eligibility === 'Conflict') {
            return false;
        }
        return row.proposalEligibility === 'Eligible' || (row.allMembersSubmitted === true && row.eligibility === 'Eligible');
    }

    handleSelectInterviewSubTab(event) {
        this.activeInterviewSubTab = event.currentTarget.dataset.subtab;
        this.pageNumber = 1;
        this.selectedProposalIds = new Set();
        // Committee Results: show the highest Committee Avg. Score (Rating 1) on top by default.
        // (Committee Pack no longer has a Ranking column, so this no longer applies there.)
        if (this.activeInterviewSubTab === 'committeeResults') {
            this.sortBy = 'rating';
            this.sortDirection = 'asc';
        }
    }

    // true when the interview happened on an earlier day than today (a proposal with no interview date is never "past")
    isInterviewDatePast(interviewStartDateTime) {
        if (!interviewStartDateTime) {
            return false;
        }
        const startOfToday = new Date();
        startOfToday.setHours(0, 0, 0, 0);
        return new Date(interviewStartDateTime) < startOfToday;
    }

    get isSelectAllChecked() {
        const selectable = this.selectableRows;
        return selectable.length > 0 && selectable.every((row) => this.selectedProposalIds.has(row.proposalId));
    }

    handleToggleSelectAll(event) {
        const checked = event.target.checked;
        const updated = new Set(this.selectedProposalIds);
        this.selectableRows.forEach((row) => {
            if (checked) {
                updated.add(row.proposalId);
            } else {
                updated.delete(row.proposalId);
            }
        });
        this.selectedProposalIds = updated;
    }

    // Interview tab -> "Interview Scheduled" sub-tab: rows get a checkbox + a Send Email toolbar button.
    get isInterviewScheduledSubTab() {
        return this.activeListTab === 'interview' && this.activeInterviewSubTab === 'interviewScheduled';
    }

    // Post-Interview and Pre-Award only - Pre-Interview and Committee Pack don't show this column.
    get showEligibleForPostInterviewPreAwardColumn() {
        return this.isPostInterviewSubTab || this.isPreAwardTab || this.isCommitteePackSubTab || this.isCommitteeResultsSubTab;
    }

    get showBudgetRevisionStatusColumn() {
        return this.isPostInterviewSubTab || this.isPreAwardTab;
    }

    // Interview Stage + Eligible for Post-Interview/Pre-Award columns: shown on every Interview
    // sub-tab, and on Pre-Award (same columns as the Post-Interview sub-tab).
    get showInterviewStageColumn() {
        return this.isInterviewTab || this.isPreAwardTab;
    }

    get isCommitteePackSubTab() {
        return this.activeListTab === 'interview' && this.activeInterviewSubTab === 'committeePack';
    }

    get isCommitteeResultsSubTab() {
        return this.activeListTab === 'interview' && this.activeInterviewSubTab === 'committeeResults';
    }

    // DCM Assignment Status / Committee Avg. Score / Interview Date-Time columns - shown on both
    // Committee Pack and Committee Results. Ranking is Committee Results only (see isCommitteeResultsSubTab
    // checks around its own column/td), and Committee Pack also drops Pre-Interview Docs Status.
    get showCommitteePackOrResultsColumns() {
        return this.isCommitteePackSubTab || this.isCommitteeResultsSubTab;
    }

    get showPreInterviewDocVerificationColumn() {
        return this.isCommitteePackSubTab || this.isPreInterviewSubTab;
    }

    get showPreAwardDocsVerificationStatusColumn() {
        return this.isPreAwardTab;
    }

    // Interview tab -> "Pre-Interview" sub-tab: same row-checkbox + Send Email pattern as
    // Interview Scheduled, but the actual send is not implemented yet (stub, per instruction).
    get isPreInterviewSubTab() {
        return this.activeListTab === 'interview' && this.activeInterviewSubTab === 'preInterview';
    }

    get isPreAwardTab() {
        return this.activeListTab === 'preAward';
    }

    get preAwardBulkHelp() {
        return "Pre Award Email is enabled when a ticked proposal has Budget Revision Status = 'Submitted' and Pre-Award Docs Status is not 'Verified'.";
    }

    // Interview > Pre-Interview sub-tab (mirrors MyEligibilityChecksController.sendPostInterviewEligibilityEmails)
    get preInterviewCheckboxHelp() {
        return "Checkbox enabled only when Eligible_For_Post_Interview_Pre_Award__c = 'Approved'. Tick the proposals to include when you click Send Email.";
    }

    get sendPreInterviewEmailTooltip() {
        return "Enabled once at least one proposal is selected. For every selected proposal with Proposal_Status__c = 'Interview', "
            + "Interview_Stage__c = 'Pre-Interview' and Eligible_For_Post_Interview_Pre_Award__c = 'Approved', updates: "
            + "Interview_Stage__c = 'Post-Interview' and Invited_For_Post_Interview_Award__c = true, then creates the applicant notification "
            + "and emails the applicant that the proposal is Eligible for Post-Interview/Pre-Award. Other selected proposals are skipped.";
    }

    // Interview > Interview Scheduled sub-tab (mirrors MyEligibilityChecksController.sendInterviewInvitationEmails)
    get interviewScheduledCheckboxHelp() {
        return "Tick the proposals to include when you click Send Email. Every proposal in this list can be selected; "
            + "only those still at Proposal_Status__c = 'Interview' and Interview_Stage__c = 'Interview Scheduled' are processed.";
    }

    get sendInterviewEmailTooltip() {
        return "Enabled once at least one proposal is selected. For every selected proposal with Proposal_Status__c = 'Interview' and "
            + "Interview_Stage__c = 'Interview Scheduled', updates: Interview_Stage__c = 'Pre-Interview' and Interview_Invitation_Sent__c = true, "
            + "then creates the applicant notification and emails the applicant the interview invitation. Other selected proposals are skipped.";
    }

    // Interview > Committee Results sub-tab (mirrors CommitteeEvaluationMatrixController.bulkProceedToPreAward)
    get committeeResultsCheckboxHelp() {
        return "Checkbox enabled only when Eligible_For_Post_Interview_Pre_Award__c = 'Approved' (the Pre-Award Eligibility column). "
            + "Tick the proposals to include when you click Proceed to Pre-Award.";
    }

    get bulkProceedToPreAwardTooltip() {
        return "Enabled once at least one proposal is selected. On click, updates Interview_Stage__c = 'Post-Interview' "
            + "for every selected proposal. No other field is changed and no email is sent.";
    }

    get sendInterviewEmailLabel() {
        return `Send Email (${this.selectedProposalCount})`;
    }

    get isSendInterviewEmailDisabled() {
        return this.isSendingInterviewEmail || this.selectedProposalCount === 0;
    }

    get sendInterviewConfirmMessage() {
        return `You are about to send the interview invitation email for ${this.selectedProposalCount} selected proposal(s). They will then be moved to Pre-Interview.`;
    }

    // Send Email button: only opens the confirmation modal - nothing is sent until it is confirmed.
    handleSendInterviewEmail() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showSendInterviewConfirm = true;
    }

    handleCancelSendInterviewConfirm() {
        if (this.isSendingInterviewEmail) {
            return;
        }
        this.showSendInterviewConfirm = false;
    }

    async handleConfirmSendInterviewEmail() {
        if (this.selectedProposalIds.size === 0) {
            this.showSendInterviewConfirm = false;
            return;
        }
        this.isSendingInterviewEmail = true;
        try {
            const count = await sendInterviewInvitationEmails({ proposalIds: Array.from(this.selectedProposalIds) });
            this.showToast('Success', `Interview invitation sent for ${count} proposal(s); moved to Pre-Interview.`, 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSendingInterviewEmail = false;
            this.showSendInterviewConfirm = false;
        }
    }

    get sendPreInterviewEmailLabel() {
        return `Send Email (${this.selectedProposalCount})`;
    }

    get isSendPreInterviewEmailDisabled() {
        return this.isSendingPreInterviewEmail || this.selectedProposalCount === 0;
    }

    get sendPreInterviewConfirmMessage() {
        return `You are about to notify ${this.selectedProposalCount} selected applicant(s) that their proposal is Eligible for Post-Interview/Pre-Award.`;
    }

    // Send Email button: only opens the confirmation modal - nothing is sent until it is confirmed.
    handleSendPreInterviewEmail() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showSendPreInterviewConfirm = true;
    }

    handleCancelSendPreInterviewConfirm() {
        if (this.isSendingPreInterviewEmail) {
            return;
        }
        this.showSendPreInterviewConfirm = false;
    }

    async handleConfirmSendPreInterviewEmail() {
        if (this.selectedProposalIds.size === 0) {
            this.showSendPreInterviewConfirm = false;
            return;
        }
        this.isSendingPreInterviewEmail = true;
        try {
            const count = await sendPostInterviewEligibilityEmails({ proposalIds: Array.from(this.selectedProposalIds) });
            this.showToast('Success', `Eligibility email sent for ${count} proposal(s).`, 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSendingPreInterviewEmail = false;
            this.showSendPreInterviewConfirm = false;
        }
    }

    get bulkProceedToPreAwardLabel() {
        return `Proceed to Pre-Award (${this.selectedProposalCount})`;
    }

    get isBulkProceedToPreAwardDisabled() {
        return this.isSavingBulkProceedToPreAward || this.selectedProposalCount === 0;
    }

    get bulkProceedToPreAwardConfirmMessage() {
        return `You are about to move ${this.selectedProposalCount} selected proposal(s) to the Post-Interview stage.`;
    }

    handleBulkProceedToPreAward() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showBulkProceedToPreAwardConfirm = true;
    }

    handleCancelBulkProceedToPreAwardConfirm() {
        if (this.isSavingBulkProceedToPreAward) {
            return;
        }
        this.showBulkProceedToPreAwardConfirm = false;
    }

    // Committee Results -> bulk "Proceed to Pre-Award": only sets Interview_Stage__c = 'Post-Interview'.
    // Only proposals already Approved (Pre-Award Eligibility) are selectable, per the checkbox gate.
    async handleConfirmBulkProceedToPreAward() {
        if (this.selectedProposalIds.size === 0) {
            this.showBulkProceedToPreAwardConfirm = false;
            return;
        }
        this.isSavingBulkProceedToPreAward = true;
        try {
            const count = await bulkProceedToPreAward({ proposalIds: Array.from(this.selectedProposalIds) });
            this.showToast('Success', `${count} proposal(s) moved to Post-Interview stage.`, 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSavingBulkProceedToPreAward = false;
            this.showBulkProceedToPreAwardConfirm = false;
        }
    }

    // Pre-Award tab: the two buttons act on different subsets of the ticked proposals, and each button shows (and
    // acts on) only the ticked proposals that meet its own condition.
    //   Pre Award Email: Budget Revision Status = 'Submitted' AND Pre-Award Docs Status != 'Verified'
    //   Move to Award:   Budget Revision Status = 'Submitted' AND Pre-Award Docs Status = 'Verified' (and not already at Award)
    get selectedPreAwardRows() {
        return (this.data || []).filter((row) => this.selectedProposalIds.has(row.proposalId));
    }

    get preAwardEmailIds() {
        return this.selectedPreAwardRows
            .filter((row) => row.budgetRevisionStatus === 'Submitted' && row.preAwardDocsVerificationStatus !== 'Verified')
            .map((row) => row.proposalId);
    }

    // Committee Pack -> Email to Committee Member (any ticked proposal; the server skips ones with no Upcoming interview)
    get emailCommitteeIds() {
        return (this.data || []).filter((row) => this.selectedProposalIds.has(row.proposalId)).map((row) => row.proposalId);
    }

    get isEmailCommitteeDisabled() {
        return this.isEmailingCommittee || this.emailCommitteeIds.length === 0;
    }

    get emailCommitteeLabel() {
        return `Email to Committee Member (${this.emailCommitteeIds.length})`;
    }

    get emailCommitteeHelp() {
        return "Emails the Interview Schedule details to all committee members of the ticked proposals' Upcoming interviews.";
    }

    get emailCommitteeConfirmMessage() {
        return `You are about to email the committee members of ${this.emailCommitteeIds.length} selected proposal(s) their interview schedule.`;
    }

    handleEmailCommittee() {
        if (!this.isEmailCommitteeDisabled) {
            this.showEmailCommitteeConfirm = true;
        }
    }

    handleCancelEmailCommitteeConfirm() {
        if (!this.isEmailingCommittee) {
            this.showEmailCommitteeConfirm = false;
        }
    }

    async handleConfirmEmailCommittee() {
        const ids = this.emailCommitteeIds;
        if (ids.length === 0) {
            this.showEmailCommitteeConfirm = false;
            return;
        }
        this.isEmailingCommittee = true;
        try {
            const message = await emailCommitteeMembers({ proposalIds: ids });
            this.showToast('Success', message, 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isEmailingCommittee = false;
            this.showEmailCommitteeConfirm = false;
        }
    }

    // Committee Pack -> Move to Interview Decision
    get moveToDecisionIds() {
        return (this.data || [])
            .filter((row) => this.selectedProposalIds.has(row.proposalId) && row.dcmAssignmentStatus === 'Assigned'
                && row.movedToInterviewDecision !== true)
            .map((row) => row.proposalId);
    }

    get isMoveToDecisionDisabled() {
        return this.isMovingToDecision || this.moveToDecisionIds.length === 0;
    }

    get moveToDecisionLabel() {
        return `Move to Interview Decision (${this.moveToDecisionIds.length})`;
    }

    get moveToDecisionHelp() {
        return "Enabled when a ticked proposal has its DCM assigned. Moves those proposals from Committee Pack to Interview Decision.";
    }

    get moveToDecisionConfirmMessage() {
        return `You are about to move ${this.moveToDecisionIds.length} selected proposal(s) to Interview Decision.`;
    }

    handleMoveToDecision() {
        if (!this.isMoveToDecisionDisabled) {
            this.showMoveToDecisionConfirm = true;
        }
    }

    handleCancelMoveToDecisionConfirm() {
        if (!this.isMovingToDecision) {
            this.showMoveToDecisionConfirm = false;
        }
    }

    async handleConfirmMoveToDecision() {
        const ids = this.moveToDecisionIds;
        if (ids.length === 0) {
            this.showMoveToDecisionConfirm = false;
            return;
        }
        this.isMovingToDecision = true;
        try {
            const count = await moveToInterviewDecision({ proposalIds: ids });
            this.showToast('Success', `${count} proposal(s) moved to Interview Decision.`, 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isMovingToDecision = false;
            this.showMoveToDecisionConfirm = false;
        }
    }

    get moveToAwardIds() {
        return this.selectedPreAwardRows
            .filter((row) => row.budgetRevisionStatus === 'Submitted' && row.preAwardDocsVerificationStatus === 'Verified'
                && row.proposalStatus !== 'Award')
            .map((row) => row.proposalId);
    }

    get sendPreAwardEmailLabel() {
        return `Pre Award Email (${this.preAwardEmailIds.length})`;
    }

    get isSendPreAwardEmailDisabled() {
        return this.isSendingPreAwardEmail || this.preAwardEmailIds.length === 0;
    }

    get isMoveToAwardDisabled() {
        return this.isMovingToAward || this.moveToAwardIds.length === 0;
    }

    get moveToAwardLabel() {
        return `Move to Award (${this.moveToAwardIds.length})`;
    }

    get moveToAwardHelp() {
        return "Enabled when a ticked proposal has Budget Revision Status = 'Submitted' and Pre-Award Docs Status = 'Verified' and is not already at Award. "
            + "Moves those proposals to Award and emails the applicant that the Pre-Award documents are verified.";
    }

    get moveToAwardConfirmMessage() {
        return `You are about to move ${this.moveToAwardIds.length} selected proposal(s) to Award and email the applicant(s) that the Pre-Award documents are verified.`;
    }

    handleMoveToAward() {
        if (this.isMoveToAwardDisabled) {
            return;
        }
        this.showMoveToAwardConfirm = true;
    }

    handleCancelMoveToAwardConfirm() {
        if (this.isMovingToAward) {
            return;
        }
        this.showMoveToAwardConfirm = false;
    }

    async handleConfirmMoveToAward() {
        const ids = this.moveToAwardIds;
        if (ids.length === 0) {
            this.showMoveToAwardConfirm = false;
            return;
        }
        this.isMovingToAward = true;
        try {
            const count = await moveToAward({ proposalIds: ids });
            this.showToast('Success', `${count} proposal(s) moved to Award. The applicant(s) will be emailed.`, 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isMovingToAward = false;
            this.showMoveToAwardConfirm = false;
        }
    }

    get sendPreAwardConfirmMessage() {
        return `You are about to notify ${this.preAwardEmailIds.length} selected applicant(s) that their proposal is Eligible for Post-Interview/Pre-Award.`;
    }

    // Pre-Award tab -> Pre Award Email: sends the email + notification without changing the proposal's status
    // (CollaborativeApplicationsController.sendPreAwardTabEmails).
    handleSendPreAwardEmail() {
        if (this.preAwardEmailIds.length === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.showSendPreAwardConfirm = true;
    }

    handleCancelSendPreAwardConfirm() {
        if (this.isSendingPreAwardEmail) {
            return;
        }
        this.showSendPreAwardConfirm = false;
    }

    async handleConfirmSendPreAwardEmail() {
        const ids = this.preAwardEmailIds;
        if (ids.length === 0) {
            this.showSendPreAwardConfirm = false;
            return;
        }
        this.isSendingPreAwardEmail = true;
        try {
            const count = await sendPreAwardTabEmails({ proposalIds: ids });
            this.showToast('Success', `Eligibility email sent for ${count} proposal(s).`, 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSendingPreAwardEmail = false;
            this.showSendPreAwardConfirm = false;
        }
    }

    // Verify Docs / Pre-Interview Details only apply once Pre-Interview (or later) is underway -
    // not needed yet on the Schedule Interview sub-tab.
    get isPostInterviewSubTab() {
        return this.isInterviewTab && this.activeInterviewSubTab === 'postInterview';
    }

    // All Interviews: Committee Pack sub-tab only.
    get showAllInterviewsButton() {
        return this.isInterviewTab && this.activeInterviewSubTab === 'committeePack';
    }

    // Pre-Interview Details: Pre-Interview sub-tab only - Post-Interview has its own direct
    // "Eligible for Pre-Award" button and Committee Pack its own direct "Panel Ratings" button,
    // neither of which goes through this popup.
    get showPreInterviewDetailsButton() {
        return this.isInterviewTab && this.activeInterviewSubTab === 'preInterview';
    }

    // Schedule Interview is hidden on the Interview Scheduled, Pre-Interview, Committee Pack and
    // Committee Results sub-tabs. (Interview Scheduled only offers Open, plus the bulk Send Email button.)
    get showScheduleInterviewButton() {
        return this.activeInterviewSubTab !== 'interviewScheduled'
            && this.activeInterviewSubTab !== 'preInterview'
            && this.activeInterviewSubTab !== 'committeePack'
            && this.activeInterviewSubTab !== 'committeeResults';
    }

    handleOpenAssignDcm(event) {
        this.selectedProposalIdForAssignDcm = event.currentTarget.dataset.proposalId;
        this.showAssignDcmModal = true;
    }

    handleCloseAssignDcm() {
        this.showAssignDcmModal = false;
        this.selectedProposalIdForAssignDcm = undefined;
    }

    // Post-Interview sub-tab -> "Pre-Award Declaration": read-only view of the applicant's
    // Pre-Award Formalities submissions (preAwardDeclarationView).
    handleOpenPanelRatings(event) {
        this.selectedProposalIdForPanelRatings = event.currentTarget.dataset.proposalId;
        this.showPanelRatingsModal = true;
    }

    // A decision (Approved / Waitlisted / Reject) was saved in the Panel Ratings popup: close it and
    // reload the list (Approved moves the proposal to Post-Interview).
    async handlePanelDecisionSaved() {
        this.handleClosePanelRatings();
        await refreshApex(this.wiredResult);
    }

    handleClosePanelRatings() {
        this.showPanelRatingsModal = false;
        this.selectedProposalIdForPanelRatings = undefined;
    }

    // Schedule Interview sub-tab -> "All Interviews": every Interview__c scheduled for this
    // proposal (reschedules insert a new row rather than editing the old one).
    handleOpenInterviewHistory(event) {
        this.selectedProposalIdForInterviewHistory = event.currentTarget.dataset.proposalId;
        this.showInterviewHistoryModal = true;
    }

    // An interview was scheduled, rescheduled or cancelled inside the All Interviews popup.
    handleInterviewChange() {
        refreshApex(this.wiredResult);
    }

    handleCloseInterviewHistory() {
        this.showInterviewHistoryModal = false;
        this.selectedProposalIdForInterviewHistory = undefined;
    }

    handleOpenPreAwardDeclaration(event) {
        this.selectedProposalIdForPreAwardDeclaration = event.currentTarget.dataset.proposalId;
        this.showPreAwardDeclarationModal = true;
    }

    // "Verified" was clicked in the Pre-Award Declaration popup: reload the list so Pre-Award Docs Status (and the Proceed to
    // Pre-Award readiness) shows Verified without a manual refresh. The popup stays open.
    async handlePreAwardDocsVerified() {
        await refreshApex(this.wiredResult);
    }

    handleClosePreAwardDeclaration() {
        this.showPreAwardDeclarationModal = false;
        this.selectedProposalIdForPreAwardDeclaration = undefined;
    }

    formatDateTimeLabel(isoString) {
        const parts = this.formatDateParts(isoString);
        return parts.date === '—' ? '—' : `${parts.date} ${parts.time}`;
    }

    get showRowCheckbox() {
        return this.isInProgressTab || this.isInterviewScheduledSubTab || this.isPreInterviewSubTab
            || this.isCommitteePackSubTab || this.isCommitteeResultsSubTab || this.isPreAwardTab
            || this.isEligibleByBothSubTab || this.isCommitteeReviewTab || this.isAssignChairCoChairTab
            || this.isPeerReviewTab;
    }

    // Header "select all" - only the selectable (non-disabled) rows on the current page.
    get selectableRows() {
        return this.showRowCheckbox ? this.paginatedData.filter((row) => !row.isCheckboxDisabled) : [];
    }

    get checkboxHoverText() {
        if (this.isEligibleByBothSubTab) {
            return this.bulkMoveCommitteeHelp;
        }
        if (this.isCommitteeReviewTab) {
            return this.committeeReviewBulkHelp;
        }
        if (this.isAssignChairCoChairTab) {
            return this.chairBulkHelp;
        }
        if (this.isPeerReviewTab) {
            return this.peerBulkHelp;
        }
        if (this.isCommitteePackSubTab) {
            return 'Tick proposals to email their committee members, or (once the DCM is assigned) to move them to Interview Decision.';
        }
        if (this.isCommitteeResultsSubTab) {
            return this.committeeResultsCheckboxHelp;
        }
        if (this.isInterviewScheduledSubTab) {
            return this.interviewScheduledCheckboxHelp;
        }
        if (this.isPreInterviewSubTab) {
            return this.preInterviewCheckboxHelp;
        }
        if (this.isPreAwardTab) {
            return this.preAwardBulkHelp;
        }
        return null;
    }

    // Pre-Interview Docs Verification: the same screen as before ("Verify Docs"), now on the Pre-Interview sub-tab.
    handleOpenPreInterviewDetails(event) {
        this.selectedProposalEligibleForPostInterviewPreAward =
            event.currentTarget.dataset.eligiblePostInterviewPreAward === 'true';
        this.handleOpenVerifyDocs(event);
    }

    handleSelectListTab(event) {
        this.activeListTab = event.currentTarget.dataset.tab;
        this.activeInterviewSubTab = 'scheduleInterview';
        this.activeEligibilitySubTab = DEFAULT_ELIGIBILITY_SUB_TAB;
        this.pageNumber = 1;
        this.selectedProposalIds = new Set();
    }

    get baseFilteredRows() {
        let rows = this.data;

        if (this.selectedSchemeItem) {
            rows = rows.filter((row) => row.schemeItemName === this.selectedSchemeItem);
        }

        if (this.selectedApplicationStage) {
            rows = rows.filter((row) => row.applicationStage === this.selectedApplicationStage);
        }

        if (!this.searchKey) {
            return rows;
        }
        const key = this.searchKey.toLowerCase();
        return rows.filter((row) =>
            (row.proposalIdDisplay || '').toLowerCase().includes(key) ||
            (row.applicantName || '').toLowerCase().includes(key) ||
            (row.proposalStatus || '').toLowerCase().includes(key) ||
            (row.yearlyScheme || '').toLowerCase().includes(key) ||
            (row.schemeItemName || '').toLowerCase().includes(key) ||
            (row.applicationStage || '').toLowerCase().includes(key) ||
            (row.status || '').toLowerCase().includes(key) ||
            (row.eligibility || '').toLowerCase().includes(key)
        );
    }

    get filteredData() {
        if (this.activeListTab === 'underEligibilityCheck') {
            return this.baseFilteredRows.filter((row) => this.isUnderEligibilityCheckRow(row));
        }
        if (this.activeListTab === 'checked') {
            return this.baseFilteredRows.filter((row) => this.isPrelimReviewResultRow(row));
        }
        if (this.activeListTab === 'inProgress') {
            return this.baseFilteredRows.filter((row) => this.isShortlistingRow(row));
        }
        if (this.activeListTab === 'interview') {
            if (this.activeInterviewSubTab === 'interviewScheduled') {
                return this.interviewRows.filter((row) => this.isInterviewScheduledRow(row));
            }
            if (this.activeInterviewSubTab === 'preInterview') {
                return this.interviewRows.filter((row) => this.isPreInterviewRow(row));
            }
            if (this.activeInterviewSubTab === 'committeePack') {
                return this.interviewRows.filter((row) => this.isCommitteePackRow(row));
            }
            if (this.activeInterviewSubTab === 'committeeResults') {
                const rows = this.interviewRows.filter((row) => this.isCommitteeResultsRow(row));
                // Same ranking rule as Committee Pack: rank by Committee Avg. Score descending.
                // Ranking is given only to proposals whose Non-Conflicted Rating is Yes.
                const ranked = rows.filter((row) => row.allCommitteeRatingSubmitted === true).sort((a, b) => {
                    const aScore = a.committeeAvgScore;
                    const bScore = b.committeeAvgScore;
                    if (aScore === null || aScore === undefined) return 1;
                    if (bScore === null || bScore === undefined) return -1;
                    return bScore - aScore;
                });
                const rankByProposalId = new Map();
                ranked.forEach((row, index) => rankByProposalId.set(row.proposalId, index + 1));
                return rows.map((row) => ({
                    ...row,
                    rating: row.allCommitteeRatingSubmitted === true ? rankByProposalId.get(row.proposalId) : undefined
                }));
            }
            if (this.activeInterviewSubTab === 'postInterview') {
                return this.interviewRows.filter((row) => this.isPostInterviewRow(row));
            }
            return this.interviewRows.filter((row) => this.isScheduleInterviewRow(row));
        }
        if (this.activeListTab === 'preAward') {
            return this.baseFilteredRows.filter((row) => this.isPreAwardRow(row));
        }
        if (this.activeListTab === 'award') {
            return this.baseFilteredRows.filter((row) => this.isAwardRow(row));
        }
        if (this.activeListTab === 'needsReviewers') {
            return this.baseFilteredRows.filter((row) => this.isNeedsReviewersRow(row));
        }
        if (this.activeListTab === 'fullApplication') {
            return this.baseFilteredRows.filter((row) => this.isFullApplicationRow(row));
        }
        if (this.activeListTab === 'peerReview') {
            return this.baseFilteredRows.filter((row) => this.isPeerReviewRow(row));
        }
        if (this.activeListTab === 'peerShortlisting') {
            return this.baseFilteredRows.filter((row) => this.isPeerShortlistingRow(row));
        }
        if (this.activeListTab === 'committeeReview') {
            return this.baseFilteredRows.filter((row) => this.isCommitteeReviewRow(row));
        }
        if (this.activeListTab === 'assignChairCoChair') {
            return this.baseFilteredRows.filter((row) => this.isAssignChairCoChairRow(row));
        }
        if (this.activeListTab === 'peerEligibility') {
            const subTab = ELIGIBILITY_SUB_TABS.find((tab) => tab.key === this.activeEligibilitySubTab) || ELIGIBILITY_SUB_TABS[0];
            return this.baseFilteredRows.filter((row) => this.isPeerEligibilityRow(row) && subTab.test(row));
        }
        return this.baseFilteredRows.filter((row) => this.isAssignedSchemeRow(row));
    }

    get sortedData() {
        const data = [...this.filteredData];
        if (!this.sortBy) {
            return data;
        }
        const direction = this.sortDirection === 'asc' ? 1 : -1;
        if (this.isCommitteeResultsSubTab && this.sortBy === 'rating') {
            // Non-Conflicted Rating = Yes first (by rank), then the rest by Committee Avg. Score.
            data.sort((a, b) => {
                const aYes = a.allCommitteeRatingSubmitted === true;
                const bYes = b.allCommitteeRatingSubmitted === true;
                if (aYes !== bYes) return aYes ? -1 : 1;
                if (aYes) return ((a.rating ?? 0) - (b.rating ?? 0)) * direction;
                return (b.committeeAvgScore ?? -Infinity) - (a.committeeAvgScore ?? -Infinity);
            });
            return data;
        }
        data.sort((a, b) => {
            const aVal = a[this.sortBy] ?? '';
            const bVal = b[this.sortBy] ?? '';
            if (aVal < bVal) return -1 * direction;
            if (aVal > bVal) return 1 * direction;
            return 0;
        });
        return data;
    }

    get paginatedData() {
        const start = (this.pageNumber - 1) * this.pageSize;
        const page = this.sortedData.slice(start, start + this.pageSize);
        const isPrelimReviewTab = this.activeListTab === 'checked';
        const isInProgress = this.activeListTab === 'inProgress';
        // Same row-selection rules as the Fellowship tab: only rows that can take the bulk action are selectable.
        return page.map((row) => {
            const isCheckboxDisabled = (this.isPreInterviewSubTab && row.eligibleForPostInterviewPreAward !== true)
                || (this.isCommitteeResultsSubTab && row.eligibleForPostInterviewPreAward !== true)
                || (this.isPreAwardTab && row.budgetRevisionStatus !== 'Submitted')
                // Committee Review: only proposals already marked Eligible for Chair/Co-Chair can be moved
                || (this.isCommitteeReviewTab && row.recommendedForChairCoChairStage !== 'Yes')
                // Chair/Co-Chair: only proposals already marked Eligible for Peer Review can be moved
                || (this.isAssignChairCoChairTab && row.gtChairCoChairDecision !== 'Eligible for Interview')
                // Peer Review: only proposals already marked Eligible for Interview can be moved
                || (this.isPeerReviewTab && row.recommendedForCommitteeReview !== 'Yes');
            return {
                ...row,
                // Committee Pack: no DCM can be assigned once the interview date has passed
                assignDcmDisabled: this.isInterviewDatePast(row.interviewStartDateTime),
                assignDcmTitle: this.isInterviewDatePast(row.interviewStartDateTime)
                    ? 'The interview date has already passed, so a DCM can no longer be assigned.'
                    : 'Assign DCM',
                ratingLabel: row.rating ? '#' + row.rating : '—',
                ratingBadgeClass: row.rating === 1 ? 'myec-rating-badge myec-rating-badge_top' : 'myec-rating-badge',
                displayEligibilityLabel: isPrelimReviewTab ? row.proposalEligibilityLabel : row.eligibilityLabel,
                displayEligibilityBadgeClass: isPrelimReviewTab
                    ? row.proposalEligibilityBadgeClass
                    : row.eligibilityBadgeClass,
                isCheckboxDisabled,
                isSelected: (isInProgress || this.showRowCheckbox) && !isCheckboxDisabled
                    ? this.selectedProposalIds.has(row.proposalId)
                    : false
            };
        });
    }

    get isInProgressTab() {
        return this.activeListTab === 'inProgress';
    }

    get isNeedsReviewersTab() {
        return this.activeListTab === 'needsReviewers';
    }

    get isFullApplicationTab() {
        return this.activeListTab === 'fullApplication';
    }

    // Both Shortlisting and Needs Reviewer Assignment key off Proposal__r.Eligible_For_Prelim__c,
    // so both show the extra Official Eligibility column alongside My Verdict.
    get isUnderEligibilityCheckTab() {
        return this.activeListTab === 'underEligibilityCheck';
    }

    get showOfficialEligibilityExtraColumn() {
        return this.isInProgressTab || this.isNeedsReviewersTab || this.isUnderEligibilityCheckTab;
    }

    get isPeerEligibilityTab() {
        return this.activeListTab === 'peerEligibility';
    }

    get isPeerReviewTab() {
        return this.activeListTab === 'peerReview';
    }

    get showReviewerSectionResponseButton() {
        return this.isPeerReviewTab || this.isPrelimReviewTab;
    }

    get isPeerShortlistingTab() {
        return this.activeListTab === 'peerShortlisting';
    }

    get isCommitteeReviewTab() {
        return this.activeListTab === 'committeeReview';
    }

    // Reviewer Response (c-peer-evaluation-matrix) button - Peer Shortlisting only. Removed
    // from Committee Review per request.
    get showPeerEvaluationButton() {
        return this.isPeerShortlistingTab;
    }

    get isAssignChairCoChairTab() {
        return this.activeListTab === 'assignChairCoChair';
    }

    get showCommitteeListButton() {
        return false;
    }

    // Same Proposal Committee modal as the Assign Chair/Co-Chair tab's "Committee" button.
    get showCommitteeMembersButton() {
        return this.isCommitteeReviewTab;
    }

    get showCommitteeEvaluationButton() {
        return this.isCommitteeReviewTab || this.isAssignChairCoChairTab;
    }

    get committeeEvaluationButtonLabel() {
        return this.isAssignChairCoChairTab ? 'Chair/Co-Chair Evaluation' : 'Committee Evaluation';
    }

    get showGrantTeamResponseButton() {
        return this.isPrelimReviewTab || this.isUnderEligibilityCheckTab || this.isPeerEligibilityTab || this.isPeerReviewTab
            || this.isNeedsReviewersTab;
    }

    get showReviewerResponseListButton() {
        // Hidden on both Prelim Review and Peer Review per request - Reviewer Response 2
        // (reviewerRatingMatrix / peerEvaluationMatrix) now covers both tabs, with Reviewer
        // Type/Status shown alongside each reviewer.
        return false;
    }

    get showAssignReviewersButton() {
        return this.isPrelimReviewTab || this.isPeerReviewTab;
    }

    get showProposalReviewerButton() {
        return this.isPrelimReviewTab || this.isPeerReviewTab;
    }

    get selectedProposalCount() {
        return this.selectedProposalIds.size;
    }

    get hasSelectedProposals() {
        return this.selectedProposalCount > 0;
    }

    get markEligibleLabel() {
        return `Mark Eligible for Full (${this.selectedProposalCount})`;
    }

    handleRefresh() {
        // Full browser reload (not just the wired data) per instruction.
        window.location.reload();
    }

    handleToggleRowSelect(event) {
        const proposalId = event.currentTarget.dataset.proposalId;
        const isChecked = event.target.checked;
        const updated = new Set(this.selectedProposalIds);
        if (isChecked) {
            updated.add(proposalId);
        } else {
            updated.delete(proposalId);
        }
        this.selectedProposalIds = updated;
    }

    async handleMarkEligibleForFull() {
        if (this.selectedProposalIds.size === 0) {
            this.showToast('Error', 'Select at least one proposal.', 'error');
            return;
        }
        this.isMarkingEligible = true;
        try {
            await markEligibleForFull({ proposalIds: Array.from(this.selectedProposalIds) });
            this.showToast('Success', 'Selected proposals marked Eligible for Full.', 'success');
            this.selectedProposalIds = new Set();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isMarkingEligible = false;
        }
    }

    get totalRecords() {
        return this.filteredData.length;
    }

    get totalPages() {
        return Math.ceil(this.totalRecords / this.pageSize) || 1;
    }

    get showingFrom() {
        return this.totalRecords === 0 ? 0 : (this.pageNumber - 1) * this.pageSize + 1;
    }

    get showingTo() {
        return Math.min(this.pageNumber * this.pageSize, this.totalRecords);
    }

    get noData() {
        return !this.isLoading && !this.error && this.data.length === 0;
    }

    get hasData() {
        return !this.isLoading && !this.error && this.data.length > 0;
    }

    get countLabel() {
        return `${this.totalRecords}`;
    }

    get isPrelimReviewTab() {
        return this.activeListTab === 'checked';
    }

    get isAssignedTab() {
        return this.activeListTab === 'assigned';
    }

    get showYearlySchemeColumn() {
        return false;
    }

    get showSchemeItemColumn() {
        return false;
    }

    // Status and My Verdict are hidden for now on these tabs (remove this getter's condition to bring them back).
    get hideStatusAndVerdictColumns() {
        return this.isCommitteeReviewTab || this.isPeerShortlistingTab || this.isPeerReviewTab;
    }

    get showStatusColumn() {
        return !this.isAssignedTab && !this.isInterviewTab && !this.isPreAwardTab && !this.isAwardTab && !this.hideStatusAndVerdictColumns;
    }

    get showEligibilityColumn() {
        return !this.isAssignedTab && !this.isFullApplicationTab && !this.isInterviewTab && !this.isPreAwardTab && !this.isAwardTab
            && !this.hideStatusAndVerdictColumns;
    }

    get isInterviewTab() {
        return this.activeListTab === 'interview';
    }

    get isAwardTab() {
        return this.activeListTab === 'award';
    }

    get columnMeta() {
        const isPrelimReviewTab = this.isPrelimReviewTab;
        const showOfficialEligibilityExtraColumn = this.showOfficialEligibilityExtraColumn;
        let defs = [];
        COLUMN_DEFS.forEach((col) => {
            if (this.showInterviewStageColumn) {
                if (col.key === 'proposalStatus') {
                    defs.push(col, { key: 'interviewStatus', label: 'Interview Stage', sortable: true });
                    if (this.isInterviewScheduledSubTab) {
                        defs.push({ key: 'interviewStartDateTime', label: 'Interview Start Date & Time', sortable: true });
                        defs.push({ key: 'interviewRecordStatus', label: 'Status', sortable: true });
                    }
                    if (this.showPreInterviewDocVerificationColumn) {
                        defs.push({ key: 'preInterviewDocumentationVerified', label: 'Pre-Interview Docs Status', sortable: true });
                    }
                    if (this.showCommitteePackOrResultsColumns) {
                        defs.push({ key: 'dcmAssignmentStatus', label: 'DCM Assignment Status', sortable: true });
                    }
                    if (this.showEligibleForPostInterviewPreAwardColumn) {
                        defs.push({ key: 'eligibleForPostInterviewPreAward', label: 'Pre-Award Eligibility', sortable: false });
                    }
                    if (this.isCommitteeResultsSubTab) {
                        defs.push({ key: 'allCommitteeRatingSubmitted', label: 'Non-Conflicted Rating', sortable: true });
                    }
                    if (this.showBudgetRevisionStatusColumn) {
                        defs.push({ key: 'budgetRevisionStatus', label: 'Budget Revision Status', sortable: true });
                    }
                    if (this.showPreAwardDocsVerificationStatusColumn) {
                        defs.push({ key: 'preAwardDocsVerificationStatus', label: 'Pre-Award Docs Status', sortable: true });
                    }
                    if (this.showCommitteePackOrResultsColumns) {
                        defs.push({ key: 'committeeAvgScore', label: 'Committee Avg. Score', sortable: true });
                        if (this.isCommitteeResultsSubTab) {
                            defs.push({ key: 'rating', label: 'Ranking', sortable: true });
                        }
                        defs.push({ key: 'interviewStartDateTime', label: 'Interview Date/Time', sortable: true });
                    }
                    return;
                }
                if (col.key === 'status' || col.key === 'eligibility') {
                    return;
                }
            }
            if (col.key === 'status') {
                defs.push(col);
                if (isPrelimReviewTab) {
                    defs.push({ key: 'eligibility', label: 'My Verdict', sortable: true });
                }
                return;
            }
            if (col.key === 'eligibility') {
                if (isPrelimReviewTab) {
                    defs.push({ key: 'proposalEligibility', label: 'Official Eligibility', sortable: true });
                    return;
                }
                defs.push(col);
                if (showOfficialEligibilityExtraColumn) {
                    defs.push({ key: 'proposalEligibility', label: 'Official Eligibility', sortable: true });
                }
                if (this.showPeerDecisionColumn) {
                    defs.push({ key: 'recommendedForCommitteeReview', label: 'Eligible for Interview', sortable: true });
                }
                if (this.showGtChairDecisionColumn) {
                    defs.push({ key: 'gtChairCoChairDecision', label: 'GT Chair/Co-Chair Decision', sortable: true });
                }
                if (this.showGtCommitteeResponseColumn) {
                    defs.push({ key: 'gtCommitteeEvaluationResponse', label: 'GT Committee Evaluation Response', sortable: true });
                }
                return;
            }
            defs.push(col);
        });
        const hiddenKeys = ['yearlyScheme', 'schemeItemName'];
        if (this.isAssignedTab || this.isAwardTab) {
            hiddenKeys.push('status', 'eligibility');
        }
        if (this.isFullApplicationTab) {
            hiddenKeys.push('eligibility');
        }
        if (this.hideStatusAndVerdictColumns) {
            hiddenKeys.push('status', 'eligibility');
        }
        defs = defs.filter((col) => !hiddenKeys.includes(col.key));
        return defs.map((col) => {
            const key = col.key;
            const label = col.label;
            const isActive = col.sortable && this.sortBy === key;
            return {
                ...col,
                key,
                label,
                thClass: 'eligibility-th' + (col.sortable ? ' eligibility-th_sortable' : ''),
                sortIconName: isActive && this.sortDirection === 'desc' ? 'utility:arrowdown' : 'utility:arrowup',
                sortIconClass: 'eligibility-sort-icon' + (isActive ? ' eligibility-sort-icon_active' : '')
            };
        });
    }

    get pageNumbers() {
        const pages = [];
        for (let i = 1; i <= this.totalPages; i++) {
            pages.push({
                value: i,
                variant: i === this.pageNumber ? 'brand' : 'neutral'
            });
        }
        return pages;
    }

    handleSearch(event) {
        this.searchKey = event.target.value;
        this.pageNumber = 1;
    }

    handleSort(event) {
        const key = event.currentTarget.dataset.key;
        if (this.sortBy === key) {
            this.sortDirection = this.sortDirection === 'asc' ? 'desc' : 'asc';
        } else {
            this.sortBy = key;
            this.sortDirection = 'asc';
        }
    }

    handlePreviousPage() {
        if (this.pageNumber > 1) {
            this.pageNumber--;
        }
    }

    handleNextPage() {
        if (this.pageNumber < this.totalPages) {
            this.pageNumber++;
        }
    }

    handleFirstPage() {
        this.pageNumber = 1;
    }

    handleLastPage() {
        this.pageNumber = this.totalPages;
    }

    handlePageSelect(event) {
        this.pageNumber = parseInt(event.target.name, 10);
    }

    handleOpenClick(event) {
        this.openCollaborativeApplicationForm(event.currentTarget.dataset.proposalId);
    }

    handleOpenGrantTeamResponse(event) {
        this.selectedProposalIdForGrantTeamResponse = event.currentTarget.dataset.proposalId;
        // Peer Review tab uses the new section/Sort_Order__c-aware v2 summary component; every
        // other tab (Prelim Review, Eligibility Check, FA Eligibility, Not Eligible) keeps the
        // original flat-list summary for now.
        this.useV2GrantTeamResponseSummary = this.isPeerReviewTab;
        this.showGrantTeamResponseModal = true;
    }

    handleCloseGrantTeamResponse() {
        this.showGrantTeamResponseModal = false;
        this.selectedProposalIdForGrantTeamResponse = undefined;
    }

    handleOpenCheckEligibility(event) {
        this.selectedProposalIdForCheckEligibility = event.currentTarget.dataset.proposalId;
        this.showCheckEligibilityModal = true;
    }

    handleCloseCheckEligibility() {
        this.showCheckEligibilityModal = false;
        this.selectedProposalIdForCheckEligibility = undefined;
        refreshApex(this.wiredResult);
    }

    handleOpenVerifyDocs(event) {
        this.selectedProposalIdForVerifyDocs = event.currentTarget.dataset.proposalId;
        this.showVerifyDocsModal = true;
    }

    handleMoveToPreAwardComplete() {
        this.closeVerifyDocsNow();
        refreshApex(this.wiredResult);
    }

    // The X button: warns first when Re-Submit requests were marked but Notify Applicant was not clicked.
    async handleCloseVerifyDocs() {
        const viewer = this.template.querySelector('c-collaborative-pre-interview-docs');
        if (viewer && viewer.hasPendingChanges) {
            const discard = await LightningConfirm.open({
                message: 'Some documents are marked for Re-Submit but the applicant has not been notified yet. Close and discard them?',
                variant: 'header',
                label: 'Discard pending Re-Submits?',
                theme: 'warning'
            });
            if (!discard) {
                return;
            }
        }
        this.closeVerifyDocsNow();
    }

    closeVerifyDocsNow() {
        this.showVerifyDocsModal = false;
        this.selectedProposalIdForVerifyDocs = undefined;
    }

    // Award tab -> "Budget Revision": the collaborativeBudgetRevision screen (clone of the one used by the other schemes), in a popup.
    handleOpenBudgetRevision(event) {
        this.selectedProposalIdForBudgetRevision = event.currentTarget.dataset.proposalId;
        this.showBudgetRevisionModal = true;
    }

    handleCloseBudgetRevision() {
        this.showBudgetRevisionModal = false;
        this.selectedProposalIdForBudgetRevision = undefined;
    }

    handleBudgetRevisionComplete() {
        this.handleCloseBudgetRevision();
        refreshApex(this.wiredResult);
    }

    handleOpenScheduleInterview(event) {
        this.selectedProposalIdForScheduleInterview = event.currentTarget.dataset.proposalId;
        this.showScheduleInterviewModal = true;
    }

    handleCloseScheduleInterview() {
        this.showScheduleInterviewModal = false;
        this.selectedProposalIdForScheduleInterview = undefined;
    }

    handleScheduleInterviewComplete() {
        this.handleCloseScheduleInterview();
        refreshApex(this.wiredResult);
    }

    // Award tab -> "Award Letter": opens the proposal's 'Award Letter' PDF(s) in Salesforce's file preview popup.
    async handleOpenAwardLetter(event) {
        const proposalId = event.currentTarget.dataset.proposalId;
        try {
            const documentIds = await getAwardLetterDocumentIds({ proposalId });
            if (!documentIds || documentIds.length === 0) {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'No Award Letter',
                        message: "No PDF with 'Award Letter' in its name is attached to this proposal.",
                        variant: 'warning'
                    })
                );
                return;
            }
            this[NavigationMixin.Navigate]({
                type: 'standard__namedPage',
                attributes: { pageName: 'filePreview' },
                state: { recordIds: documentIds.join(','), selectedRecordId: documentIds[0] }
            });
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Could not open the Award Letter',
                    message: e?.body?.message || e?.message || 'Unknown error',
                    variant: 'error'
                })
            );
        }
    }

    // Award tab -> "Send Email": the sendAwardEmail component (Award Letter pre-attached), opened in a popup.
    handleOpenSendEmail(event) {
        this.selectedProposalIdForSendEmail = event.currentTarget.dataset.proposalId;
        this.showSendEmailModal = true;
    }

    handleCloseSendEmail() {
        this.showSendEmailModal = false;
        this.selectedProposalIdForSendEmail = undefined;
    }

    handleOpenReviewerResponse(event) {
        this.selectedProposalIdForReviewerResponse = event.currentTarget.dataset.proposalId;
        this.showReviewerResponseModal = true;
    }

    handleCloseReviewerResponse() {
        this.showReviewerResponseModal = false;
        this.selectedProposalIdForReviewerResponse = undefined;
        refreshApex(this.wiredResult);
    }

    handleOpenReviewerSectionResponse(event) {
        this.selectedProposalIdForReviewerSectionResponse = event.currentTarget.dataset.proposalId;
        this.hideReviewerSectionResponseDecisionPanel = this.isPrelimReviewTab;
        this.reviewerSectionResponseUsesPeerEvaluation = this.isPeerReviewTab;
        // Peer Review tab: show a plain Reviewer Feedback Summary textbox + Save instead of the
        // full Reject/Process to Committee decision panel (that belongs to Peer Shortlisting).
        this.reviewerSectionResponseSimpleFeedbackMode = false;
        // Prelim Review tab: hide the section-wise rows, show only Overall Comments/Ratings -
        // Proposal Applicant Details' own usages of this component are untouched.
        this.reviewerSectionResponseHideSectionRows = this.isPrelimReviewTab;
        this.showReviewerSectionResponseModal = true;
    }

    handleOpenAssignReviewers(event) {
        this.selectedProposalIdForAssignReviewers = event.currentTarget.dataset.proposalId;
        this.showAssignReviewersModal = true;
    }

    handleCloseAssignReviewers() {
        this.showAssignReviewersModal = false;
        this.selectedProposalIdForAssignReviewers = undefined;
    }

    handleCloseReviewerSectionResponse() {
        this.showReviewerSectionResponseModal = false;
        this.selectedProposalIdForReviewerSectionResponse = undefined;
        // The Peer Review screen can move the proposal to Interview / Rejected, so reload the list.
        refreshApex(this.wiredResult);
    }

    handleOpenPeerEvaluation(event) {
        this.selectedProposalIdForPeerEvaluation = event.currentTarget.dataset.proposalId;
        this.showPeerEvaluationModal = true;
    }

    handleClosePeerEvaluation() {
        this.showPeerEvaluationModal = false;
        this.selectedProposalIdForPeerEvaluation = undefined;
        refreshApex(this.wiredResult);
    }

    handleOpenCommitteeList(event) {
        this.selectedProposalIdForCommitteeList = event.currentTarget.dataset.proposalId;
        this.showCommitteeListModal = true;
    }

    handleCloseCommitteeList() {
        this.showCommitteeListModal = false;
        this.selectedProposalIdForCommitteeList = undefined;
    }

    handleOpenCommitteeEvaluation(event) {
        this.selectedProposalIdForCommitteeEvaluation = event.currentTarget.dataset.proposalId;
        // Opened from Assign Chair/Co-Chair: show only Chair/Co-chair members' evaluations.
        // Opened from Committee Review: unchanged, shows every submitted member.
        this.committeeEvaluationChairCoChairOnly = this.isAssignChairCoChairTab;
        this.showCommitteeEvaluationModal = true;
    }

    handleCloseCommitteeEvaluation() {
        this.showCommitteeEvaluationModal = false;
        this.selectedProposalIdForCommitteeEvaluation = undefined;
        refreshApex(this.wiredResult);
    }

    handleOpenReviewerMapping(event) {
        this.reviewerMappingApplicationStage = this.isPeerReviewTab ? 'Full' : 'Prelims';
        this.selectedProposalIdForReviewerMapping = event.currentTarget.dataset.proposalId;
        this.showReviewerMappingModal = true;
    }

    handleCloseReviewerMapping() {
        this.showReviewerMappingModal = false;
        this.selectedProposalIdForReviewerMapping = undefined;
    }

    handleOpenProposalReviewer() {
        this.proposalReviewerInitialStatusFilter = this.isPeerReviewTab ? 'PEER' : 'PRELIM';
        this.showProposalReviewerModal = true;
    }

    handleCloseProposalReviewer() {
        this.showProposalReviewerModal = false;
    }

    handleOpenApplicationFormClick(event) {
        this.openProposalApplicationForm(event.currentTarget.dataset.proposalId);
    }

    handleMoreClick() {
        this.showToast('Info', 'More actions coming soon.', 'info');
    }

    handleOpenProposalRecord(event) {
        this.openProposalRecordPage(event.currentTarget.dataset.proposalId);
    }

    handleOpenApplicantContact(event) {
        this.openContactRecordPage(event.currentTarget.dataset.contactId);
    }

    async openContactRecordPage(contactId) {
        const pageReference = {
            type: 'standard__recordPage',
            attributes: {
                recordId: contactId,
                objectApiName: 'Contact',
                actionName: 'view'
            }
        };
        const url = await this[NavigationMixin.GenerateUrl](pageReference);
        window.open(url, '_blank');
    }

    async openProposalRecordPage(proposalId) {
        const pageReference = {
            type: 'standard__recordPage',
            attributes: {
                recordId: proposalId,
                objectApiName: 'Proposal__c',
                actionName: 'view'
            }
        };
        const url = await this[NavigationMixin.GenerateUrl](pageReference);
        window.open(url, '_blank');
    }

    async openProposalApplicantDetails(proposalId) {
        const pageReference = {
            type: 'standard__navItemPage',
            attributes: {
                apiName: 'Proposal_Details'
            },
            state: {
                c__recordId: proposalId
            }
        };
        const url = await this[NavigationMixin.GenerateUrl](pageReference);
        window.open(url, '_blank');
    }

    async openCollaborativeApplicationForm(proposalId) {
        const pageReference = {
            type: 'standard__navItemPage',
            attributes: {
                apiName: 'Collaborative_Application_Form'
            },
            state: {
                c__recordId: proposalId
            }
        };
        const url = await this[NavigationMixin.GenerateUrl](pageReference);
        window.open(url, '_blank');
    }

    async openProposalApplicationForm(proposalId) {
        const pageReference = {
            type: 'standard__navItemPage',
            attributes: {
                apiName: 'Proposal_Application_Form'
            },
            state: {
                c__recordId: proposalId
            }
        };
        const url = await this[NavigationMixin.GenerateUrl](pageReference);
        window.open(url, '_blank');
    }

    getErrorMessage(error) {
        return error?.body?.message || error?.message || 'Something went wrong.';
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}