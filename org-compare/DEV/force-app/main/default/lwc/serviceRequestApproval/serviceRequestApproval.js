import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getServiceRequests from '@salesforce/apex/ServiceRequestApprovalController.getServiceRequests';
import getEquipmentBudgets from '@salesforce/apex/ServiceRequestApprovalController.getEquipmentBudgets';
import getStaffBudgets from '@salesforce/apex/ServiceRequestApprovalController.getStaffBudgets';
import getDocuments from '@salesforce/apex/ServiceRequestApprovalController.getDocuments';
import getRequestTypeValues from '@salesforce/apex/ServiceRequestApprovalController.getRequestTypeValues';
import decide from '@salesforce/apex/ServiceRequestApprovalController.decide';

const PENDING = 'Pending';
const UNDER_APPROVAL = 'Under Approval';
// statuses still waiting for a decision: these rows get the Accept / Reject buttons
const ACTIONABLE_STATUSES = [PENDING, UNDER_APPROVAL];
const ACCEPT = 'Accept';
const REJECT = 'Reject';
const PAGE_SIZES = [10, 25, 50];
const MAX_PAGE_BUTTONS = 5;

// ---- column building blocks ----
// type: proposal (icon + id), status (badge), visit (link to the Visit), long (clamped text), date, money, text.
const PROPOSAL = { key: 'proposalId', label: 'Proposal Id', type: 'proposal' };
const APPLICANT = { key: 'applicantName', label: 'Applicant Name', type: 'text' };
const STATUS = { key: 'status', label: 'Status', type: 'status' };
const REQUEST_TYPE = { key: 'requestType', label: 'Request Type', type: 'text' };
const REQUEST_NAME = { key: 'name', label: 'Service Request Name', type: 'request' };
const CREATED_DATE = { key: 'createdDate', label: 'Created Date', type: 'date' };

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });

// 'yyyy-MM-dd' -> '12 Oct 2026' (no Date object, so no timezone shift)
function formatDate(iso) {
    if (!iso) {
        return '';
    }
    const [y, m, d] = iso.split('-');
    return `${parseInt(d, 10)} ${MONTHS[parseInt(m, 10) - 1]} ${y}`;
}

