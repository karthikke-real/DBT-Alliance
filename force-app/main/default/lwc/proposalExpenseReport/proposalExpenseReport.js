import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getReport from '@salesforce/apex/ProposalExpenseReportController.getReport';
import approveReport from '@salesforce/apex/ProposalExpenseReportController.approveReport';
import returnReport from '@salesforce/apex/ProposalExpenseReportController.returnReport';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });

const STAGE_CLASS = {
    Open: 'er-badge er-badge_blue',
    Submitted: 'er-badge er-badge_amber',
    Approved: 'er-badge er-badge_green',
    Returned: 'er-badge er-badge_red'
};

// Finance "Expense Report" popup of one proposal (opened from the Installments tab): every expense record the applicant
// reported, quarter by quarter, read-only. The current quarter opens first; each quarter shows its report stage, what was
// released and spent, and its expense rows with a total.
export default class ProposalExpenseReport extends LightningElement {
    @api recordId;

    isLoading = true;
    error;
    report;
    openIds = new Set();
    // grant years (yearly installments) that are expanded
    openYearIds = new Set();
    selectedQuarterId = 'all';

    // Approve / Return dialog
    dialogQuarterId;
    dialogAction;
    dialogComment = '';
    dialogError;
    isDeciding = false;

    connectedCallback() {
        this.load(true);
    }

