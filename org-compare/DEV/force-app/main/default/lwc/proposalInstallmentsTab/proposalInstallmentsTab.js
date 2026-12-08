import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getAwardProposals from '@salesforce/apex/FinanceInstallmentsController.getAwardProposals';

const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const PAGE_SIZE = 10;

const PAYMENT_STATUSES = ['Overdue', 'Partially Paid', 'In Progress', 'Not Paid', 'Paid', 'No schedule yet'];

const STATUS_BADGE = {
    Paid: 'fi-badge fi-badge_success',
    'Partially Paid': 'fi-badge fi-badge_lightblue',
    'In Progress': 'fi-badge fi-badge_warning',
    Overdue: 'fi-badge fi-badge_error',
    'Not Paid': 'fi-badge fi-badge_neutral',
    'No schedule yet': 'fi-badge fi-badge_outline'
};
const STAGE_BADGE = {
    Full: 'fi-badge fi-badge_lightblue',
    Prelims: 'fi-badge fi-badge_purple'
};

// Tabs: Under FO = Award proposals whose Grant Status is not 'Under Finance Manager'; Under FM = Award proposals that are with the
// Finance Manager (fmState 'Pending') or that the Finance Manager has already submitted ('Approved' / 'Sent back'). The Under FM
// tab has a Pending / Submitted / All filter; its count badge counts the pending ones only.
const FM_GRANT_STATUS = 'Under Finance Manager';
// Which action buttons a proposal shows, by Proposal.Grant_Status__c:
//  - Pending / Under Finance Manager / Re-Evaluate: only the review button (Review Installments / FM Review); Payments and
//    Expense Report are hidden;
//  - Finance Manager Approved: Review Installments (Finance Officer tab) is hidden; Payments, Expense Report and the
//    Finance Manager's read-only view stay;
//  - null / empty: no action button at all;
//  - any other value: unchanged (every button).
const REVIEW_GRANT_STATUSES = ['Pending', 'Under Finance Manager', 'Re-Evaluate'];
const APPROVED_GRANT_STATUS = 'Finance Manager Approved';
const FM_PENDING = 'Pending';
const FM_STATE_BADGE = {
    Pending: 'fi-badge fi-badge_warning',
    Approved: 'fi-badge fi-badge_success',
    'Sent back': 'fi-badge fi-badge_error'
};
// Under FO tab: where the proposal stands with the Financial Officer (foState), filtered like the Under FM tab.
const FO_PENDING_STATES = ['Pending', 'Sent back'];
const FO_STATE_BADGE = {
    Pending: 'fi-badge fi-badge_warning',
    Submitted: 'fi-badge fi-badge_success',
    'Sent back': 'fi-badge fi-badge_error'
};
const FO_FILTER_OPTIONS = [
    { label: 'Pending with FO', value: 'pending' },
    { label: 'Submitted by FO', value: 'submitted' },
    { label: 'All', value: 'all' }
];
const FM_FILTER_OPTIONS = [
    { label: 'Pending with FM', value: 'pending' },
    { label: 'Submitted by FM', value: 'submitted' },
    { label: 'All', value: 'all' }
];

const COLUMNS = [
    { key: 'proposalNumber', label: 'Proposal Id', type: 'text', tip: 'Proposal__c.Proposal_Id__c (Proposal Id)' },
    { key: 'applicantName', label: 'Applicant', type: 'text', tip: 'Contact__r.Name of the coordinator on Applicant_Proposal_Association__c (Applicant)' },
    // Old: { key: 'schemeName', label: 'Scheme', type: 'text' },  (column removed; the scheme filter above the table stays)
    { key: 'applicationStage', label: 'Application Stage', type: 'text', tip: 'Proposal__c.Application_Stages__c (Application Stages)' },
    { key: 'requestedAmount', label: 'Requested Amount', type: 'number', align: 'right', tip: 'Proposal__c.Grand_Total_Cost__c (Grand Total Cost)' },
    { key: 'totalApprovedAmount', label: 'Total Approved', type: 'number', align: 'right', tip: 'Proposal__c.Total_Approved_Amount__c (Total Approved Amount)' },
    // Old columns (removed from the table): Paid, Balance and Next Installment Due.
    // { key: 'paidAmount', label: 'Paid', type: 'number', align: 'right' },
    // { key: 'balanceAmount', label: 'Balance', type: 'number', align: 'right' },
    // { key: 'nextDueDate', label: 'Next Installment Due', type: 'text' },
    { key: 'paymentStatus', label: 'Payment Status', type: 'text', tip: 'Calculated from Yearly_Installments__c: Due_Amount__c, Amount_Released__c, Amount_In_Process__c, Payment_Status__c (Overdue / Paid / Partially Paid / In Progress / Not Paid)' },
    // Where the proposal stands with the Financial Officer and with the Finance Manager (both tabs).
    { key: 'foState', label: 'FO Status', type: 'text', tip: 'Calculated from Proposal__c.Grant_Status__c and Yearly_Installments__c.Status__c (Draft, Re-Evaluate, Reviewed by Finance Officer / Manager)' },
    { key: 'fmState', label: 'FM Status', type: 'text', tip: 'Calculated from Proposal__c.Grant_Status__c (Under FM, FM Approved, Re-Evaluate) and Yearly_Installments__c.Status__c = Reviewed by Finance Manager' }
];

