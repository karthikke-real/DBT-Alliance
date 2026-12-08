import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getRMApplications from '@salesforce/apex/RMSchemesApplicationsController.getRMApplications';
import getRMSchemeItems from '@salesforce/apex/RMSchemesApplicationsController.getRMSchemeItems';
import advanceStage from '@salesforce/apex/RMSchemesApplicationsController.advanceStage';
import rejectProposal from '@salesforce/apex/RMSchemesApplicationsController.rejectProposal';
import bulkMoveToCommitteeReview from '@salesforce/apex/RMGrantTeamResponseItemsController.bulkMoveToCommitteeReview';

// Proposal__c.Proposal_Status__c values for the RM record types, in lifecycle order - one tab each.
//   checkEligibility   - Grants Team member answers their checklist (rmGrantsManagerResponseItems)
//   teamResponse       - read-only summary of every member's checklist (rmGrantTeamResponseSummary)
//   committeeMembers   - add/edit the proposal's committee (rmProposalCommitteeList)
//   committeeEvaluation- committee answers + Proceed/Reject decision (rmCommitteeEvaluationMatrix)
//   nextStage / nextLabel - plain "move to next stage" action; canReject adds a Reject action
//
// Draft and Submitted have no tab: a submitted proposal moves to Eligibility Check automatically.
// 'Assigned Schemes' is a per-user view of Eligibility Check - proposals whose status is Eligibility
// Check and where the current user's own Grants Team response is still pending. Once that user
// submits, the row moves to the 'Eligibility Check' tab (waiting on the other members). Users with
// no response of their own (not on the Grants Team) only ever see it under 'Eligibility Check'.
const ASSIGNED_TAB_KEY = 'Assigned Schemes';
const ELIGIBILITY_TAB_KEY = 'Eligibility Check';
const MIN_GT_SUBMISSIONS = 2;
const DEFAULT_SUB_TAB = 'both'; // 'Eligible by Both GTs' opens first (bulk move lives there)

// Sub-tabs under 'Eligibility Check' (Proposal.Eligible__c = at least 2 Grants Team members said Eligible).
//   pending  - fewer than 2 non-conflict submissions and not yet Eligible
//   both     - Eligible__c is true (bulk 'Move to Committee Review' is offered here)
//   mine     - only my own submitted verdict is Eligible (no other member has said Eligible)
//   other    - only another Grants Team member submitted Eligible (I have not)
//   conflict - my own submitted verdict is Conflict
const SUB_TABS = [
    { key: 'all', label: 'All', test: () => true },
    { key: 'both', label: 'Eligible by Both GTs', test: (r) => r.eligible },
    {
        key: 'pending',
        label: 'Pending GT Submissions',
        test: (r) => !r.eligible && r.submittedNonConflictCount < MIN_GT_SUBMISSIONS
    },
    // Exclusive: only another GT's Eligible (I have not said Eligible) ...
    { key: 'other', label: 'Eligible by Other GT', test: (r) => r.eligibleFromOthers && r.myVerdict !== 'Eligible' },
    // ... and only my Eligible (no other GT has said Eligible yet). Both Eligible = 'Eligible by Both GTs'.
    { key: 'mine', label: 'Eligible by Me', test: (r) => r.myVerdict === 'Eligible' && !r.eligibleFromOthers },
    { key: 'conflict', label: 'Conflict Declared by Me', test: (r) => r.myVerdict === 'Conflict' }
];
const STATUS_TABS = [
    { key: ASSIGNED_TAB_KEY, label: 'Assigned Schemes', checkEligibility: true },
    { key: 'Eligibility Check', label: 'Eligibility Check', checkEligibility: true, teamResponse: true },
    {
        key: 'Committee Review',
        label: 'Committee Review',
        teamResponse: true,
        committeeMembers: true,
        committeeEvaluation: true,
        evaluationLabel: 'Committee Evaluation'
    },
    {
        key: 'Chair/Co-Chair',
        label: 'Chair/Co-Chair',
        committeeMembers: true,
        committeeEvaluation: true,
        evaluationLabel: 'Chair/Co-Chair Evaluation'
    },
    {
        key: 'Committee Shortlisting',
        label: 'Committee Shortlisting',
        nextStage: 'Final Decision',
        nextLabel: 'Move to Final Decision',
        canReject: true
    },
    {
        key: 'Final Decision',
        label: 'Final Decision',
        nextStage: 'Award',
        nextLabel: 'Approve for Award',
        canReject: true
    },
    { key: 'Award', label: 'Award', nextStage: 'Finance', nextLabel: 'Move to Finance' },
    { key: 'Finance', label: 'Finance', nextStage: 'Monitor', nextLabel: 'Move to Monitor' },
    { key: 'Monitor', label: 'Monitor', nextStage: 'Closure', nextLabel: 'Move to Closure' },
    { key: 'Closure', label: 'Closure' },
    { key: 'Rejected', label: 'Rejected' }
];

