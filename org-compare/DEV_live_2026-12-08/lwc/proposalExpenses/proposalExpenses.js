import { LightningElement, api } from 'lwc';
import getQuarters from '@salesforce/apex/ProposalExpensesController.getQuarters';
import getExpenses from '@salesforce/apex/ProposalExpensesController.getExpenses';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });

const STAGE_CLASS = {
    Open: 'pe-badge pe-badge_blue',
    Submitted: 'pe-badge pe-badge_amber',
    Approved: 'pe-badge pe-badge_green',
    Returned: 'pe-badge pe-badge_red'
};

// Finance "Expenses" popup of one proposal (opened from the Installments tab): a read-only table of the expense rows
// the applicant reported for a quarter. The quarter list follows the same rule as the portal's quarter API
// (in-grant, already started) and opens on the current quarter; the dropdown switches to earlier quarters.
export default class ProposalExpenses extends LightningElement {
    @api recordId;

    isLoading = true;
    isLoadingRows = false;
    error;
    proposalNumber;
    quarters = [];
    selectedQuarterId;
    rows = [];
    totalAmount = 0;

    connectedCallback() {
        this.loadQuarters();
    }

    async loadQuarters() {
        this.error = undefined;
        this.isLoading = true;
        try {
            const data = await getQuarters({ proposalId: this.recordId });
            this.proposalNumber = data.proposalNumber;
            this.quarters = data.quarters || [];
            this.selectedQuarterId = data.defaultQuarterId;
            if (this.selectedQuarterId) {
                await this.loadExpenses();
            }
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not load the quarters.');
        } finally {
            this.isLoading = false;
        }
    }

    async loadExpenses() {
        this.isLoadingRows = true;
        try {
            const data = await getExpenses({ quarterId: this.selectedQuarterId });
            this.rows = data.rows || [];
            this.totalAmount = data.totalAmount || 0;
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not load the expenses.');
        } finally {
            this.isLoadingRows = false;
        }
    }

    errorMessage(e, fallback) {
        return e?.body?.message || e?.message || fallback;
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
        return this.proposalNumber
            ? `Expenses reported by the applicant for proposal ${this.proposalNumber}.`
            : 'Expenses reported by the applicant.';
    }

    get hasQuarters() {
        return this.quarters.length > 0;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.hasQuarters;
    }

    get showContent() {
        return !this.isLoading && !this.error && this.hasQuarters;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get quarterOptions() {
        return this.quarters.map((q) => ({
            value: q.id,
            label: q.isCurrent ? `${q.label} - current` : q.label,
            selected: q.id === this.selectedQuarterId
        }));
    }

    get selectedQuarter() {
        return this.quarters.find((q) => q.id === this.selectedQuarterId);
    }

    get summaryCards() {
        const q = this.selectedQuarter;
        if (!q) {
            return [];
        }
        return [
            { key: 'scheduled', label: 'Scheduled release', value: this.formatMoney(q.scheduledAmount) },
            { key: 'released', label: 'Released', value: this.formatMoney(q.releasedAmount) },
            { key: 'spent', label: 'Spent', value: this.formatMoney(q.spentAmount) },
            { key: 'unspent', label: 'Unspent', value: this.formatMoney(q.unspentAmount) }
        ];
    }

    get stageLabel() {
        return this.selectedQuarter?.reportStage || '—';
    }

    get stageClass() {
        return STAGE_CLASS[this.selectedQuarter?.reportStage] || 'pe-badge pe-badge_neutral';
    }

    get displayRows() {
        return this.rows.map((row) => ({
            ...row,
            headLabel: row.budgetHead || '—',
            categoryLabel: row.category || '—',
            dateLabel: this.formatDate(row.expenseDate),
            amountLabel: this.formatMoney(row.amount),
            vendorLabel: row.vendorName || '—',
            invoiceLabel: row.invoiceNumber ? `${row.invoiceNumber}${row.invoiceDate ? ' · ' + this.formatDate(row.invoiceDate) : ''}` : '—',
            modeLabel: row.paymentMode || '—',
            paidByLabel: row.paidBy || '—'
        }));
    }

    get totalLabel() {
        return this.formatMoney(this.totalAmount);
    }

    get countLabel() {
        return `${this.rows.length} expense${this.rows.length === 1 ? '' : 's'}`;
    }

    // ---- handlers
    async handleQuarterChange(event) {
        this.selectedQuarterId = event.target.value;
        this.error = undefined;
        await this.loadExpenses();
    }

    handleRefresh() {
        this.loadQuarters();
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}