// ---- one tab per Request Type (key = the Request_Type__c picklist value) ----
// Request Type is not a column on a tab of its own (it is the tab); "documents" adds the User Documents (View) column.
// Any type without a tab falls under "Other" so no request is hidden.
const OTHER_TAB = 'other';
const LEAVE_COLUMNS = [
    PROPOSAL,
    APPLICANT,
    STATUS,
    { key: 'fromDate', label: 'Start Date', type: 'date' },
    { key: 'toDate', label: 'End Date', type: 'date' },
    { key: 'rejoinDate', label: 'Rejoin Date', type: 'date' },
    // Old: { key: 'justification', label: 'Justification', type: 'long' }  (Justification_for_Extension__c)
    { key: 'justificationReason', label: 'Justification Reason', type: 'long' },
    REQUEST_NAME
];
const TABS = [
    {
        key: 'Work Outside Host Institution (WOHI) - Date Change',
        label: 'WOHI - Date Change',
        title: 'Work Outside Host Institution (WOHI) - Date Change',
        // the Collaborator Visit with its current (Start/End) and requested (New Start/New End) dates
        proposalLink: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'visitName', label: 'WOHI-Collaborator Visit', type: 'visit' },
            { key: 'startDate', label: 'Old Start Date', type: 'date' },
            { key: 'endDate', label: 'Old End Date', type: 'date' },
            { key: 'newStartDate', label: 'New Start Date', type: 'date' },
            { key: 'newEndDate', label: 'New End Date', type: 'date' },
            REQUEST_NAME
        ]
    },
    {
        key: 'External Sponsor Modification (WOHI)',
        label: 'External Sponsor Modification (WOHI)',
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'dropReplaceSponsor', label: 'Drop / Replace External Sponsor', type: 'text' },
            REQUEST_TYPE,
            REQUEST_NAME
        ]
    },
    { key: 'Maternity', label: 'Maternity', documents: true, columns: LEAVE_COLUMNS },
    { key: 'Sickness', label: 'Sickness', documents: true, columns: LEAVE_COLUMNS },
    {
        key: 'Joining Report',
        label: 'Joining Report',
        documents: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'supportJoiningAt', label: 'Support Joining At', type: 'text' },
            { key: 'joinedDate', label: 'Joined On', type: 'date' },
            { key: 'organizationName', label: 'Name of Organization', type: 'text' },
            { key: 'designation', label: 'Designation', type: 'text' },
            { key: 'grossMonthlySalary', label: 'Gross Monthly Salary', type: 'money' },
            REQUEST_NAME
        ]
    },
    {
        // the picklist value has typographic quotes: General Request (“Any Other”)
        key: 'General Request (\u201cAny Other\u201d)',
        label: 'General Request',
        title: 'General Request (\u201cAny Other\u201d)',
        documents: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'generalRequestType', label: 'Request Type', type: 'long' },
            { key: 'details', label: 'Details', type: 'long' },
            REQUEST_NAME
        ]
    },
    {
        key: 'Ethics Approval Management',
        label: 'Ethics Approval Management',
        documents: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'iecReferenceNumber', label: 'IEC Reference / Communication No.', type: 'text' },
            { key: 'institutionName', label: 'Institution (Work / Study)', type: 'text' },
            { key: 'natureOfWork', label: 'Nature of Work / Type of Study', type: 'text' },
            { key: 'fromDate', label: 'Approval Valid From', type: 'date' },
            { key: 'toDate', label: 'Approval Valid To', type: 'date' },
            { key: 'acknowledgementDeclaration', label: 'Declaration Acknowledged', type: 'boolean' },
            REQUEST_NAME
        ]
    },
    {
        key: 'Extension Request',
        label: 'Extension Request',
        documents: true,
        columns: [PROPOSAL, APPLICANT, STATUS, { key: 'justification', label: 'Justification', type: 'long' }, REQUEST_NAME]
    },
    {
        key: 'Equipment Modification',
        label: 'Equipment Modification',
        documents: true,
        detail: 'equipment',
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'changeProposed', label: 'Change Proposed', type: 'text' },
            { key: 'targetBudgetHead', label: 'Target Budget Head', type: 'text' },
            { key: 'amountRequired', label: 'Amount Required', type: 'money' },
            { key: 'changeDetails', label: 'Change Requested & Justification', type: 'long' },
            { key: 'additionalFunds', label: 'Additional Funds Required', type: 'long' },
            REQUEST_NAME
        ]
    },
    {
        key: 'Staff Modification',
        label: 'Staff Modification',
        documents: true,
        detail: 'staff',
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'changeProposedForStaff', label: 'Change Proposed', type: 'text' },
            { key: 'targetBudgetHead', label: 'Target Budget Head', type: 'text' },
            { key: 'amountRequired', label: 'Amount Required', type: 'money' },
            { key: 'reallocationPlan', label: 'Reallocation Plan & Impact', type: 'long' },
            { key: 'specificChange', label: 'Specific Change Proposed', type: 'long' },
            { key: 'changeDetails', label: 'Detailed Justification', type: 'long' },
            REQUEST_NAME
        ]
    },
    {
        key: 'Host Institution Transfer (HIT)',
        label: 'Host Institution Transfer',
        title: 'Host Institution Transfer (HIT)',
        documents: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'newHostInstitution', label: 'Proposed New Host Institution (NHI)', type: 'text' },
            { key: 'department', label: 'Department', type: 'text' },
            { key: 'city', label: 'City/Town', type: 'text' },
            { key: 'state', label: 'State', type: 'text' },
            { key: 'country', label: 'Country', type: 'text' },
            { key: 'proposedStartDate', label: 'Proposed Start Date in NHI', type: 'date' },
            { key: 'considerations', label: 'Considerations for Choosing Institution', type: 'long' },
            { key: 'infrastructure', label: 'Existing Infrastructure', type: 'long' },
            { key: 'transitionPlan', label: 'Transition Plan', type: 'long' },
            { key: 'sponsorName', label: 'Sponsor at NHI', type: 'text' },
            { key: 'supervisorName', label: 'Fellowship Supervisor at NHI', type: 'text' },
            REQUEST_NAME
        ]
    },
    {
        key: 'Transfer Funds',
        label: 'Transfer Funds',
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'fromBudgetHead', label: 'From Budget Head', type: 'text' },
            { key: 'toBudgetHead', label: 'To Budget Head', type: 'text' },
            { key: 'amountInr', label: 'Amount (INR)', type: 'money' },
            { key: 'justificationReason', label: 'Justification Reason', type: 'long' },
            REQUEST_NAME
        ]
    },
    {
        key: 'Closure of Grant',
        label: 'Closure of Grant',
        documents: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            STATUS,
            { key: 'closureDate', label: 'Fellowship Closure Date', type: 'date' },
            REQUEST_NAME
        ]
    },
    {
        key: OTHER_TAB,
        label: 'Other',
        title: 'All other request types',
        columns: [PROPOSAL, APPLICANT, STATUS, REQUEST_TYPE, REQUEST_NAME]
    }
];
// the request types in the order of the portal's Request Type picklist; anything else sits under Other
const TYPE_ORDER = [
    'Work Outside Host Institution (WOHI) - Date Change',
    'External Sponsor Modification (WOHI)',
    'Maternity',
    'Host Institution Transfer (HIT)',
    'Extension Request',
    'Staff Modification',
    'Equipment Modification',
    'Transfer Funds',
    'Ethics Approval Management',
    'Joining Report',
    'General Request (\u201cAny Other\u201d)',
    'Closure of Grant',
    'Sickness'
];
// Old: every tab showed the Created Date as its own column, just before the Service Request Name.
// TABS.forEach((t) => {
//     const at = t.columns.indexOf(REQUEST_NAME);
//     t.columns.splice(at < 0 ? t.columns.length : at, 0, CREATED_DATE);
// });
// The Created Date now shows under the Service Request Name instead (see buildCell / the request cell in the html); the Created Date
// sort dropdown beside the refresh button still sorts by it.
const typeRank = (t) => (t.key === OTHER_TAB ? TYPE_ORDER.length : TYPE_ORDER.indexOf(t.key));
TABS.sort((a, b) => typeRank(a) - typeRank(b));
// Old: const KNOWN_TYPES = new Set(TABS.filter((t) => t.key !== OTHER_TAB).map((t) => t.key));
// The tab list is now built from the Request Type picklist at load time (see buildTabs in the class).
const DEFINED_TABS = new Map(TABS.filter((t) => t.key !== OTHER_TAB).map((t) => [t.key, t]));
const OTHER_DEFINITION = TABS.find((t) => t.key === OTHER_TAB);
// a picklist value with no custom columns gets this generic tab
const genericTab = (value) => ({
    key: value,
    label: value,
    title: value,
    columns: [PROPOSAL, APPLICANT, STATUS, REQUEST_TYPE, REQUEST_NAME]
});
// text fields the search box looks in, across every tab
const SEARCH_KEYS = [
    'proposalId',
    'applicantName',
    'status',
    'requestType',
    'name',
    'visitName',
    'justification',
    'supportJoiningAt',
    'organizationName',
    'designation',
    'generalRequestType',
    'details',
    'fromBudgetHead',
    'toBudgetHead',
    'justificationReason',
    'newHostInstitution',
    'department',
    'city',
    'state',
    'country',
    'considerations',
    'infrastructure',
    'transitionPlan',
    'sponsorName',
    'supervisorName',
    'dropReplaceSponsor',
    'changeProposedForStaff',
    'targetBudgetHead',
    'reallocationPlan',
    'specificChange',
    'changeDetails',
    'changeProposed',
    'additionalFunds',
    'iecReferenceNumber',
    'institutionName',
    'natureOfWork'
];