// Record type name -> custom tab that hosts that scheme's Proposal Applicant Details page.
const DETAILS_PAGE_BY_RECORD_TYPE = {
    'RM Grants [RMG]': 'RMG_Proposal_Details',
    'RM Travel Bursaries [RMTB]': 'RMTB_Proposal_Details',
    'RM Fellowships [RMF]': 'RMF_Proposal_Details'
};

const COLUMN_DEFS = [
    { key: 'proposalIdDisplay', label: 'Proposal Id', sortable: true },
    { key: 'applicantNameLabel', label: 'Applicant', sortable: true },
    { key: 'yearlyScheme', label: 'Yearly Scheme', sortable: true },
    { key: 'schemeItemName', label: 'Scheme Item', sortable: true },
    { key: 'proposalStatus', label: 'Proposal Status', sortable: true },
    { key: 'myResponseLabel', label: 'My Response', sortable: true },
    { key: 'lastModifiedDate', label: 'Last Updated', sortable: true },
    { key: 'action', label: 'Action', sortable: false }
];

const BADGE_CLASS_BY_VALUE = {
    Draft: 'slds-badge slds-badge_neutral',
    Submitted: 'slds-badge slds-badge_lightblue',
    [ASSIGNED_TAB_KEY]: 'slds-badge slds-badge_warning',
    'Eligibility Check': 'slds-badge slds-badge_warning',
    'Committee Review': 'slds-badge slds-badge_purple',
    'Chair/Co-Chair': 'slds-badge slds-badge_purple',
    'Committee Shortlisting': 'slds-badge slds-badge_purple',
    'Final Decision': 'slds-badge slds-badge_warning',
    Award: 'slds-badge slds-badge_success',
    Finance: 'slds-badge slds-badge_success',
    Monitor: 'slds-badge slds-badge_lightblue',
    Closure: 'slds-badge slds-badge_neutral',
    Rejected: 'slds-badge slds-badge_error',
    Pending: 'slds-badge slds-badge_warning'
};

export default class RmSchemesApplications extends NavigationMixin(LightningElement) {
    data = [];
    schemeItems = [];
    isLoading = true;
    error;
    searchKey = '';
    selectedSchemeItem = '';
    sortBy;
    sortDirection;
    pageNumber = 1;
    pageSize = 10;
    isSchemeItemDropdownOpen = false;
    activeListTab = STATUS_TABS[0].key;
    activeSubTab = DEFAULT_SUB_TAB;
    selectedIds = [];
    showAddMembersModal = false;
    isBulkMoving = false;
    isRefreshing = false;
    wiredResult;

    // Child-component modals
    showCheckEligibilityModal = false;
    showTeamResponseModal = false;
    showCommitteeListModal = false;
    showCommitteeEvaluationModal = false;
    selectedProposalId;

    // Stage move / reject modal
    showStageActionModal = false;
    stageActionMode; // 'move' | 'reject'
    stageActionProposalId;
    rejectionReason = '';
    isSavingStageAction = false;