// Finance "Installments" tab: every proposal in Award status with its approved amount and payment summary, styled like
// the My Dashboard lists. The "Payments" button opens the proposalInstallments popup (yearly installments, payment
// history and Make Payment) for that proposal; the list reloads when the popup is closed.
export default class ProposalInstallmentsTab extends NavigationMixin(LightningElement) {
    isLoading = true;
    error;
    rows = [];
    activeTab = 'fo';

    selectedScheme = '';
    selectedStage = '';
    selectedStatus = '';
    selectedFmFilter = 'pending';
    selectedFoFilter = 'pending';
    searchKey = '';

    sortKey = 'proposalNumber';
    sortDirection = 'desc';
    page = 1;

    showPaymentsModal = false;
    showExpensesModal = false;
    showExpenseReportModal = false;
    showReviewModal = false;
    showFmReviewModal = false;
    selectedProposalId;

    connectedCallback() {
        this.load();
    }

    async load() {
        this.error = undefined;
        // keep the table on screen while reloading after the popup closes
        this.isLoading = this.rows.length === 0;
        try {
            this.rows = await getAwardProposals();
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Could not load the proposals.';
        } finally {
            this.isLoading = false;
        }
    }

    // ---- formatting
    formatMoney(value) {
        return money.format(value === null || value === undefined ? 0 : value);
    }

    formatDate(value) {
        if (!value) {
            return '—';
        }
        const [year, month, day] = String(value).split('-').map(Number);
        return `${String(day).padStart(2, '0')} ${MONTHS[month - 1]} ${year}`;
    }

    // ---- filter options
    get schemeOptions() {
        const names = [...new Set(this.tabRows.map((row) => row.schemeName).filter(Boolean))].sort();
        return [{ label: 'All Scheme Items', value: '', selected: this.selectedScheme === '' }].concat(
            names.map((name) => ({ label: name, value: name, selected: this.selectedScheme === name }))
        );
    }

    get stageOptions() {
        const names = [...new Set(this.tabRows.map((row) => row.applicationStage).filter(Boolean))].sort();
        return [{ label: 'All Application Stages', value: '', selected: this.selectedStage === '' }].concat(
            names.map((name) => ({ label: name, value: name, selected: this.selectedStage === name }))
        );
    }

    get statusOptions() {
        return [{ label: 'All Payment Statuses', value: '', selected: this.selectedStatus === '' }].concat(
            PAYMENT_STATUSES.map((name) => ({ label: name, value: name, selected: this.selectedStatus === name }))
        );
    }

    // ---- tabs
    get foRows() {
        return this.rows.filter((row) => row.grantStatus !== FM_GRANT_STATUS);
    }

    // Old: return this.rows.filter((row) => row.grantStatus === FM_GRANT_STATUS);  (only the proposals still with the Finance Manager)
    get fmRows() {
        return this.rows.filter((row) => !!row.fmState);
    }

    get fmPendingRows() {
        return this.rows.filter((row) => row.fmState === FM_PENDING);
    }

    get foPendingRows() {
        return this.rows.filter((row) => row.grantStatus !== FM_GRANT_STATUS && FO_PENDING_STATES.includes(row.foState));
    }

    get showFoFilter() {
        return this.activeTab === 'fo';
    }

    get foFilterOptions() {
        return FO_FILTER_OPTIONS.map((option) => ({ ...option, selected: option.value === this.selectedFoFilter }));
    }

    get showFmFilter() {
        return this.activeTab === 'fm';
    }

    get fmFilterOptions() {
        return FM_FILTER_OPTIONS.map((option) => ({ ...option, selected: option.value === this.selectedFmFilter }));
    }

    get tabRows() {
        return this.activeTab === 'fm' ? this.fmRows : this.foRows;
    }

    get foPillClass() {
        return this.activeTab === 'fo' ? 'fi-tab-pill' : 'fi-tab-pill fi-tab-pill_inactive';
    }

    get fmPillClass() {
        return this.activeTab === 'fm' ? 'fi-tab-pill' : 'fi-tab-pill fi-tab-pill_inactive';
    }

    get foCountLabel() {
        // Old: `${this.foRows.length}`. The badge counts what is waiting for the Financial Officer.
        return `${this.foPendingRows.length}`;
    }

