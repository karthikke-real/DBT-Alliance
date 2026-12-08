import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getServiceRequests from '@salesforce/apex/ServiceRequestApprovalController.getServiceRequests';
import getEquipmentBudgets from '@salesforce/apex/ServiceRequestApprovalController.getEquipmentBudgets';
import getStaffBudgets from '@salesforce/apex/ServiceRequestApprovalController.getStaffBudgets';
import getDocuments from '@salesforce/apex/ServiceRequestApprovalController.getDocuments';
import getVisitModificationDetails from '@salesforce/apex/ServiceRequestApprovalController.getVisitModificationDetails';
import getSponsorModificationDetails from '@salesforce/apex/ServiceRequestApprovalController.getSponsorModificationDetails';
import getRequestTypeValues from '@salesforce/apex/ServiceRequestApprovalController.getRequestTypeValues';
import returnRequest from '@salesforce/apex/ServiceRequestApprovalController.returnRequest';
import assignRequest from '@salesforce/apex/ServiceRequestApprovalController.assignRequest';
import getServiceRequestsAssignedTo from '@salesforce/apex/ServiceRequestApprovalController.getServiceRequestsAssignedTo';
import decide from '@salesforce/apex/ServiceRequestApprovalController.decide';
import isWohiDocumentPending from '@salesforce/apex/ServiceRequestApprovalController.isWohiDocumentPending';

const PENDING = 'Pending';
const UNDER_APPROVAL = 'Under Approval';
// statuses still waiting for a decision: these rows get the Accept / Reject buttons
const RETURN = 'Return';
const RESUBMITTED = 'Resubmitted';
const ACTIONABLE_STATUSES = [PENDING, UNDER_APPROVAL, RESUBMITTED];
const ACCEPT = 'Accept';
const VISIT_CHANGE_LABELS = { Dropped: 'Drop', Replaced: 'Replace' };
const VISIT_ACCEPTED = 'Accepted';
const SPONSOR_TYPE = 'External Sponsor Modification (WOHI)';
const REJECT = 'Reject';
const ASSIGN = 'Assign';
// Host Institution Transfer routing (Service_Request__c.Assigned_To__c)
const HIT_TYPE = 'Host Institution Transfer (HIT)';
const GRANT_TEAM = 'Grant Team';
const FINANCE_OFFICER = 'Finance Officer';
const FINANCE_MANAGER = 'Finance Manager';
const PAGE_SIZES = [10, 25, 50];
const MAX_PAGE_BUTTONS = 5;

// ---- column building blocks ----
// type: proposal (icon + id), status (badge), visit (link to the Visit), long (clamped text), date, money, text.
const PROPOSAL = { key: 'proposalId', label: 'Proposal Id', type: 'proposal' };
const APPLICANT = { key: 'applicantName', label: 'Applicant Name', type: 'text' };
const STATUS = { key: 'status', label: 'Status', type: 'status' };
const REQUEST_TYPE = { key: 'requestType', label: 'Request Type', type: 'text' };
// Old: label: 'Service Request Name'
const REQUEST_NAME = { key: 'name', label: 'Service Request No', type: 'request' };

// What the Status column shows for a decided request; Status__c itself keeps Accept / Reject / Return
const STATUS_LABELS = { Accept: 'Accepted', Reject: 'Rejected', Return: 'Returned' };
// What a HIT decision column (GM / FO / FM Approval Status) shows; the picklist keeps Approve / Reject / Return
const DECISION_LABELS = { Approve: 'Approved', Reject: 'Rejected', Return: 'Returned' };
const statusLabel = (status) => STATUS_LABELS[status] ?? status ?? '';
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

// External Sponsor Modification popup only: MM/DD/YYYY
function formatDateMdy(iso) {
    if (!iso) {
        return '';
    }
    const [y, m, d] = iso.split('-');
    return `${m.padStart(2, '0')}/${d.padStart(2, '0')}/${y}`;
}

const ENTITIES = { nbsp: ' ', amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };

// rich text -> plain text for a table cell: block breaks become spaces, tags are dropped, entities are decoded.
// The result is only ever rendered as text, never as markup.
function htmlToText(html) {
    return String(html || '')
        .replace(/<br\s*\/?>|<\/(p|div|li|tr|td|th|h[1-6])>/gi, ' ')
        .replace(/<\/?[a-z!][^>]*>/gi, '')
        .replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (match, code) => {
            if (code[0] !== '#') {
                return ENTITIES[code.toLowerCase()] ?? match;
            }
            const n = code[1].toLowerCase() === 'x' ? parseInt(code.slice(2), 16) : parseInt(code.slice(1), 10);
            return n <= 0x10ffff ? String.fromCodePoint(n) : match;
        })
        .replace(/\s+/g, ' ')
        .trim();
}