    connectedCallback() {
        this._handleWindowClick = () => {
            this.isSchemeItemDropdownOpen = false;
        };
        window.addEventListener('click', this._handleWindowClick);
    }

    disconnectedCallback() {
        window.removeEventListener('click', this._handleWindowClick);
    }

    // The Add Grant Team Members component is a record-action screen: it announces completion with
    // CloseActionScreenEvent, which nothing handles outside an action, so listen for it on the host.
    renderedCallback() {
        const addMembers = this.template.querySelector('c-add-grant-team-members-to-proposal');
        if (addMembers && !addMembers.dataset.closeBound) {
            addMembers.dataset.closeBound = 'true';
            addMembers.addEventListener('lightning__actionsclosescreen', () => this.handleCloseAddMembers());
        }
    }

    @wire(getRMApplications)
    wiredApplications(result) {
        this.wiredResult = result;
        const { error, data } = result;
        this.isLoading = false;
        if (data) {
            this.data = data.map((row) => {
                const updated = this.formatDateParts(row.lastModifiedDate);
                return {
                    ...row,
                    tabKey: this.getTabKey(row),
                    applicantNameLabel: row.applicantName || '—',
                    yearlySchemeLabel: row.yearlyScheme || '—',
                    yearlySchemeSubLabel: row.yearlyYear ? `Year ${row.yearlyYear}` : '',
                    schemeItemName: row.schemeItemName || '—',
                    proposalStatusBadgeClass: this.getBadgeClass(row.proposalStatus),
                    myResponseLabel: row.myResponseStatus || '—',
                    myResponseBadgeClass: this.getBadgeClass(row.myResponseStatus),
                    updatedDateLabel: updated.date,
                    updatedTimeLabel: updated.time
                };
            });
            this.error = undefined;
        } else if (error) {
            this.data = [];
            this.error = this.getErrorMessage(error);
            this.showToast('Error', this.error, 'error');
        }
    }

    @wire(getRMSchemeItems)
    wiredSchemeItems({ data }) {
        if (data) {
            this.schemeItems = data;
        }
    }