// Lists every Service Request with its Proposal Id and Applicant. A Pending request can be Accepted or Rejected
// (Status__c = Accept / Reject); Reject asks for a reason, saved to Rejection_Reason__c. Search, sort and paging
// run client-side over the rows Apex returns.
export default class ServiceRequestApproval extends NavigationMixin(LightningElement) {
    isLoading = true;
    isSaving = false;
    error;
    allRows = [];

    searchTerm = '';
    // Old: activeTab = TABS[0].key; (static list)
    tabList = TABS;
    activeTab = TABS[0].key;
    sortBy = 'name';
    sortDirection = 'asc';
    pageSize = 10;
    pageNumber = 1;

    // documents dialog
    docsRow;
    docs = [];
    docsLoading = false;
    docsError;

    // Staff / Equipment Modification dialog (old and new records)
    detailColumns = [];
    staffRow;
    oldStaff = [];
    newStaff = [];
    staffLoading = false;
    staffError;

    // confirmation dialog
    dialogRow;
    dialogDecision;
    reasonText = '';
    reasonError;

    connectedCallback() {
        this.load();
    }

    errorMessage(e, fallback) {
        return e?.body?.message || e?.message || fallback;
    }

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            // picklist values drive the tabs; if they can't be read, fall back to the built-in types
            let picklistValues = [];
            try {
                picklistValues = await getRequestTypeValues();
            } catch (e) {
                picklistValues = [];
            }
            this.buildTabs(picklistValues);
            this.allRows = await getServiceRequests();
        } catch (e) {
            this.error = this.errorMessage(e, 'Unable to load Service Requests.');
            this.allRows = [];
        } finally {
            this.isLoading = false;
        }
    }

    // ---- derived data ----
    // rows matching the search box, across every tab (drives the tab counts)
    get searchedRows() {
        const term = this.searchTerm.trim().toLowerCase();
        if (!term) {
            return this.allRows;
        }
        return this.allRows.filter((r) => SEARCH_KEYS.some((k) => String(r[k] ?? '').toLowerCase().includes(term)));
    }

    // searched rows narrowed to the active tab
    get filteredRows() {
        return this.searchedRows.filter((r) => this.tabKeyFor(r) === this.activeTab);
    }

    // One tab per picklist value, in picklist order (custom columns where defined, generic otherwise), then Other
    // for any request whose type is no longer in the picklist.
    buildTabs(picklistValues) {
        const values = picklistValues && picklistValues.length ? picklistValues : [...DEFINED_TABS.keys()];
        const list = values.map((v) => DEFINED_TABS.get(v) || genericTab(v));
        list.push(OTHER_DEFINITION);
        this.tabList = list;
        if (!list.some((t) => t.key === this.activeTab)) {
            this.activeTab = list[0].key;
        }
    }

    tabKeyFor(row) {
        // Old: KNOWN_TYPES.has(row.requestType) ? row.requestType : OTHER_TAB
        return this.tabList.some((t) => t.key !== OTHER_TAB && t.key === row.requestType) ? row.requestType : OTHER_TAB;
    }

    get tabs() {
        const counts = {};
        this.searchedRows.forEach((r) => {
            const key = this.tabKeyFor(r);
            counts[key] = (counts[key] || 0) + 1;
        });
        return this.tabList.map((t) => {
            const count = counts[t.key] || 0;
            return {
                key: t.key,
                label: `${t.label} (${count})`,
                title: t.title || t.label,
                selected: t.key === this.activeTab
            };
        });
    }

    handleSelectTab(event) {
        this.activeTab = event.target.value;
        if (this.sortBy !== CREATED_DATE.key && !this.currentColumns.some((c) => c.key === this.sortBy)) {
            this.sortBy = 'name';
            this.sortDirection = 'asc';
        }
        this.pageNumber = 1;
    }

    get sortedRows() {
        const key = this.sortBy;
        const dir = this.sortDirection === 'asc' ? 1 : -1;
        return [...this.filteredRows].sort((a, b) => {
            // booleans sort as 0/1
            const ak = typeof a[key] === 'boolean' ? Number(a[key]) : a[key];
            const bk = typeof b[key] === 'boolean' ? Number(b[key]) : b[key];
            const aNum = typeof ak === 'number';
            const bNum = typeof bk === 'number';
            if (aNum || bNum) {
                // numbers (salary): blanks last
                const an = aNum ? ak : Number.POSITIVE_INFINITY;
                const bn = bNum ? bk : Number.POSITIVE_INFINITY;
                return an < bn ? -dir : an > bn ? dir : 0;
            }
            const av = (a[key] || '').toLowerCase();
            const bv = (b[key] || '').toLowerCase();
            return av < bv ? -dir : av > bv ? dir : 0;
        });
    }

    get totalPages() {
        return Math.max(1, Math.ceil(this.filteredRows.length / this.pageSize));
    }

    get currentPage() {
        return Math.min(this.pageNumber, this.totalPages);
    }

    get rows() {
        const start = (this.currentPage - 1) * this.pageSize;
        const columns = this.currentColumns;
        const proposalLink = !!this.currentTab.proposalLink;
        return this.sortedRows.slice(start, start + this.pageSize).map((r) => ({
            id: r.id,
            isPending: ACTIONABLE_STATUSES.includes(r.status),
            cells: columns.map((c) => this.buildCell(r, c, proposalLink))
        }));
    }

    buildCell(r, c, proposalLink) {
        const raw = r[c.key];
        let display = raw ?? '';
        if (c.type === 'date') {
            display = formatDate(raw);
        } else if (c.type === 'money') {
            display = typeof raw === 'number' ? money.format(raw) : '';
        } else if (c.type === 'boolean') {
            display = raw ? 'Yes' : 'No';
        }
        return {
            key: `${r.id}-${c.key}`,
            isProposal: c.type === 'proposal',
            proposalClass: 'composite-cell' + (proposalLink ? ' composite-cell_clickable' : ''),
            proposalRecordId: proposalLink ? r.proposalRecordId : undefined,
            isStatus: c.type === 'status',
            statusClass: 'slds-badge ' + this.statusBadgeClass(r.status),
            rejectionTitle: r.rejectionReason ? 'Rejection reason: ' + r.rejectionReason : '',
            isRequest: c.type === 'request',
            requestId: r.id,
            // shown under the Service Request Name
            createdLabel: c.type === 'request' ? formatDate(r.createdDate) : '',
            isVisit: c.type === 'visit',
            visitId: r.visitId,
            isLong: c.type === 'long',
            display,
            valueClass: 'composite-cell__value' + (c.type === 'text' ? ' slds-truncate' : '')
        };
    }

    statusBadgeClass(status) {
        if (status === ACCEPT) return 'slds-badge_success';
        if (status === REJECT) return 'slds-badge_error';
        if (status === PENDING) return 'slds-badge_warning';
        if (status === UNDER_APPROVAL) return 'slds-badge_lightblue';
        return 'slds-badge_neutral';
    }

    get currentTab() {
        return this.tabList.find((t) => t.key === this.activeTab) || this.tabList[this.tabList.length - 1];
    }

    // tabs that end with the User Documents column (View button)
    get hasDocumentsColumn() {
        return !!this.currentTab.documents;
    }

    get hasStaffColumn() {
        return !!this.currentTab.detail;
    }

    get detailHeader() {
        return this.currentTab.detail === 'equipment' ? 'Equipment' : 'Staff';
    }

    get currentColumns() {
        return this.currentTab.columns;
    }

    get columns() {
        return this.currentColumns.map((c) => {
            const active = c.key === this.sortBy;
            return {
                ...c,
                isActive: active,
                ariaSort: active ? (this.sortDirection === 'asc' ? 'ascending' : 'descending') : 'none',
                iconName: active && this.sortDirection === 'desc' ? 'utility:arrowdown' : 'utility:arrowup',
                iconClass: active ? 'sra-sort-icon sra-sort-icon_active' : 'sra-sort-icon'
            };
        });
    }

    get hasRows() {
        return this.filteredRows.length > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.hasRows;
    }

    get totalRecords() {
        return this.filteredRows.length;
    }

    get showingFrom() {
        return this.totalRecords ? (this.currentPage - 1) * this.pageSize + 1 : 0;
    }

    get showingTo() {
        return Math.min(this.totalRecords, this.currentPage * this.pageSize);
    }

    get pageSizeOptions() {
        return PAGE_SIZES.map((n) => ({ label: String(n), value: String(n), selected: n === this.pageSize }));
    }

    get pageNumbers() {
        let first = Math.max(1, this.currentPage - Math.floor(MAX_PAGE_BUTTONS / 2));
        const last = Math.min(this.totalPages, first + MAX_PAGE_BUTTONS - 1);
        first = Math.max(1, last - MAX_PAGE_BUTTONS + 1);
        const pages = [];
        for (let p = first; p <= last; p++) {
            pages.push({ value: String(p), variant: p === this.currentPage ? 'brand' : 'neutral' });
        }
        return pages;
    }

    get isFirstPage() {
        return this.currentPage <= 1;
    }

    get isLastPage() {
        return this.currentPage >= this.totalPages;
    }

    // ---- table handlers ----
    handleSearch(event) {
        this.searchTerm = event.target.value || '';
        this.pageNumber = 1;
    }

    handleSort(event) {
        const key = event.currentTarget.dataset.key;
        if (key === this.sortBy) {
            this.sortDirection = this.sortDirection === 'asc' ? 'desc' : 'asc';
        } else {
            this.sortBy = key;
            this.sortDirection = 'asc';
        }
        this.pageNumber = 1;
    }

    // "Created Date" sort dropdown beside the refresh button; shares sortBy / sortDirection with the column headers
    get createdSortOptions() {
        const current = this.sortBy === CREATED_DATE.key ? this.sortDirection : '';
        return [
            { value: '', label: 'Default' },
            { value: 'asc', label: 'Oldest first' },
            { value: 'desc', label: 'Newest first' }
        ].map((o) => ({ ...o, selected: o.value === current }));
    }

    handleCreatedSort(event) {
        const direction = event.target.value;
        if (direction) {
            this.sortBy = CREATED_DATE.key;
            this.sortDirection = direction;
        } else {
            this.sortBy = 'name';
            this.sortDirection = 'asc';
        }
        this.pageNumber = 1;
    }

    handlePageSize(event) {
        this.pageSize = parseInt(event.target.value, 10);
        this.pageNumber = 1;
    }

    handlePreviousPage() {
        this.pageNumber = Math.max(1, this.currentPage - 1);
    }

    handleNextPage() {
        this.pageNumber = Math.min(this.totalPages, this.currentPage + 1);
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

    // ---- documents dialog ----
    async handleViewDocuments(event) {
        const id = event.currentTarget.dataset.id;
        this.docsRow = this.allRows.find((r) => r.id === id);
        this.docs = [];
        this.docsError = undefined;
        this.docsLoading = true;
        try {
            const result = await getDocuments({ serviceRequestId: id });
            this.docs = result.map((d) => ({
                ...d,
                hasUrl: !!d.url,
                meta: [d.documentType, d.uploadStatus].filter(Boolean).join(' · ')
            }));
        } catch (e) {
            this.docsError = this.errorMessage(e, 'Unable to load documents.');
        } finally {
            this.docsLoading = false;
        }
    }

    closeDocuments() {
        this.docsRow = undefined;
        this.docs = [];
        this.docsError = undefined;
    }

    get showDocuments() {
        return !!this.docsRow;
    }

    get documentsTitle() {
        return `User Documents - ${this.docsRow?.name || ''}`;
    }

    get noDocuments() {
        return !this.docsLoading && !this.docsError && this.docs.length === 0;
    }

    // ---- staff dialog ----
    async handleViewStaff(event) {
        const id = event.currentTarget.dataset.id;
        const isEquipment = this.currentTab.detail === 'equipment';
        this.staffRow = this.allRows.find((r) => r.id === id);
        this.detailColumns = isEquipment
            ? ['Equipment', 'Quantity', 'Cost per Item', 'Total Charges', 'Status']
            : ['Staff Budget', 'Role', 'Salary', 'Start Date', 'End Date', 'Status'];
        this.oldStaff = [];
        this.newStaff = [];
        this.staffError = undefined;
        this.staffLoading = true;
        try {
            if (isEquipment) {
                const result = await getEquipmentBudgets({ serviceRequestId: id });
                this.oldStaff = result.oldEquipment.map((e) => this.equipmentCells(e));
                this.newStaff = result.newEquipment.map((e) => this.equipmentCells(e));
            } else {
                const result = await getStaffBudgets({ serviceRequestId: id });
                this.oldStaff = result.oldStaff.map((e) => this.staffCells(e));
                this.newStaff = result.newStaff.map((e) => this.staffCells(e));
            }
        } catch (e) {
            this.staffError = this.errorMessage(e, 'Unable to load details.');
        } finally {
            this.staffLoading = false;
        }
    }

    cellList(id, values) {
        return { id, cells: values.map((value, i) => ({ key: `${id}-${i}`, value })) };
    }

    staffCells(s) {
        return this.cellList(s.id, [
            s.name,
            s.role || '',
            typeof s.salary === 'number' ? money.format(s.salary) : '',
            formatDate(s.startDate),
            formatDate(s.endDate),
            s.status || ''
        ]);
    }

    equipmentCells(e) {
        return this.cellList(e.id, [
            e.name,
            e.quantity ?? '',
            typeof e.costPerItem === 'number' ? money.format(e.costPerItem) : '',
            typeof e.totalCharges === 'number' ? money.format(e.totalCharges) : '',
            e.status || ''
        ]);
    }

    closeStaff() {
        this.staffRow = undefined;
        this.oldStaff = [];
        this.newStaff = [];
        this.staffError = undefined;
    }

    get showStaff() {
        return !!this.staffRow;
    }

    get staffTitle() {
        return `${this.currentTab.label} - ${this.staffRow?.name || ''}`;
    }

    get detailHeaders() {
        return this.detailColumns.map((label) => ({ key: label, label }));
    }

    get staffChange() {
        return this.currentTab.detail === 'staff'
            ? (this.staffRow?.changeProposedForStaff || '').trim().toLowerCase()
            : '';
    }

    // "Add Staff" and "Remove Staff" replace nobody, so the Old table is left out
    get showOldStaff() {
        return this.staffChange !== 'add staff' && this.staffChange !== 'remove staff';
    }

    // For "Remove Staff" the request's Staff Budget is the one being removed, not a proposal
    get newStaffHeading() {
        return this.staffChange === 'remove staff' ? 'Staff being removed' : 'New (proposed)';
    }

    get hasOldStaff() {
        return this.oldStaff.length > 0;
    }

    get hasNewStaff() {
        return this.newStaff.length > 0;
    }

    get showStaffTables() {
        return !this.staffLoading && !this.staffError;
    }

    // ---- record navigation ----
    handleOpenProposal(event) {
        this.openRecord(event.currentTarget.dataset.id, 'Proposal__c');
    }

    handleOpenRequest(event) {
        this.openRecord(event.currentTarget.dataset.id, 'Service_Request__c');
    }

    handleOpenVisit(event) {
        this.openRecord(event.currentTarget.dataset.id, 'WOHI_Collaborator_Visit__c');
    }

    // opens the record in a new browser tab, so the list (tab, search, page) is not lost
    async openRecord(recordId, objectApiName) {
        if (!recordId) {
            return;
        }
        const url = await this[NavigationMixin.GenerateUrl]({
            type: 'standard__recordPage',
            attributes: { recordId, objectApiName, actionName: 'view' }
        });
        window.open(url, '_blank');
    }

    handleRefresh() {
        this.load();
    }

    // ---- confirmation dialog ----
    handleAccept(event) {
        this.openDialog(event.currentTarget.dataset.id, ACCEPT);
    }

    handleReject(event) {
        this.openDialog(event.currentTarget.dataset.id, REJECT);
    }

    openDialog(id, decision) {
        this.dialogRow = this.allRows.find((r) => r.id === id);
        this.dialogDecision = decision;
        this.reasonText = '';
        this.reasonError = undefined;
    }

    get showDialog() {
        return !!this.dialogRow;
    }

    get isRejectDialog() {
        return this.dialogDecision === REJECT;
    }

    get dialogTitle() {
        return this.isRejectDialog ? 'Reject Service Request' : 'Accept Service Request';
    }

    get dialogMessage() {
        const name = this.dialogRow?.name || '';
        return this.isRejectDialog
            ? `Reject ${name}? Please give a reason.`
            : `Accept ${name}?`;
    }

    get confirmLabel() {
        return this.isRejectDialog ? 'Reject' : 'Accept';
    }

    get confirmClass() {
        return 'sra-btn ' + (this.isRejectDialog ? 'sra-btn_danger' : 'sra-btn_accept');
    }

    handleReasonChange(event) {
        this.reasonText = event.target.value;
        this.reasonError = undefined;
    }

    closeDialog() {
        if (this.isSaving) {
            return;
        }
        this.dialogRow = undefined;
        this.dialogDecision = undefined;
        this.reasonText = '';
        this.reasonError = undefined;
    }

    async handleConfirm() {
        if (this.isRejectDialog && !this.reasonText.trim()) {
            this.reasonError = 'Rejection Reason is required.';
            return;
        }
        this.isSaving = true;
        try {
            await decide({
                serviceRequestId: this.dialogRow.id,
                decision: this.dialogDecision,
                rejectionReason: this.isRejectDialog ? this.reasonText.trim() : null
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Success',
                    message: `${this.dialogRow.name} ${this.isRejectDialog ? 'rejected' : 'accepted'}.`,
                    variant: 'success'
                })
            );
            this.isSaving = false;
            this.closeDialog();
            await this.load();
        } catch (e) {
            this.isSaving = false;
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Unable to save',
                    message: this.errorMessage(e, 'Something went wrong.'),
                    variant: 'error',
                    mode: 'sticky'
                })
            );
        }
    }
}