    get fmCountLabel() {
        // Old: `${this.fmRows.length}`. The badge counts what is waiting for the Finance Manager.
        return `${this.fmPendingRows.length}`;
    }

    // ---- rows
    get filteredRows() {
        const key = this.searchKey.trim().toLowerCase();
        return this.tabRows.filter((row) => {
            if (this.selectedScheme && row.schemeName !== this.selectedScheme) {
                return false;
            }
            if (this.selectedStage && row.applicationStage !== this.selectedStage) {
                return false;
            }
            if (this.selectedStatus && row.paymentStatus !== this.selectedStatus) {
                return false;
            }
            if (this.activeTab === 'fo' && this.selectedFoFilter !== 'all') {
                const pending = FO_PENDING_STATES.includes(row.foState);
                if (this.selectedFoFilter === 'pending' ? !pending : pending) {
                    return false;
                }
            }
            if (this.activeTab === 'fm' && this.selectedFmFilter !== 'all') {
                const pending = row.fmState === FM_PENDING;
                if (this.selectedFmFilter === 'pending' ? !pending : pending) {
                    return false;
                }
            }
            if (!key) {
                return true;
            }
            return [row.proposalNumber, row.applicantName, row.schemeName, row.applicationStage, row.paymentStatus].some((value) =>
                (value || '').toLowerCase().includes(key)
            );
        });
    }

    get sortedRows() {
        const column = COLUMNS.find((col) => col.key === this.sortKey) || COLUMNS[0];
        const direction = this.sortDirection === 'asc' ? 1 : -1;
        return [...this.filteredRows].sort((a, b) => {
            const left = a[column.key];
            const right = b[column.key];
            if (left === null || left === undefined || left === '') {
                return right === null || right === undefined || right === '' ? 0 : 1;
            }
            if (right === null || right === undefined || right === '') {
                return -1;
            }
            const result = column.type === 'number' ? left - right : String(left).localeCompare(String(right));
            return result * direction;
        });
    }

    get totalRows() {
        return this.filteredRows.length;
    }

    get totalPages() {
        return Math.max(1, Math.ceil(this.totalRows / PAGE_SIZE));
    }

    get currentPage() {
        return Math.min(this.page, this.totalPages);
    }

    get pageRows() {
        const start = (this.currentPage - 1) * PAGE_SIZE;
        return this.sortedRows.slice(start, start + PAGE_SIZE).map((row) => ({
            ...row,
            // The review (revise the draft yearly installments and send to the Finance Manager) belongs to the Finance Officer tab.
            showReview: this.activeTab === 'fo' && !!row.grantStatus && row.grantStatus !== APPROVED_GRANT_STATUS,
            // The Finance Manager's approval of the reviewed installments belongs to the Under FM tab.
            showFmReview: this.activeTab === 'fm' && !!row.grantStatus,
            // Payments and Expense Report only once the Finance Manager has approved (hidden while the review is going on).
            showPayments: !!row.grantStatus && !REVIEW_GRANT_STATUSES.includes(row.grantStatus),
            showExpenseReport: !!row.grantStatus && !REVIEW_GRANT_STATUSES.includes(row.grantStatus),
            // A proposal the Finance Manager has already submitted opens the same popup, with every row locked.
            fmButtonLabel: row.fmState === FM_PENDING ? 'FM Review' : 'View FM Review',
            hasFoState: !!row.foState,
            foStateClass: FO_STATE_BADGE[row.foState] || 'fi-badge fi-badge_neutral',
            hasFmState: !!row.fmState,
            fmStateClass: FM_STATE_BADGE[row.fmState] || 'fi-badge fi-badge_neutral',
            applicantLabel: row.applicantName || '—',
            schemeLabel: row.schemeName || '—',
            stageLabel: row.applicationStage || '—',
            stageClass: STAGE_BADGE[row.applicationStage] || 'fi-badge fi-badge_neutral',
            hasStage: !!row.applicationStage,
            requestedLabel: this.formatMoney(row.requestedAmount),
            approvedLabel: this.formatMoney(row.totalApprovedAmount),
            paidLabel: row.hasSchedule ? this.formatMoney(row.paidAmount) : '—',
            balanceLabel: row.hasSchedule ? this.formatMoney(row.balanceAmount) : '—',
            hasInProcess: row.hasSchedule && row.inProcessAmount > 0,
            inProcessLabel: `${this.formatMoney(row.inProcessAmount)} in process`,
            nextDueLabel: row.hasSchedule ? this.formatDate(row.nextDueDate) : '—',
            statusClass: STATUS_BADGE[row.paymentStatus] || 'fi-badge fi-badge_neutral'
        }));
    }