    getTabKey(row) {
        const isPendingForMe = row.proposalStatus === 'Eligibility Check' && !!row.myResponseId
            && row.myResponseStatus !== 'Submitted';
        return isPendingForMe ? ASSIGNED_TAB_KEY : row.proposalStatus;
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

    // ---- Tabs (one per Proposal_Status__c) ----
    get tabs() {
        return STATUS_TABS.map((tab) => {
            const count = this.baseFilteredRows.filter((row) => row.tabKey === tab.key).length;
            let className = 'myec-tab-btn';
            if (this.activeListTab === tab.key) {
                className = 'myec-tab-btn myec-tab-btn_active';
            } else if (this.searchKey && count > 0) {
                className = 'myec-tab-btn myec-tab-btn_match';
            }
            return {
                key: tab.key,
                label: `${tab.label} (${count})`,
                tooltip: tab.key === ASSIGNED_TAB_KEY
                    ? "Proposal_Status__c = 'Eligibility Check' and your response is pending"
                    : `Proposal_Status__c = '${tab.key}'`,
                className
            };
        });
    }

    handleSelectListTab(event) {
        this.activeListTab = event.currentTarget.dataset.tab;
        this.activeSubTab = DEFAULT_SUB_TAB;
        this.selectedIds = [];
        this.pageNumber = 1;
    }

    // ---- Eligibility Check sub-tabs + bulk selection ----
    get showSubTabs() {
        return this.activeListTab === ELIGIBILITY_TAB_KEY;
    }

    get subTabs() {
        const rows = this.baseFilteredRows.filter((row) => row.tabKey === ELIGIBILITY_TAB_KEY);
        return SUB_TABS.map((tab) => ({
            key: tab.key,
            label: `${tab.label} (${rows.filter(tab.test).length})`,
            className: 'myec-tab-btn' + (this.activeSubTab === tab.key ? ' myec-tab-btn_active' : '')
        }));
    }

    handleSelectSubTab(event) {
        this.activeSubTab = event.currentTarget.dataset.tab;
        this.selectedIds = [];
        this.pageNumber = 1;
    }

    // Bulk move is only offered where every row is already Eligible from both Grants Team members.
    get showBulkSelect() {
        return this.showSubTabs && this.activeSubTab === 'both';
    }

    get bulkMoveLabel() {
        return `Move to Committee Review (${this.selectedIds.length})`;
    }

    get isBulkMoveDisabled() {
        return this.isBulkMoving || this.selectedIds.length === 0;
    }

    get allSelected() {
        return (
            this.filteredData.length > 0 &&
            this.filteredData.every((row) => this.selectedIds.includes(row.proposalId))
        );
    }

    handleToggleSelectAll(event) {
        this.selectedIds = event.target.checked ? this.filteredData.map((row) => row.proposalId) : [];
    }

    handleToggleSelect(event) {
        const id = event.target.dataset.proposalId;
        this.selectedIds = event.target.checked
            ? [...this.selectedIds.filter((x) => x !== id), id]
            : this.selectedIds.filter((x) => x !== id);
    }

    async handleBulkMove() {
        if (this.isBulkMoveDisabled) {
            return;
        }
        this.isBulkMoving = true;
        try {
            const result = await bulkMoveToCommitteeReview({ proposalIds: this.selectedIds });
            if (result.movedCount > 0) {
                this.showToast('Success', `${result.movedCount} proposal(s) moved to Committee Review.`, 'success');
            }
            if (result.errors && result.errors.length) {
                this.showToast('Some proposals were not moved', result.errors.join('\n'), 'warning');
            }
            this.selectedIds = [];
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isBulkMoving = false;
        }
    }

    // ---- Add Grant Team Member (offered when any member declared a Conflict) ----
    handleOpenAddMembers(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showAddMembersModal = true;
    }

    handleCloseAddMembers() {
        this.showAddMembersModal = false;
        this.selectedProposalId = undefined;
        refreshApex(this.wiredResult);
    }

    get activeTabConfig() {
        return STATUS_TABS.find((tab) => tab.key === this.activeListTab) || {};
    }

    get showCheckEligibilityButton() {
        return !!this.activeTabConfig.checkEligibility;
    }

    get showTeamResponseButton() {
        return !!this.activeTabConfig.teamResponse;
    }

    get showCommitteeMembersButton() {
        return !!this.activeTabConfig.committeeMembers;
    }

    get showCommitteeEvaluationButton() {
        return !!this.activeTabConfig.committeeEvaluation;
    }

    get committeeEvaluationButtonLabel() {
        return this.activeTabConfig.evaluationLabel;
    }

    get showMoveButton() {
        return !!this.activeTabConfig.nextStage;
    }

    get moveButtonLabel() {
        return this.activeTabConfig.nextLabel;
    }

    get showRejectButton() {
        return !!this.activeTabConfig.canReject;
    }

    get showMyResponseColumn() {
        return !!this.activeTabConfig.checkEligibility;
    }

    // ---- Scheme Item filter: every RM Scheme Item, not only ones that already have proposals ----
    get schemeItemOptions() {
        return [
            { label: 'All Scheme Items', value: '' },
            ...this.schemeItems.map((item) => ({ label: item.label, value: item.value }))
        ];
    }

    get selectedSchemeItemLabel() {
        const match = this.schemeItemOptions.find((opt) => opt.value === this.selectedSchemeItem);
        return match ? match.label : 'All Scheme Items';
    }

    get schemeItemMenuOptions() {
        return this.schemeItemOptions.map((opt) => ({
            ...opt,
            itemClass: opt.value === this.selectedSchemeItem ? 'myec-dd-item myec-dd-item_selected' : 'myec-dd-item'
        }));
    }

    get schemeItemTriggerClass() {
        return this.isSchemeItemDropdownOpen ? 'myec-dd-trigger myec-dd-trigger_open' : 'myec-dd-trigger';
    }

    handleToggleSchemeItemDropdown(event) {
        event.stopPropagation();
        this.isSchemeItemDropdownOpen = !this.isSchemeItemDropdownOpen;
    }

    handleSelectSchemeItem(event) {
        event.stopPropagation();
        this.selectedSchemeItem = event.currentTarget.dataset.value;
        this.pageNumber = 1;
        this.isSchemeItemDropdownOpen = false;
    }

    // ---- Row filtering / sorting / paging ----
    get baseFilteredRows() {
        let rows = this.data;
        if (this.selectedSchemeItem) {
            rows = rows.filter((row) => row.recordTypeDeveloperName === this.selectedSchemeItem);
        }
        if (!this.searchKey) {
            return rows;
        }
        const key = this.searchKey.toLowerCase();
        return rows.filter((row) =>
            (row.proposalIdDisplay || '').toLowerCase().includes(key) ||
            (row.proposalName || '').toLowerCase().includes(key) ||
            (row.applicantName || '').toLowerCase().includes(key) ||
            (row.proposalStatus || '').toLowerCase().includes(key) ||
            (row.recordTypeName || '').toLowerCase().includes(key) ||
            (row.yearlyScheme || '').toLowerCase().includes(key) ||
            (row.schemeItemName || '').toLowerCase().includes(key)
        );
    }

    get filteredData() {
        const rows = this.baseFilteredRows.filter((row) => row.tabKey === this.activeListTab);
        if (this.activeListTab !== ELIGIBILITY_TAB_KEY || this.activeSubTab === 'all') {
            return rows;
        }
        const sub = SUB_TABS.find((tab) => tab.key === this.activeSubTab);
        return sub ? rows.filter(sub.test) : rows;
    }

    get sortedData() {
        const data = [...this.filteredData];
        if (!this.sortBy) {
            return data;
        }
        const direction = this.sortDirection === 'asc' ? 1 : -1;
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
        return this.sortedData.slice(start, start + this.pageSize).map((row) => ({
            ...row,
            // Only a Grants Team member with a still-pending response can open the checklist.
            canCheckEligibility: this.showCheckEligibilityButton && !!row.myResponseId,
            canAddMembers: this.showCheckEligibilityButton && row.hasConflict,
            isSelected: this.selectedIds.includes(row.proposalId)
        }));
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
        return !this.isLoading && !this.error && this.filteredData.length === 0;
    }

    get columnMeta() {
        return COLUMN_DEFS.filter((col) => col.key !== 'myResponseLabel' || this.showMyResponseColumn).map((col) => {
            const isActive = col.sortable && this.sortBy === col.key;
            return {
                ...col,
                thClass: 'eligibility-th' + (col.sortable ? ' eligibility-th_sortable' : ''),
                sortIconName: isActive && this.sortDirection === 'desc' ? 'utility:arrowdown' : 'utility:arrowup',
                sortIconClass: 'eligibility-sort-icon' + (isActive ? ' eligibility-sort-icon_active' : '')
            };
        });
    }

    get pageNumbers() {
        const pages = [];
        for (let i = 1; i <= this.totalPages; i++) {
            pages.push({ value: i, variant: i === this.pageNumber ? 'brand' : 'neutral' });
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

    async handleRefresh() {
        this.isRefreshing = true;
        try {
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isRefreshing = false;
        }
    }

    // ---- Child-component modals ----
    handleOpenCheckEligibility(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showCheckEligibilityModal = true;
    }

    handleCloseCheckEligibility() {
        this.showCheckEligibilityModal = false;
        this.selectedProposalId = undefined;
        refreshApex(this.wiredResult);
    }

    handleOpenTeamResponse(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showTeamResponseModal = true;
    }

    handleCloseTeamResponse() {
        this.showTeamResponseModal = false;
        this.selectedProposalId = undefined;
    }

    handleOpenCommitteeList(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showCommitteeListModal = true;
    }

    handleCloseCommitteeList() {
        this.showCommitteeListModal = false;
        this.selectedProposalId = undefined;
    }

    handleOpenCommitteeEvaluation(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showCommitteeEvaluationModal = true;
    }

    handleCloseCommitteeEvaluation() {
        this.showCommitteeEvaluationModal = false;
        this.selectedProposalId = undefined;
        refreshApex(this.wiredResult);
    }

    // ---- Stage move / reject ----
    get stageActionRow() {
        return this.data.find((row) => row.proposalId === this.stageActionProposalId);
    }

    get stageActionProposalLabel() {
        return this.stageActionRow ? this.stageActionRow.proposalIdDisplay : '';
    }

    get isRejectMode() {
        return this.stageActionMode === 'reject';
    }

    get stageActionTitle() {
        return this.isRejectMode ? 'Reject Proposal' : this.moveButtonLabel;
    }

    get stageActionConfirmLabel() {
        return this.isRejectMode ? 'Confirm Rejection' : 'Confirm';
    }

    get moveConfirmMessage() {
        return `Move this proposal from "${this.activeListTab}" to "${this.activeTabConfig.nextStage}"?`;
    }

    handleOpenMove(event) {
        this.stageActionProposalId = event.currentTarget.dataset.proposalId;
        this.stageActionMode = 'move';
        this.showStageActionModal = true;
    }

    handleOpenReject(event) {
        this.stageActionProposalId = event.currentTarget.dataset.proposalId;
        this.stageActionMode = 'reject';
        this.rejectionReason = '';
        this.showStageActionModal = true;
    }

    handleRejectionReasonChange(event) {
        this.rejectionReason = event.target.value;
    }

    handleCloseStageAction() {
        if (this.isSavingStageAction) {
            return;
        }
        this.showStageActionModal = false;
        this.stageActionProposalId = undefined;
        this.stageActionMode = undefined;
        this.rejectionReason = '';
    }

    async handleConfirmStageAction() {
        const currentStatus = this.activeListTab;
        if (this.isRejectMode && (!this.rejectionReason || !this.rejectionReason.trim())) {
            this.showToast('Error', 'Reason for Rejection is required.', 'error');
            return;
        }
        this.isSavingStageAction = true;
        try {
            if (this.isRejectMode) {
                await rejectProposal({
                    proposalId: this.stageActionProposalId,
                    currentStatus,
                    reasonForRejection: this.rejectionReason
                });
                this.showToast('Success', 'Proposal rejected.', 'success');
            } else {
                await advanceStage({ proposalId: this.stageActionProposalId, currentStatus });
                this.showToast('Success', `Proposal moved to ${this.activeTabConfig.nextStage}.`, 'success');
            }
            this.isSavingStageAction = false;
            this.handleCloseStageAction();
            await refreshApex(this.wiredResult);
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        } finally {
            this.isSavingStageAction = false;
        }
    }

    // ---- Navigation ----
    // RMG and RMTB proposals open their own version of the Proposal Applicant Details page; RMF
    // keeps the existing page until its version is built.
    handleOpenClick(event) {
        const proposalId = event.currentTarget.dataset.proposalId;
        const row = this.data.find((r) => r.proposalId === proposalId);
        const apiName = (row && DETAILS_PAGE_BY_RECORD_TYPE[row.recordTypeName]) || 'Proposal_Details';
        this.openProposalApplicantDetails(proposalId, apiName);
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
            attributes: { recordId: contactId, objectApiName: 'Contact', actionName: 'view' }
        };
        const url = await this[NavigationMixin.GenerateUrl](pageReference);
        window.open(url, '_blank');
    }

    async openProposalRecordPage(proposalId) {
        const pageReference = {
            type: 'standard__recordPage',
            attributes: { recordId: proposalId, objectApiName: 'Proposal__c', actionName: 'view' }
        };
        const url = await this[NavigationMixin.GenerateUrl](pageReference);
        window.open(url, '_blank');
    }

    async openProposalApplicantDetails(proposalId, apiName) {
        const pageReference = {
            type: 'standard__navItemPage',
            attributes: { apiName },
            state: { c__recordId: proposalId }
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