// ---- one tab per Request Type (key = the Request_Type__c picklist value) ----
// Request Type is not a column on a tab of its own (it is the tab); "documents" adds the User Documents (View) column.
// "viewDetails" instead puts a View button first in the Action column, opening the request (with its documents) in a popup.
// Any type without a tab falls under "Other" so no request is hidden.
const DATE_CHANGE_TYPE = 'Work Outside Host Institution (WOHI) - Date Change';
const VISIT_MOD_TYPE = 'WOHI Visit Modification';
const OTHER_TAB = 'other';
const TRANSFER_TYPE = 'Transfer Funds';
const CLOSURE_TYPE = 'Closure of Grant';
const JOINING_TYPE = 'Joining Report';
const JOINING_OPTIONS = ['Same Host Institution', 'Different Host Institution'];
// the upload questions of these forms, matched with Title__c of the User Document
const FORM_DOCUMENTS = {
    [CLOSURE_TYPE]: [
        { title: 'Sponsor Letter', label: 'Sponsor Letter' },
        { title: 'Audited Year-wise Financial Report', label: 'Audited Year-wise financial report' },
        { title: 'Audited End of Grant Spend Report', label: 'Audited End of Grant Spend report' }
    ],
    [JOINING_TYPE]: [
        { title: 'Contract Letter', label: 'Upload Contract Letter' },
        { title: 'Latest Payslip', label: 'Upload latest payslip' }
    ]
};
const ETHICS_TYPE = 'Ethics Approval Management';
const STAFF_TYPE = 'Staff Modification';
const EQUIPMENT_TYPE = 'Equipment Modification';
const GENERAL_TYPE = 'General Request (\u201cAny Other\u201d)';
// the justification is in the View popup
const LEAVE_COLUMNS = [
    PROPOSAL,
    APPLICANT,
    REQUEST_NAME,
    STATUS,
    { key: 'fromDate', label: 'Start Date', type: 'date' },
    { key: 'toDate', label: 'End Date', type: 'date' },
    { key: 'rejoinDate', label: 'Rejoin Date', type: 'date' }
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
            REQUEST_NAME,
            STATUS,
            { key: 'visitName', label: 'WOHI-Collaborator Visit', type: 'visit' },
            REQUEST_TYPE
            // Old also had Old Start / Old End / New Start / New End Date columns: the View popup shows the dates
        ]
    },
    {
        key: 'WOHI Visit Modification',
        label: 'WOHI Visit Modification',
        title: 'WOHI Visit Modification',
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            REQUEST_TYPE,
            { key: 'dropReplaceVisit', label: 'Drop / Replace Visit', type: 'text' }
            // Old also had a Justification Reason column
        ]
    },
    {
        key: 'External Sponsor Modification (WOHI)',
        label: 'External Sponsor Modification (WOHI)',
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'dropReplaceSponsor', label: 'Drop / Replace External Sponsor', type: 'text' },
            REQUEST_TYPE
        ]
    },
    { key: 'Maternity', label: 'Maternity', viewDetails: true, columns: LEAVE_COLUMNS },
    { key: 'Sickness', label: 'Sickness', viewDetails: true, columns: LEAVE_COLUMNS },
    {
        key: 'Joining Report',
        label: 'Joining Report',
        // designation, salary and the documents are in the View popup
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'supportJoiningAt', label: 'Support Joining At', type: 'text' },
            { key: 'joinedDate', label: 'Joined On', type: 'date' },
            { key: 'organizationName', label: 'Name of Organization', type: 'text' }
        ]
    },
    {
        // the picklist value has typographic quotes: General Request (“Any Other”)
        key: 'General Request (\u201cAny Other\u201d)',
        label: 'General Request',
        title: 'General Request (\u201cAny Other\u201d)',
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'generalRequestType', label: 'General Request Type', type: 'long', plainText: true }
        ]
    },
    {
        key: 'Ethics Approval Management',
        label: 'Ethics Approval Management',
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'iecReferenceNumber', label: 'IEC Reference / Communication No.', type: 'text' },
            { key: 'fromDate', label: 'Approval Valid From', type: 'date' },
            { key: 'toDate', label: 'Approval Valid To', type: 'date' }
        ]
    },
    {
        key: 'Extension Request',
        label: 'Extension Request',
        // Old: documents: true (a User Documents column); the letters are now in the View popup
        extensionView: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            REQUEST_TYPE,
            { key: 'proposalEndDate', label: 'Proposal End Date', type: 'date' },
            { key: 'extensionRequestedTo', label: 'Extension Requested To', type: 'date' }
        ]
    },
    {
        key: 'Equipment Modification',
        label: 'Equipment Modification',
        // the View popup is a hard coded layout for now (see the isEquipment block in the html)
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'changeProposed', label: 'Change Proposed', type: 'text' },
            { key: 'targetBudgetHead', label: 'Target Budget Head', type: 'text' },
            { key: 'amountRequired', label: 'Amount Required', type: 'money' }
        ]
    },
    {
        key: 'Staff Modification',
        label: 'Staff Modification',
        // the View popup is a hard coded layout for now (see the isStaff block in the html)
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'changeProposedForStaff', label: 'Change Proposed', type: 'text' },
            { key: 'targetBudgetHead', label: 'Target Budget Head', type: 'text' },
            { key: 'amountRequired', label: 'Amount Required', type: 'money' }
        ]
    },
    {
        key: 'Host Institution Transfer (HIT)',
        label: 'Host Institution Transfer',
        title: 'Host Institution Transfer (HIT)',
        // Old: documents: true (a User Documents column); the documents are in the View popup
        // a View button in the Action column opens the whole request (new host, participants, documents) in a popup
        hostTransferView: true,
        // Old columns also had the Proposed New Host Institution, Department, City/Town, State, Country, Proposed Start Date,
        // Considerations, Existing Infrastructure, Transition Plan, Sponsor and Supervisor at NHI: all are in the View popup
        columns: [PROPOSAL, APPLICANT, REQUEST_NAME, STATUS, REQUEST_TYPE]
    },
    {
        key: 'Transfer Funds',
        label: 'Transfer Funds',
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'fromBudgetHead', label: 'From Budget Head', type: 'text' },
            { key: 'toBudgetHead', label: 'To Budget Head', type: 'text' },
            { key: 'amountInr', label: 'Amount (INR)', type: 'money' }
        ]
    },
    {
        key: 'Closure of Grant',
        label: 'Closure of Grant',
        // the documents are in the View popup
        viewDetails: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'closureDate', label: 'Fellowship Closure Date', type: 'date' }
        ]
    },
    {
        key: 'Sponsor / Supervisor Change',
        label: 'Sponsor / Supervisor Change',
        title: 'Sponsor / Supervisor Change',
        // a View button in the Action column shows the replaced and the new Sponsor / Supervisor side by side in a popup
        participantChangeView: true,
        columns: [
            PROPOSAL,
            APPLICANT,
            REQUEST_NAME,
            STATUS,
            { key: 'participantRole', label: 'Role', type: 'text' },
            { key: 'replacedParticipant', label: 'Replaced Participant', type: 'text' },
            { key: 'newParticipant', label: 'New Participant', type: 'text' }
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
    'WOHI Visit Modification',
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
    'Sickness',
    'Sponsor / Supervisor Change'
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
    'dropReplaceVisit',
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
    // 'fo' / 'fm': the Finance Officer / Finance Manager view (Host Institution Transfer requests assigned to that team).
    // Unset: the Grant Team view (every request).
    @api role;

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

    // View Details dialog (tabs with viewDetails); its documents use the docs / docsLoading / docsError below
    detailsRow;
    // External Sponsor Modification View popup
    sponsorDetails;
    sponsorVisitsOpen = false;

    // Host Institution Transfer View popup
    hostTransferRow;

    // Sponsor / Supervisor Change View popup
    participantChangeRow;

    // Extension Request View popup
    extensionRow;

    // WOHI - Date Change popup
    dateChangeRow;
    dateChangeDocs = [];

    // WOHI Visit Modification popup
    visitModDetails;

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
    // the hover card of the "i" beside a Rejected / Returned / Resubmitted status
    infoCard;
    dialogDecision;
    documentPendingName;
    isCheckingDocument = false;
    dialogTarget;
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
            this.allRows = this.isFinanceView
                ? await getServiceRequestsAssignedTo({ assignedTo: this.viewAssignee })
                : await getServiceRequests();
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
        return this.allRows.filter(
            (r) =>
                SEARCH_KEYS.some((k) => String(r[k] ?? '').toLowerCase().includes(term)) ||
                statusLabel(r.status).toLowerCase().includes(term)
        );
    }

    // searched rows narrowed to the active tab
    get filteredRows() {
        return this.searchedRows.filter((r) => this.tabKeyFor(r) === this.activeTab);
    }

    // One tab per picklist value, in picklist order (custom columns where defined, generic otherwise), then Other
    // for any request whose type is no longer in the picklist.
    buildTabs(picklistValues) {
        if (this.isFinanceView) {
            // Finance Officer / Finance Manager only work Host Institution Transfer requests
            this.tabList = [DEFINED_TABS.get(HIT_TYPE)];
            this.activeTab = HIT_TYPE;
            return;
        }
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
            ...this.actionsFor(r),
            cells: columns.map((c) => this.buildCell(r, c, proposalLink))
        }));
    }

    // ---- Host Institution Transfer routing ----
    get isFinanceView() {
        return this.role === 'fo' || this.role === 'fm';
    }

    // the team this view belongs to (what Assigned To a request must have to show here)
    get viewAssignee() {
        if (this.role === 'fo') return FINANCE_OFFICER;
        if (this.role === 'fm') return FINANCE_MANAGER;
        return GRANT_TEAM;
    }

    // the team whose approval status a decision on this dialog's request is recorded against (Host Institution Transfer only)
    get hitApprover() {
        return this.dialogRow?.requestType === HIT_TYPE ? this.viewAssignee : null;
    }

    get showBanner() {
        return !this.isFinanceView;
    }

    // Which action buttons a row gets.
    //  Grant Team view: other types keep Accept / Reject / Return; a HIT still with the Grant Team gets "Move to Finance
    //   Officer" instead of Accept; a HIT already moved shows "Moved to <team>" and no buttons.
    //  Finance Officer view: Accept, Assign to Finance Manager, Reassign to Grant Team, Return, Reject.
    //  Finance Manager view: Accept, Reassign to Finance Officer, Reassign to Grant Team, Return, Reject.
    actionsFor(r) {
        const none = {
            showAccept: false,
            showMoveToFo: false,
            showAssignFm: false,
            showAssignFo: false,
            showAssignGt: false,
            showReject: false,
            showReturn: false,
            movedLabel: ''
        };
        if (!ACTIONABLE_STATUSES.includes(r.status)) {
            return none;
        }
        if (this.role === 'fo') {
            // already with the Finance Manager: same as the Grant Team view, just the "Moved to ..." label and View
            if (r.assignedTo && r.assignedTo !== FINANCE_OFFICER) {
                return { ...none, movedLabel: `Moved to ${r.assignedTo}` };
            }
            // Accept and Reassign to GT are hidden: the Finance Officer approves by assigning to the Finance Manager
            // return { ...none, showAccept: true, showAssignFm: true, showAssignGt: true, showReject: true, showReturn: true };
            return { ...none, showAssignFm: true, showReject: true, showReturn: true };
        }
        if (this.role === 'fm') {
            // Reassign to FO and Reassign to GT are hidden
            // return { ...none, showAccept: true, showAssignFo: true, showAssignGt: true, showReject: true, showReturn: true };
            return { ...none, showAccept: true, showReject: true, showReturn: true };
        }
        if (r.requestType !== HIT_TYPE) {
            return { ...none, showAccept: true, showReject: true, showReturn: true };
        }
        const assignee = r.assignedTo || GRANT_TEAM;
        if (assignee === GRANT_TEAM) {
            return { ...none, showMoveToFo: true, showReject: true, showReturn: true };
        }
        return { ...none, movedLabel: `Moved to ${assignee}` };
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
        } else if (c.plainText) {
            display = htmlToText(raw);
        } else if (c.type === 'status') {
            display = statusLabel(raw);
        } else if (c.type === 'decision') {
            // a team's HIT decision; blank counts as the picklist default
            display = DECISION_LABELS[raw] ?? (raw || 'Pending');
        }
        return {
            key: `${r.id}-${c.key}`,
            isProposal: c.type === 'proposal',
            proposalClass: 'composite-cell' + (proposalLink ? ' composite-cell_clickable' : ''),
            proposalRecordId: proposalLink ? r.proposalRecordId : undefined,
            // a HIT decision column (GT / FO / FM) is shown as a badge like the Status column, coloured by its own value
            isStatus: c.type === 'status' || c.type === 'decision',
            statusClass:
                'slds-badge ' +
                (c.type === 'decision' ? this.decisionBadgeClass(raw) : this.statusBadgeClass(r.status)),
            // the "i" icon beside the status: Reject -> reason, Return -> Need Clarification, Resubmitted -> Clarification Provided
            rowId: r.id,
            hasInfo: c.type === 'decision' ? false : this.statusInfoItems(r).length > 0,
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

    // What the "i" beside the status shows:
    //  Rejected -> Rejection Reason
    //  Returned -> Need Clarification
    //  Resubmitted -> Need Clarification (what the reviewer asked) and Clarification Provided (the applicant's reply)
    statusInfoItems(r) {
        const items = [];
        if (r.status === REJECT && r.rejectionReason) {
            items.push({ key: 'reason', label: 'Rejection Reason', text: r.rejectionReason });
        }
        if ((r.status === RETURN || r.status === RESUBMITTED) && r.needClarification) {
            items.push({ key: 'need', label: 'Clarification Asked', text: r.needClarification });
        }
        if (r.status === RESUBMITTED && r.clarificationProvided) {
            items.push({ key: 'provided', label: "Applicant's Reply", text: r.clarificationProvided });
        }
        return items;
    }

    // ---- status hover card ----
    showInfo(event) {
        const target = event.currentTarget;
        const row = this.allRows.find((r) => r.id === target.dataset.id);
        const items = row ? this.statusInfoItems(row) : [];
        if (!items.length) {
            this.infoCard = undefined;
            return;
        }
        const CARD_WIDTH = 340;
        const CARD_HEIGHT = 40 + items.length * 90; // rough, only used to decide whether to open upwards
        const rect = target.getBoundingClientRect();
        const left = Math.max(8, Math.min(rect.left - 16, window.innerWidth - CARD_WIDTH - 8));
        const openUp = rect.bottom + CARD_HEIGHT + 12 > window.innerHeight && rect.top > CARD_HEIGHT;
        const top = openUp ? rect.top - 8 : rect.bottom + 8;
        const tone = row.status === REJECT ? 'reject' : row.status === RESUBMITTED ? 'resubmitted' : 'return';
        this.infoCard = {
            title: statusLabel(row.status),
            requestName: row.name,
            items,
            cardClass: `sra-infocard sra-infocard_${tone}` + (openUp ? ' sra-infocard_up' : ''),
            style: `top:${top}px;left:${left}px;width:${CARD_WIDTH}px;`
        };
    }

    hideInfo() {
        this.infoCard = undefined;
    }

    decisionBadgeClass(value) {
        if (value === 'Approve') return 'slds-badge_success';
        if (value === 'Reject') return 'slds-badge_error';
        if (value === 'Return') return 'slds-badge_return';
        return 'slds-badge_warning'; // Pending
    }

    statusBadgeClass(status) {
        if (status === ACCEPT) return 'slds-badge_success';
        if (status === REJECT) return 'slds-badge_error';
        if (status === PENDING) return 'slds-badge_warning';
        if (status === UNDER_APPROVAL) return 'slds-badge_lightblue';
        if (status === RETURN) return 'slds-badge_return';
        if (status === RESUBMITTED) return 'slds-badge_resubmitted';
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

    get tableWrapClass() {
        return 'sra-table-wrap';
    }

    get detailHeader() {
        return this.currentTab.detail === 'equipment' ? 'Equipment' : 'Staff';
    }

    get currentColumns() {
        const base = this.currentTab.columns;
        if (this.currentTab.key !== HIT_TYPE) {
            return base;
        }
        // Host Institution Transfer: show each team's decision up to the viewer's own ("My Decision")
        const gt = { key: 'gmApprovalStatus', label: 'GT Decision', type: 'decision' };
        const fo = { key: 'foApprovalStatus', label: 'FO Decision', type: 'decision' };
        const fm = { key: 'fmApprovalStatus', label: 'FM Decision', type: 'decision' };
        const mine = (c) => ({ ...c, label: 'My Decision' });
        if (this.role === 'fo') {
            return [...base, gt, mine(fo)];
        }
        if (this.role === 'fm') {
            return [...base, gt, fo, mine(fm)];
        }
        return [...base, mine(gt)];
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

    // ---- Host Institution Transfer View popup ----
    get hasHostTransferView() {
        return !!this.currentTab.hostTransferView;
    }

    handleViewHostTransfer(event) {
        const id = event.currentTarget.dataset.id;
        this.hostTransferRow = this.allRows.find((r) => r.id === id);
    }

    closeHostTransfer() {
        this.hostTransferRow = undefined;
    }

    get showHostTransfer() {
        return !!this.hostTransferRow;
    }

    get hostTransferStartDate() {
        return formatDate(this.hostTransferRow?.proposedStartDate);
    }

    // ---- Sponsor / Supervisor Change View popup ----
    get hasParticipantChangeView() {
        return !!this.currentTab.participantChangeView;
    }

    handleViewParticipantChange(event) {
        const id = event.currentTarget.dataset.id;
        this.participantChangeRow = this.allRows.find((r) => r.id === id);
    }

    closeParticipantChange() {
        this.participantChangeRow = undefined;
    }

    get showParticipantChange() {
        return !!this.participantChangeRow;
    }

    // ---- Extension Request View popup ----
    get hasExtensionView() {
        return !!this.currentTab.extensionView;
    }

    handleViewExtension(event) {
        const id = event.currentTarget.dataset.id;
        this.extensionRow = this.allRows.find((r) => r.id === id);
    }

    closeExtension() {
        this.extensionRow = undefined;
    }

    get showExtension() {
        return !!this.extensionRow;
    }

    // ---- View Details dialog ----
    get hasViewDetails() {
        return !!this.currentTab.viewDetails;
    }

    get hasDateChangeView() {
        return this.currentTab.key === DATE_CHANGE_TYPE;
    }

    get hasVisitModificationView() {
        return this.currentTab.key === VISIT_MOD_TYPE;
    }

    async handleViewDetails(event) {
        const id = event.currentTarget.dataset.id;
        this.detailsRow = this.allRows.find((r) => r.id === id);
        this.sponsorDetails = undefined;
        this.sponsorVisitsOpen = true;
        if (this.detailsRow?.requestType === SPONSOR_TYPE) {
            // External Sponsor Modification: the sponsor's visits and the new collaboration come from the server; no documents section
            try {
                const result = await getSponsorModificationDetails({ serviceRequestId: id });
                this.sponsorDetails = {
                    ...result,
                    visits: (result.visits || []).map((v) => ({
                        ...v,
                        position: v.position || '—',
                        organisation: v.organisation || '—',
                        aim: v.aim || '—',
                        travelType: v.travelType || '—',
                        duration: v.duration ?? '—',
                        fromDate: formatDateMdy(v.startDate) || '—',
                        toDate: formatDateMdy(v.endDate) || '—'
                    }))
                };
            } catch (e) {
                this.sponsorDetails = { visits: [], loadError: this.errorMessage(e, 'Unable to load the sponsor details.') };
            }
            return;
        }
        // the Transfer Funds popup has no documents section; the Staff and Equipment Modification popups are hard coded for now
        if (![TRANSFER_TYPE, STAFF_TYPE, EQUIPMENT_TYPE].includes(this.detailsRow?.requestType)) {
            await this.loadDocuments(id);
        }
    }

    toggleSponsorVisits() {
        this.sponsorVisitsOpen = !this.sponsorVisitsOpen;
    }

    get sponsorVisitsIcon() {
        return this.sponsorVisitsOpen ? 'utility:chevrondown' : 'utility:chevronright';
    }

    // External Sponsor Modification popup (Replace shows the new WOHI Collaboration, Drop only the justification)
    get sponsor() {
        const s = this.sponsorDetails || {};
        const dash = (v) => v || '—';
        return {
            loaded: !!this.sponsorDetails,
            loadError: s.loadError,
            isReplace: s.dropReplace === 'Replace Existing Sponsor',
            isDrop: s.dropReplace === 'Drop Existing Sponsor',
            existingSponsorName: dash(s.existingSponsorName),
            visits: s.visits || [],
            hasVisits: !!(s.visits && s.visits.length),
            title: dash(s.title),
            firstName: dash(s.firstName),
            lastName: dash(s.lastName),
            email: dash(s.email),
            department: dash(s.department),
            currentPosition: dash(s.currentPosition),
            justificationLabel:
                s.dropReplace === 'Drop Existing Sponsor'
                    ? 'Justification for dropping the external sponsor'
                    : 'Justification for replacing the external sponsor',
            justification: s.justification || '',
            options: ['Replace Existing Sponsor', 'Drop Existing Sponsor'].map((label) => ({
                label,
                checked: s.dropReplace === label
            }))
        };
    }

    closeDetails() {
        this.sponsorDetails = undefined;
        this.detailsRow = undefined;
        this.docs = [];
        this.docsError = undefined;
    }

    get showDetails() {
        return !!this.detailsRow;
    }

    get details() {
        const row = this.detailsRow || {};
        return {
            title: `View Details - ${row.name || ''}`,
            activeGrant: row.proposalId || '—',
            requestType: row.requestType || '',
            isTransfer: row.requestType === TRANSFER_TYPE,
            isClosure: row.requestType === CLOSURE_TYPE,
            isJoining: row.requestType === JOINING_TYPE,
            hasFormDocuments: !!FORM_DOCUMENTS[row.requestType],
            joiningOptions: JOINING_OPTIONS.map((label) => ({ label, checked: row.supportJoiningAt === label })),
            joinedDate: formatDate(row.joinedDate) || '\u2014',
            organizationName: row.organizationName || '\u2014',
            designation: row.designation || '\u2014',
            grossMonthlySalary: row.grossMonthlySalary ?? '\u2014',
            closureDate: formatDate(row.closureDate) || '\u2014',
            isSponsor: row.requestType === SPONSOR_TYPE,
            isStaff: row.requestType === STAFF_TYPE,
            isEquipment: row.requestType === EQUIPMENT_TYPE,
            isEthics: row.requestType === ETHICS_TYPE,
            acknowledged: !!row.acknowledgementDeclaration,
            iecReferenceNumber: row.iecReferenceNumber || '—',
            institutionName: row.institutionName || '—',
            natureOfWork: row.natureOfWork || '—',
            isGeneral: row.requestType === GENERAL_TYPE,
            generalRequestType: row.generalRequestType || '',
            requestDetails: row.details || '',
            fromBudgetHead: row.fromBudgetHead || '—',
            toBudgetHead: row.toBudgetHead || '—',
            amountInr: row.amountInr ?? '—',
            from: formatDate(row.fromDate) || '—',
            to: formatDate(row.toDate) || '—',
            rejoinDate: formatDate(row.rejoinDate) || '—',
            // rich text from the portal: shown with lightning-formatted-rich-text, which sanitises it
            justification: row.justificationReason || ''
        };
    }

    // Closure of Grant / Joining Report popups: the request's documents under the question each was uploaded against
    get formDocumentGroups() {
        const questions = FORM_DOCUMENTS[this.detailsRow?.requestType] || [];
        const sameTitle = (doc, title) => (doc.title || '').trim().toLowerCase() === title.toLowerCase();
        const ready = !this.docsLoading && !this.docsError;
        const groups = questions.map(({ title, label }) => ({
            label,
            required: true,
            docs: this.docs.filter((d) => sameTitle(d, title))
        }));
        // anything uploaded under another title is still listed
        const others = this.docs.filter((d) => !questions.some(({ title }) => sameTitle(d, title)));
        if (others.length) {
            groups.push({ label: 'Other documents', required: false, docs: others });
        }
        return groups.map((g) => ({ ...g, isEmpty: ready && g.docs.length === 0 }));
    }

    // ---- documents dialog ----
    async handleViewDocuments(event) {
        const id = event.currentTarget.dataset.id;
        this.docsRow = this.allRows.find((r) => r.id === id);
        await this.loadDocuments(id);
    }

    async loadDocuments(id) {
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

    async handleViewDateChange(event) {
        const id = event.currentTarget.dataset.id;
        this.dateChangeRow = this.allRows.find((r) => r.id === id);
        this.dateChangeDocs = [];
        try {
            const result = await getDocuments({ serviceRequestId: id });
            this.dateChangeDocs = result.map((d) => ({
                ...d,
                documentLink: d.documentLink || d.url,
                url: d.documentLink || d.url
            }));
        } catch (e) {
            this.dateChangeDocs = [];
        }
    }

    closeDateChange() {
        this.dateChangeRow = undefined;
        this.dateChangeDocs = [];
    }

    get showDateChange() {
        return !!this.dateChangeRow;
    }

    get dateChangeStart() {
        return formatDate(this.dateChangeRow?.startDate);
    }

    get dateChangeEnd() {
        return formatDate(this.dateChangeRow?.endDate);
    }

    get dateChangeNewStart() {
        return formatDate(this.dateChangeRow?.newStartDate);
    }

    get dateChangeNewEnd() {
        return formatDate(this.dateChangeRow?.newEndDate);
    }

    async handleViewVisitModification(event) {
        const id = event.currentTarget.dataset.id;
        this.visitModDetails = undefined;
        try {
            const result = await getVisitModificationDetails({ serviceRequestId: id });
            const accepted = this.allRows.find((r) => r.id === id)?.status === ACCEPT;
            this.visitModDetails = {
                ...result,
                visits: (result.visits || []).map((v) => ({
                    ...v,
                    fromDate: formatDate(v.startDate),
                    toDate: formatDate(v.endDate),
                    duration: v.duration ?? '—',
                    position: v.position || '—',
                    organisation: v.organisation || '—',
                    aim: v.aim || '—',
                    // display only: while undecided the Visit's Change_Request__c reads as 'Drop' / 'Replace'; once the
                    // request is accepted and the Visit's Service Request Status is Accepted it reads 'Dropped' / 'Replaced'
                    changeRequest:
                        (accepted && v.changeDecision === VISIT_ACCEPTED ? v.changeRequest : VISIT_CHANGE_LABELS[v.changeRequest] || v.changeRequest) || '—',
                    serviceRequestStatus: v.serviceRequestStatus || '—'
                }))
            };
        } catch (e) {
            this.visitModDetails = {
                requestName: this.allRows.find((r) => r.id === id)?.name,
                visits: []
            };
        }
    }

    closeVisitModification() {
        this.visitModDetails = undefined;
    }

    get showVisitModification() {
        return !!this.visitModDetails;
    }

    // ---- confirmation dialog ----
    async handleAccept(event) {
        const id = event.currentTarget.dataset.id;
        const row = this.allRows.find((r) => r.id === id);
        if (row?.requestType === SPONSOR_TYPE) {
            if (this.isCheckingDocument) return;
            this.isCheckingDocument = true;
            try {
                // External Sponsor Modification (Replace only): no Accept until the new WOHI has submitted the required document
                if (await isWohiDocumentPending({ serviceRequestId: id })) {
                    this.documentPendingName = row.name;
                    return;
                }
            } catch (e) {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Unable to check the WOHI document',
                        message: this.errorMessage(e, 'Something went wrong.'),
                        variant: 'error'
                    })
                );
                return;
            } finally {
                this.isCheckingDocument = false;
            }
        }
        this.openDialog(id, ACCEPT);
    }

    // ---- "WOHI document not submitted" pop up ----
    get showDocumentPending() {
        return !!this.documentPendingName;
    }

    closeDocumentPending() {
        this.documentPendingName = undefined;
    }

    handleReject(event) {
        this.openDialog(event.currentTarget.dataset.id, REJECT);
    }

    handleReturn(event) {
        this.openDialog(event.currentTarget.dataset.id, RETURN);
    }

    handleAssign(event) {
        this.openDialog(event.currentTarget.dataset.id, ASSIGN, event.currentTarget.dataset.target);
    }

    openDialog(id, decision, target) {
        this.dialogRow = this.allRows.find((r) => r.id === id);
        this.dialogDecision = decision;
        this.dialogTarget = target;
        this.reasonText = '';
        this.reasonError = undefined;
    }

    get showDialog() {
        return !!this.dialogRow;
    }

    get isRejectDialog() {
        return this.dialogDecision === REJECT;
    }

    get isReturnDialog() {
        return this.dialogDecision === RETURN;
    }

    get isAssignDialog() {
        return this.dialogDecision === ASSIGN;
    }

    // the team the request is with now, shown beside the team it is being assigned to
    get assignFrom() {
        return this.viewAssignee;
    }

    get assignTo() {
        return this.dialogTarget;
    }

    get dialogTitle() {
        if (this.isAssignDialog) return `Approve and Assign to ${this.dialogTarget}`;
        if (this.isReturnDialog) return 'Return Service Request';
        return this.isRejectDialog ? 'Reject Service Request' : 'Accept Service Request';
    }

    get dialogMessage() {
        const name = this.dialogRow?.name || '';
        if (this.isAssignDialog) return `Approve ${name} and assign it to the ${this.dialogTarget}?`;
        if (this.isReturnDialog) return `Return ${name} to the applicant? Please say what needs clarification.`;
        return this.isRejectDialog
            ? `Reject ${name}? Please give a reason.`
            : `Accept ${name}?`;
    }

    get confirmLabel() {
        if (this.isAssignDialog) return 'Approve & Assign';
        if (this.isReturnDialog) return 'Return';
        return this.isRejectDialog ? 'Reject' : 'Accept';
    }

    get confirmClass() {
        return 'sra-btn ' + (this.isRejectDialog ? 'sra-btn_danger' : this.isReturnDialog ? 'sra-btn_return-solid' : 'sra-btn_accept');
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
        this.dialogTarget = undefined;
        this.reasonText = '';
        this.reasonError = undefined;
    }

    async handleConfirm() {
        if ((this.isRejectDialog || this.isReturnDialog) && !this.reasonText.trim()) {
            this.reasonError = this.isReturnDialog ? 'Need Clarification is required.' : 'Rejection Reason is required.';
            return;
        }
        this.isSaving = true;
        try {
            if (this.isAssignDialog) {
                await assignRequest({
                    serviceRequestId: this.dialogRow.id,
                    currentAssignee: this.viewAssignee,
                    newAssignee: this.dialogTarget
                });
            } else if (this.isReturnDialog) {
                await returnRequest({
                    serviceRequestId: this.dialogRow.id,
                    needClarification: this.reasonText.trim(),
                    approver: this.hitApprover
                });
            } else {
                await decide({
                    serviceRequestId: this.dialogRow.id,
                    decision: this.dialogDecision,
                    rejectionReason: this.isRejectDialog ? this.reasonText.trim() : null,
                    approver: this.hitApprover
                });
            }
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Success',
                    message: this.isAssignDialog
                        ? `${this.dialogRow.name} moved to ${this.dialogTarget}.`
                        : `${this.dialogRow.name} ${this.isReturnDialog ? 'returned' : this.isRejectDialog ? 'rejected' : 'accepted'}.`,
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