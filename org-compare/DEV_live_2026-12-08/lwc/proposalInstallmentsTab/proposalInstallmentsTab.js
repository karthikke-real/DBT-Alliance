import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getAwardProposals from '@salesforce/apex/FinanceInstallmentsController.getAwardProposals';
import getPendingProposals from '@salesforce/apex/FinancePaymentReviewController.getPendingProposals';
import getFoPaymentProposals from '@salesforce/apex/FinanceInstallmentsController.getFoPaymentProposals';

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
// Payments__c.Status__c of a single payment (Under FO > Payments sub-tab)
const PAYMENT_RECORD_BADGE = {
    Success: 'fi-badge fi-badge_success',
    Pending: 'fi-badge fi-badge_warning',
    'In Progress': 'fi-badge fi-badge_lightblue',
    Failed: 'fi-badge fi-badge_error'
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
    // Under FM sub-tabs: 'installments' (the list Under FM showed before) or 'payments'
    fmSubTab = 'installments';

    // Under FM > Payments sub-tab: proposals with a Pending payment reviewed by the Financial Officer (FinancePaymentReviewController)
    payRows = [];
    payLoading = true;
    payError;
    // Under FO sub-tabs: 'installments' (the list Under FO showed before) or 'payments' (Award proposals that have payments)
    foSubTab = 'installments';
    foPayRows = [];
    foPayLoading = true;
    foPayError;
    payScheme = '';
    payStage = '';
    paySearch = '';
    payPage = 1;
    showPayReviewModal = false;

    sortKey = 'proposalNumber';
    sortDirection = 'desc';
    page = 1;

    showPaymentsModal = false;
    showExpensesModal = false;
    showExpenseReportModal = false;
    showReviewModal = false;
    showFmReviewModal = false;
    selectedProposalId;

    // Which side of the screen this instance shows: 'fo' (Finance Officer - the Under FO data, default), 'fm' (Finance Manager - the
    // Under FM data) or 'both' (the old screen with the Under FO / Under FM pills). Set by the tab / wrapper that hosts it.
    @api role = 'fo';

    get showRolePills() {
        return this.role === 'both';
    }

    get showRoleRefresh() {
        return !this.showRolePills;
    }

    get pageTitle() {
        if (this.role === 'fm') {
            return "Finance Manager's Dashboard";
        }
        return this.role === 'fo' ? "Finance Officer's Dashboard" : 'Installments';
    }

    connectedCallback() {
        if (this.role === 'fm') {
            this.activeTab = 'fm';
        } else if (this.role === 'fo') {
            this.activeTab = 'fo';
        }
        this.load();
        this.loadPayments();
        this.loadFoPayments();
    }

    async loadFoPayments() {
        this.foPayError = undefined;
        // keep the table on screen while reloading after the popup closes
        this.foPayLoading = this.foPayRows.length === 0;
        try {
            this.foPayRows = await getFoPaymentProposals();
        } catch (e) {
            this.foPayError = e?.body?.message || e?.message || 'Could not load the payments.';
        } finally {
            this.foPayLoading = false;
        }
    }

    async loadPayments() {
        this.payError = undefined;
        // keep the table on screen while reloading after the popup closes
        this.payLoading = this.payRows.length === 0;
        try {
            this.payRows = await getPendingProposals();
        } catch (e) {
            this.payError = e?.body?.message || e?.message || 'Could not load the payments.';
        } finally {
            this.payLoading = false;
        }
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
    // Old: return this.rows.filter((row) => row.grantStatus !== FM_GRANT_STATUS);  (a proposal sent to the Finance Manager left this tab)
    // The Finance Officer keeps seeing every proposal: the ones already with the Finance Manager are read only (View Installments).
    get foRows() {
        return this.rows;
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

    // All / Pending / Submitted shown as a button group (the "Pending with FO" style labels stay in FO_FILTER_OPTIONS as tooltips)
    segmentOptions(options, selectedValue) {
        const short = { all: 'All', pending: 'Pending', submitted: 'Submitted' };
        return ['all', 'pending', 'submitted'].map((value) => ({
            value,
            label: short[value],
            className: value === selectedValue ? 'fi-seg-btn fi-seg-btn_active' : 'fi-seg-btn'
        }));
    }

    handleStatusToggle(event) {
        this[event.currentTarget.dataset.filter] = event.currentTarget.dataset.value;
        this.page = 1;
    }

    get showFoFilter() {
        return this.activeTab === 'fo';
    }

    get foFilterOptions() {
        return this.segmentOptions(FO_FILTER_OPTIONS, this.selectedFoFilter);
    }

    get showFmFilter() {
        return this.activeTab === 'fm';
    }

    get fmFilterOptions() {
        return this.segmentOptions(FM_FILTER_OPTIONS, this.selectedFmFilter);
    }

    get isFoTab() {
        return this.activeTab === 'fo';
    }

    get isFmTab() {
        return this.activeTab === 'fm';
    }

    get showFmPayments() {
        return this.isFmTab && this.fmSubTab === 'payments';
    }

    get showFoPayments() {
        return this.isFoTab && this.foSubTab === 'payments';
    }

    // filters, search and the table are the Yearly Installments view; they are hidden on the Payments sub-tabs
    get showListControls() {
        return !this.showFmPayments && !this.showFoPayments && !this.showServiceRequests;
    }

    // Service Request Approvals sub-tab of Under FO / Under FM (empty placeholder for now)
    get showServiceRequests() {
        return (this.isFoTab && this.foSubTab === 'requests') || (this.isFmTab && this.fmSubTab === 'requests');
    }

    get foRequestsSubTabClass() {
        return this.foSubTab === 'requests' ? 'fi-subtab fi-subtab_active' : 'fi-subtab';
    }

    get fmRequestsSubTabClass() {
        return this.fmSubTab === 'requests' ? 'fi-subtab fi-subtab_active' : 'fi-subtab';
    }

    // either Payments sub-tab (Under FM or Under FO) shares the scheme / stage / search filters and the pager
    get showPayFilters() {
        return this.showFmPayments || this.showFoPayments;
    }

    // ---- Under FO sub-tabs
    get foInstallmentsSubTabClass() {
        return this.foSubTab === 'installments' ? 'fi-subtab fi-subtab_active' : 'fi-subtab';
    }

    get foPaymentsSubTabClass() {
        return this.foSubTab === 'payments' ? 'fi-subtab fi-subtab_active' : 'fi-subtab';
    }

    get foPayCountLabel() {
        return `${this.foPayRows.length}`;
    }

    // the rows the Payments sub-tab on screen works on
    get currentPayRows() {
        return this.showFoPayments ? this.foPayRows : this.payRows;
    }

    get currentPayLoading() {
        return this.showFoPayments ? this.foPayLoading : this.payLoading;
    }

    get currentPayError() {
        return this.showFoPayments ? this.foPayError : this.payError;
    }

    // ---- Payments sub-tabs (Under FM and Under FO)
    get payCountLabel() {
        return `${this.payRows.length}`;
    }

    get paySchemeOptions() {
        const names = [...new Set(this.currentPayRows.map((row) => row.schemeName).filter(Boolean))].sort();
        return [{ label: 'All Scheme Items', value: '', selected: this.payScheme === '' }].concat(
            names.map((name) => ({ label: name, value: name, selected: this.payScheme === name }))
        );
    }

    get payStageOptions() {
        const names = [...new Set(this.currentPayRows.map((row) => row.applicationStage).filter(Boolean))].sort();
        return [{ label: 'All Application Stages', value: '', selected: this.payStage === '' }].concat(
            names.map((name) => ({ label: name, value: name, selected: this.payStage === name }))
        );
    }

    get payFilteredRows() {
        const key = this.paySearch.trim().toLowerCase();
        return this.currentPayRows.filter((row) => {
            if (this.payScheme && row.schemeName !== this.payScheme) {
                return false;
            }
            if (this.payStage && row.applicationStage !== this.payStage) {
                return false;
            }
            if (!key) {
                return true;
            }
            return [row.proposalNumber, row.applicantName, row.schemeName, row.applicationStage].some((value) =>
                (value || '').toLowerCase().includes(key)
            );
        });
    }

    get payTotalRows() {
        return this.payFilteredRows.length;
    }

    get payTotalPages() {
        return Math.max(1, Math.ceil(this.payTotalRows / PAGE_SIZE));
    }

    get payCurrentPage() {
        return Math.min(this.payPage, this.payTotalPages);
    }

    get payPageRows() {
        const start = (this.payCurrentPage - 1) * PAGE_SIZE;
        return this.payFilteredRows.slice(start, start + PAGE_SIZE).map((row) => ({
            ...row,
            applicantLabel: row.applicantName || '—',
            stageLabel: row.applicationStage || '—',
            stageClass: STAGE_BADGE[row.applicationStage] || 'fi-badge fi-badge_neutral',
            hasStage: !!row.applicationStage,
            requestedLabel: this.formatMoney(row.requestedAmount),
            approvedLabel: this.formatMoney(row.totalApprovedAmount),
            pendingAmountLabel: this.formatMoney(row.pendingAmount),
            paidAmountLabel: this.formatMoney(row.paidAmount),
            latestStatusLabel: row.latestPaymentStatus || '—',
            latestStatusClass: PAYMENT_RECORD_BADGE[row.latestPaymentStatus] || 'fi-badge fi-badge_neutral',
            latestModeLabel: row.latestPaymentMode || '—',
            // Under FO > Payments: the Payments popup (proposalInstallments) opens only once the Finance Manager has approved the schedule
            showFoPayments: !!row.grantStatus && !REVIEW_GRANT_STATUSES.includes(row.grantStatus)
        }));
    }

    get payShowEmpty() {
        return !this.currentPayLoading && !this.currentPayError && this.payTotalRows === 0;
    }

    get payRangeLabel() {
        if (!this.payTotalRows) {
            return 'Showing 0 entries';
        }
        const start = (this.payCurrentPage - 1) * PAGE_SIZE + 1;
        const end = Math.min(this.payCurrentPage * PAGE_SIZE, this.payTotalRows);
        return `Showing ${start} to ${end} of ${this.payTotalRows} entr${this.payTotalRows === 1 ? 'y' : 'ies'}`;
    }

    get payIsFirstPage() {
        return this.payCurrentPage <= 1;
    }

    get payIsLastPage() {
        return this.payCurrentPage >= this.payTotalPages;
    }

    get payPageLabel() {
        return `${this.payCurrentPage} / ${this.payTotalPages}`;
    }

    get fmInstallmentsSubTabClass() {
        return this.fmSubTab === 'installments' ? 'fi-subtab fi-subtab_active' : 'fi-subtab';
    }

    get fmPaymentsSubTabClass() {
        return this.fmSubTab === 'payments' ? 'fi-subtab fi-subtab_active' : 'fi-subtab';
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
            // with the Finance Manager already: the popup opens read only
            reviewLabel: row.grantStatus === FM_GRANT_STATUS ? 'View Installments' : 'Review Installments',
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
            this.fmSubTab = 'installments';
            this.foSubTab = 'installments';
            this.payScheme = '';
            this.payStage = '';
            this.paySearch = '';
            this.payPage = 1;
            this.page = 1;
        }
    }

    handleFoSubTab(event) {
        this.foSubTab = event.currentTarget.dataset.subtab;
        this.payScheme = '';
        this.payStage = '';
        this.paySearch = '';
        this.payPage = 1;
        if (this.foSubTab === 'payments') {
            this.loadFoPayments();
        }
    }

    handleFmSubTab(event) {
        this.fmSubTab = event.currentTarget.dataset.subtab;
        if (this.fmSubTab === 'payments') {
            this.loadPayments();
        }
    }

    handleFilterChange(event) {
        const field = event.currentTarget.dataset.filter;
        this[field] = event.target.value;
        this.page = 1;
        this.payPage = 1;
    }

    handlePaySearch(event) {
        this.paySearch = event.target.value || '';
        this.payPage = 1;
    }

    handlePayFirst() {
        this.payPage = 1;
    }

    handlePayPrevious() {
        this.payPage = Math.max(1, this.payCurrentPage - 1);
    }

    handlePayNext() {
        this.payPage = Math.min(this.payTotalPages, this.payCurrentPage + 1);
    }

    handlePayLast() {
        this.payPage = this.payTotalPages;
    }

    handleOpenPayReview(event) {
        this.selectedProposalId = event.currentTarget.dataset.proposalId;
        this.showPayReviewModal = true;
    }

    handleClosePayReview() {
        this.showPayReviewModal = false;
        this.selectedProposalId = undefined;
    }

    // Submitting changes the Approval Status of the payments: close the popup and reload so the decided proposals leave the list.
    handlePayReviewSaved() {
        this.handleClosePayReview();
        this.loadPayments();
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
        this.loadPayments();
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
        this.loadFoPayments();
        // a Pending payment saved by the Financial Officer shows up in Under FM > Payments
        this.loadPayments();
    }
}