    get columns() {
        // Old: COLUMNS.filter((col) => !col.fmOnly || this.activeTab === 'fm')  (FM Status was on the Under FM tab only)
        return COLUMNS.map((col) => {
            const active = col.key === this.sortKey;
            return {
                ...col,
                thClass: col.align === 'right' ? 'fi-th fi-th_sortable fi-th_right' : 'fi-th fi-th_sortable',
                sortIcon: active && this.sortDirection === 'asc' ? 'utility:arrowup' : 'utility:arrowdown',
                iconClass: active ? 'fi-sort-icon fi-sort-icon_active' : 'fi-sort-icon'
            };
        });
    }

    get showFmStatusColumn() {
        // Old: this.activeTab === 'fm'
        return true;
    }

    get hasRows() {
        return this.totalRows > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.hasRows;
    }

    get countLabel() {
        return `${this.rows.length}`;
    }

    get rangeLabel() {
        if (!this.totalRows) {
            return 'Showing 0 entries';
        }
        const start = (this.currentPage - 1) * PAGE_SIZE + 1;
        const end = Math.min(this.currentPage * PAGE_SIZE, this.totalRows);
        return `Showing ${start} to ${end} of ${this.totalRows} entr${this.totalRows === 1 ? 'y' : 'ies'}`;
    }

    get isFirstPage() {
        return this.currentPage <= 1;
    }

    get isLastPage() {
        return this.currentPage >= this.totalPages;
    }

    get pageLabel() {
        return `${this.currentPage} / ${this.totalPages}`;
    }

    // ---- handlers
    handleTab(event) {
        const tab = event.currentTarget.dataset.tab;
        if (tab !== this.activeTab) {
            this.activeTab = tab;
            this.selectedScheme = '';
            this.selectedStage = '';
            this.selectedStatus = '';
            this.selectedFmFilter = 'pending';
            this.selectedFoFilter = 'pending';
            this.page = 1;
        }
    }

    handleFilterChange(event) {
        const field = event.currentTarget.dataset.filter;
        this[field] = event.target.value;
        this.page = 1;
    }

    handleSearch(event) {
        this.searchKey = event.target.value || '';
        this.page = 1;
    }

    handleSort(event) {
        const key = event.currentTarget.dataset.key;
        if (this.sortKey === key) {
            this.sortDirection = this.sortDirection === 'asc' ? 'desc' : 'asc';
        } else {
            this.sortKey = key;
            this.sortDirection = 'asc';
        }
    }

    handleFirst() {
        this.page = 1;
    }

    handlePrevious() {
        this.page = Math.max(1, this.currentPage - 1);
    }

    handleNext() {
        this.page = Math.min(this.totalPages, this.currentPage + 1);
    }

    handleLast() {
        this.page = this.totalPages;
    }

    handleRefresh() {
        this.load();
    }

    // Old: this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId, objectApiName: 'Proposal__c', actionName: 'view' } });
    // (it opened the record in the same tab). The record page now opens in a new browser tab.
    async openRecordInNewTab(recordId, objectApiName) {
        const url = await this[NavigationMixin.GenerateUrl]({
            type: 'standard__recordPage',
            attributes: { recordId, objectApiName, actionName: 'view' }
        });
        window.open(url, '_blank');
    }

    handleOpenProposal(event) {
        this.openRecordInNewTab(event.currentTarget.dataset.proposalId, 'Proposal__c');
    }

    // the applicant name opens the coordinator's Contact in a new tab
    handleOpenContact(event) {
        this.openRecordInNewTab(event.currentTarget.dataset.contactId, 'Contact');
    }

    handleOpenPayments(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showPaymentsModal = true;
    }

    handleOpenReview(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showReviewModal = true;
    }

    handleCloseReview() {
        this.showReviewModal = false;
        this.selectedProposalId = undefined;
    }

    // Saving sends the proposal to the Finance Manager: close the popup and reload so it moves to the Under FM tab.
    handleReviewSaved() {
        this.handleCloseReview();
        this.load();
    }

    handleOpenFmReview(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showFmReviewModal = true;
    }

    handleCloseFmReview() {
        this.showFmReviewModal = false;
        this.selectedProposalId = undefined;
    }

    // Submitting makes the proposal Finance Manager Approved: close the popup and reload so it leaves the Under FM tab.
    handleFmReviewSaved() {
        this.handleCloseFmReview();
        this.load();
    }

    handleOpenExpenses(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showExpensesModal = true;
    }

    handleCloseExpenses() {
        this.showExpensesModal = false;
        this.selectedProposalId = undefined;
    }

    handleOpenExpenseReport(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showExpenseReportModal = true;
    }

    handleCloseExpenseReport() {
        this.showExpenseReportModal = false;
        this.selectedProposalId = undefined;
    }

    handleClosePayments() {
        this.showPaymentsModal = false;
        this.selectedProposalId = undefined;
        // payments may have been recorded in the popup
        this.load();
    }
}