    async load(resetOpen) {
        this.error = undefined;
        this.isLoading = !this.report;
        try {
            this.report = await getReport({ proposalId: this.recordId });
            if (resetOpen) {
                const quarters = this.report?.quarters || [];
                const target = quarters.find((q) => q.isCurrent) || quarters[quarters.length - 1];
                this.openIds = new Set(target ? [target.id] : []);
                this.openYearIds = new Set(target ? [this.yearKey(target)] : []);
            }
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Could not load the expense report.';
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

    // ---- state
    get subtitle() {
        const number = this.report?.proposalNumber;
        return number ? `All expenses reported for proposal ${number}, year by year and quarter by quarter.` : 'All expenses reported, year by year and quarter by quarter.';
    }

    get hasQuarters() {
        return (this.report?.quarters || []).length > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.hasQuarters;
    }

    get showContent() {
        return !this.isLoading && !this.error && this.hasQuarters;
    }

    get summaryCards() {
        if (!this.report) {
            return [];
        }
        // Totals of what is shown: the whole proposal, or the one quarter picked in the filter.
        const shown = this.visibleQuarters;
        const sum = (field) => shown.reduce((total, q) => total + (q[field] || 0), 0);
        return [
            { key: 'quarters', label: 'Quarters', value: String(shown.length) },
            { key: 'count', label: 'Expense records', value: String(shown.reduce((n, q) => n + (q.rows || []).length, 0)) },
            { key: 'released', label: 'Released', value: this.formatMoney(sum('releasedAmount')) },
            { key: 'spent', label: 'Total spent', value: this.formatMoney(sum('spentAmount')) }
        ];
    }

    // Quarters after the filter ("All quarters" or one quarter).
    get visibleQuarters() {
        const all = this.report?.quarters || [];
        return this.selectedQuarterId === 'all' ? all : all.filter((q) => q.id === this.selectedQuarterId);
    }

    get quarterOptions() {
        const options = [{ value: 'all', label: 'All quarters', selected: this.selectedQuarterId === 'all' }];
        (this.report?.quarters || []).forEach((q) => {
            options.push({ value: q.id, label: q.label, selected: q.id === this.selectedQuarterId });
        });
        return options;
    }

    // Old: all quarters open. Now the years have to be open too.
    get allOpen() {
        const shown = this.visibleQuarters;
        return shown.length > 0 && shown.every((q) => this.openIds.has(q.id) && this.openYearIds.has(this.yearKey(q)));
    }

    yearKey(q) {
        return q.yearlyInstallmentId || 'none';
    }

    get toggleAllLabel() {
        return this.allOpen ? 'Collapse all' : 'Expand all';
    }

    get quarters() {
        return this.visibleQuarters.map((q) => {
            const isOpen = this.openIds.has(q.id);
            const rows = (q.rows || []).map((row) => ({
                ...row,
                headLabel: row.budgetHead || '—',
                categoryLabel: row.category || '—',
                dateLabel: this.formatDate(row.expenseDate),
                amountLabel: this.formatMoney(row.amount),
                vendorLabel: row.vendorName || '—',
                invoiceLabel: row.invoiceNumber
                    ? `${row.invoiceNumber}${row.invoiceDate ? ' · ' + this.formatDate(row.invoiceDate) : ''}`
                    : '—',
                modeLabel: row.paymentMode || '—',
                commitmentLabel: row.commitmentStatus || '—',
                paidByLabel: row.paidBy || '—'
            }));
            const rowsTotal = rows.reduce((sum, row) => sum + (row.amount || 0), 0);
            return {
                ...q,
                isOpen,
                rows,
                hasRows: rows.length > 0,
                chevron: isOpen ? 'utility:chevrondown' : 'utility:chevronright',
                headerClass: isOpen ? 'er-q-header er-q-header_open' : 'er-q-header',
                // the left edge of the section shows the report stage (Open, Submitted, Approved, Returned)
                sectionClass: 'er-quarter er-quarter_' + (['Open', 'Submitted', 'Approved', 'Returned'].includes(q.reportStage) ? q.reportStage.toLowerCase() : 'none'),
                currentTag: q.isCurrent,
                countLabel: `${rows.length} expense${rows.length === 1 ? '' : 's'}`,
                releasedLabel: this.formatMoney(q.releasedAmount),
                spentLabel: this.formatMoney(q.spentAmount),
                unspentLabel: this.formatMoney(q.unspentAmount),
                totalLabel: this.formatMoney(rowsTotal),
                stageLabel: q.reportStage || '—',
                stageClass: STAGE_CLASS[q.reportStage] || 'er-badge er-badge_neutral',
                // Approve / Return work on a submitted report only.
                canDecide: q.reportStatus === 'Submitted',
                // Old: decideDisabled: q.reportStatus !== 'Submitted', (the buttons were disabled; they are hidden now)
                decideDisabled: q.reportStatus !== 'Submitted',
                decideHint: this.decideHint(q.reportStatus)
            };
        });
    }

    // The quarters wrapped under their yearly installment (grant year), in grant order.
    get years() {
        const groups = [];
        const byKey = new Map();
        this.quarters.forEach((quarter) => {
            const key = this.yearKey(quarter);
            if (!byKey.has(key)) {
                const group = { id: key, quarters: [], yearNumber: quarter.yearNumber, yearName: quarter.yearName, start: quarter.yearStartDate, end: quarter.yearEndDate };
                byKey.set(key, group);
                groups.push(group);
            }
            byKey.get(key).quarters.push(quarter);
        });
        return groups.map((group) => {
            const isOpen = this.openYearIds.has(group.id);
            const released = group.quarters.reduce((sum, q) => sum + (q.releasedAmount || 0), 0);
            const spent = group.quarters.reduce((sum, q) => sum + (q.spentAmount || 0), 0);
            const count = group.quarters.reduce((n, q) => n + q.rows.length, 0);
            return {
                ...group,
                isOpen,
                chevron: isOpen ? 'utility:chevrondown' : 'utility:chevronright',
                headerClass: isOpen ? 'er-y-header er-y-header_open' : 'er-y-header',
                title: group.yearNumber ? `Year ${group.yearNumber}` : 'Year',
                subLabel: [group.yearName, group.start && group.end ? `${this.formatDate(group.start)} to ${this.formatDate(group.end)}` : '']
                    .filter((part) => !!part)
                    .join(' · '),
                quarterCountLabel: `${group.quarters.length} quarter${group.quarters.length === 1 ? '' : 's'}`,
                expenseCountLabel: `${count} expense${count === 1 ? '' : 's'}`,
                releasedLabel: this.formatMoney(released),
                spentLabel: this.formatMoney(spent),
                hasCurrent: group.quarters.some((q) => q.isCurrent)
            };
        });
    }

    decideHint(reportStatus) {
        if (reportStatus === 'Submitted') {
            return '';
        }
        return reportStatus ? `Report is ${reportStatus}.` : 'Not submitted yet.';
    }

    // ---- Approve / Return dialog
    get hasDialog() {
        return !!this.dialogQuarterId;
    }

    get isReturnDialog() {
        return this.dialogAction === 'return';
    }

    get dialogTitle() {
        const q = (this.report?.quarters || []).find((item) => item.id === this.dialogQuarterId);
        const label = q ? q.label.split(' (')[0] : 'quarter';
        return `${this.isReturnDialog ? 'Return' : 'Approve'} the report for ${label}`;
    }

    get dialogHint() {
        return this.isReturnDialog
            ? 'Tell the applicant what needs to be corrected. The quarter stays open for them to change and submit again.'
            : 'Approving locks the report. If this is the Active quarter it becomes De-Active and the next quarter becomes Active.';
    }

    get dialogConfirmLabel() {
        return this.isReturnDialog ? 'Return' : 'Approve';
    }

    openDialog(event, action) {
        this.dialogQuarterId = event.currentTarget.dataset.id;
        this.dialogAction = action;
        this.dialogComment = '';
        this.dialogError = undefined;
    }

    handleApprove(event) {
        this.openDialog(event, 'approve');
    }

    handleReturn(event) {
        this.openDialog(event, 'return');
    }

    handleDialogInput(event) {
        this.dialogComment = event.detail.value;
        this.dialogError = undefined;
    }

    handleDialogCancel() {
        if (!this.isDeciding) {
            this.dialogQuarterId = undefined;
        }
    }

    handleDialogKeydown(event) {
        if (event.key === 'Escape') {
            this.handleDialogCancel();
        }
    }

    stopClick(event) {
        event.stopPropagation();
    }

    async handleDialogConfirm() {
        const comment = (this.dialogComment || '').trim();
        if (this.isReturnDialog && !comment) {
            this.dialogError = 'Enter a comment so the applicant knows what to correct.';
            return;
        }
        this.isDeciding = true;
        try {
            const params = { quarterId: this.dialogQuarterId, comments: comment };
            if (this.isReturnDialog) {
                await returnReport(params);
            } else {
                await approveReport(params);
            }
            this.dispatchEvent(
                new ShowToastEvent({
                    title: this.isReturnDialog ? 'Report returned' : 'Report approved',
                    message: this.isReturnDialog ? 'The report was sent back to the applicant.' : 'The report was approved.',
                    variant: 'success'
                })
            );
            this.dialogQuarterId = undefined;
            await this.load(false);
        } catch (e) {
            this.dialogError = e?.body?.message || e?.message || 'Could not save the decision.';
        } finally {
            this.isDeciding = false;
        }
    }

    // ---- handlers
    handleToggle(event) {
        const id = event.currentTarget.dataset.id;
        const next = new Set(this.openIds);
        if (next.has(id)) {
            next.delete(id);
        } else {
            next.add(id);
        }
        this.openIds = next;
    }

    handleQuarterChange(event) {
        this.selectedQuarterId = event.target.value;
        // A single quarter opens straight away; "All quarters" opens the current one only.
        const shown = this.visibleQuarters;
        const target = this.selectedQuarterId === 'all' ? shown.find((q) => q.isCurrent) || shown[shown.length - 1] : shown[0];
        this.openIds = new Set(target ? [target.id] : []);
        this.openYearIds = new Set(target ? [this.yearKey(target)] : []);
    }

    handleToggleYear(event) {
        const id = event.currentTarget.dataset.yearId;
        const next = new Set(this.openYearIds);
        if (next.has(id)) {
            next.delete(id);
        } else {
            next.add(id);
        }
        this.openYearIds = next;
    }

    handleToggleAll() {
        // Old: this.openIds = this.allOpen ? new Set() : new Set(this.visibleQuarters.map((q) => q.id));
        const shown = this.visibleQuarters;
        if (this.allOpen) {
            this.openIds = new Set();
            this.openYearIds = new Set();
        } else {
            this.openIds = new Set(shown.map((q) => q.id));
            this.openYearIds = new Set(shown.map((q) => this.yearKey(q)));
        }
    }

    handleRefresh() {
        this.load(false);
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}