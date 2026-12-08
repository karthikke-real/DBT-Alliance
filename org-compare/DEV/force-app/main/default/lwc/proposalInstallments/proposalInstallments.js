import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getInstallments from '@salesforce/apex/ProposalInstallmentsController.getInstallments';
import makePayment from '@salesforce/apex/ProposalInstallmentsController.makePayment';
import updatePayment from '@salesforce/apex/ProposalInstallmentsController.updatePayment';

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });

const STATUS_PILL = {
    Paid: 'pi-pill pi-pill_paid',
    'Partially Paid': 'pi-pill pi-pill_partial',
    'In Progress': 'pi-pill pi-pill_progress',
    Overdue: 'pi-pill pi-pill_overdue',
    'Not Paid': 'pi-pill pi-pill_notpaid'
};
const PAYMENT_PILL = {
    Success: 'pi-pill pi-pill_paid',
    Pending: 'pi-pill pi-pill_progress',
    'In Progress': 'pi-pill pi-pill_progress',
    Failed: 'pi-pill pi-pill_overdue'
};
const CHIPS = [
    { value: '', label: 'All' },
    { value: 'Not Paid', label: 'Not Paid' },
    { value: 'Paid', label: 'Paid' }
];

// "Installments" popup of one proposal (opened from the Finance Installments tab): every yearly installment with what is
// due (Revised Amount, else Amount Approved), what has been paid and what is left, and its payments. The Finance officer
// creates payments directly in the year's table (add row at the top); the quarter is tagged automatically by Salesforce.
// A year accepts payments only after the Finance Manager has approved it, and never more than what is left to pay.
export default class ProposalInstallments extends LightningElement {
    @api recordId;

    isLoading = true;
    error;
    data;
    statusFilter = '';
    openIds = new Set();
    hasAutoOpened = false;
    // add-row values per year: { yearId: { amount, mode, utr, status, date } }
    drafts = {};
    savingId;
    rowError = {};

    // edit-payment values, keyed by payment id: { amount, mode, utr, status, date }
    editingPaymentId;
    editDrafts = {};
    editSavingId;
    editRowError = {};

    connectedCallback() {
        this.load();
    }

    async load(keepOpen = true) {
        this.error = undefined;
        this.isLoading = !this.data;
        try {
            this.data = await getInstallments({ proposalId: this.recordId });
            if (!keepOpen || !this.hasAutoOpened) {
                this.openFirstPayableYear();
            }
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not load the installments.');
        } finally {
            this.isLoading = false;
        }
    }

    // Open the year that is next to be paid (first approved year with a balance); otherwise the first year.
    openFirstPayableYear() {
        const years = this.data?.years || [];
        const target = years.find((y) => y.canPay) || years[0];
        this.openIds = new Set(target ? [target.id] : []);
        this.hasAutoOpened = true;
    }

    errorMessage(e, fallback) {
        const body = e?.body;
        if (Array.isArray(body) && body.length) {
            return body[0].message || fallback;
        }
        return body?.message || e?.message || fallback;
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

    formatDateTime(value) {
        if (!value) {
            return '—';
        }
        const d = new Date(value);
        const time = d.toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', hour12: true });
        return `${String(d.getDate()).padStart(2, '0')} ${MONTHS[d.getMonth()]} ${d.getFullYear()}, ${time}`;
    }

    // ---- header values
    get proposalNumber() {
        return this.data?.proposalNumber;
    }

    get showEmpty() {
        return !this.isLoading && !this.error && !this.data?.hasSchedule;
    }

    get showContent() {
        return !this.isLoading && !this.error && this.data?.hasSchedule;
    }

    get totalApprovedLabel() {
        return this.formatMoney(this.data?.totalApprovedAmount);
    }

    get scheduledLabel() {
        return this.formatMoney(this.data?.scheduledAmount);
    }

    get paidLabel() {
        return this.formatMoney(this.data?.paidAmount);
    }

    get inProcessLabel() {
        return this.formatMoney(this.data?.inProcessAmount);
    }

    get balanceLabel() {
        return this.formatMoney(this.data?.balanceAmount);
    }

    get hasMismatch() {
        const total = this.data?.totalApprovedAmount;
        return total !== null && total !== undefined && Math.abs((this.data?.scheduledAmount || 0) - total) > 0.005;
    }

    // ---- chips
    get statusChips() {
        const years = this.data?.years || [];
        return CHIPS.map((chip) => {
            const count = years.filter((y) => this.matchesChip(y, chip.value)).length;
            return {
                ...chip,
                text: `${chip.label} · ${count}`,
                chipClass: chip.value === this.statusFilter ? 'pi-chip pi-chip_active' : 'pi-chip'
            };
        });
    }

    matchesChip(year, value) {
        if (!value) {
            return true;
        }
        return value === 'Paid' ? year.paymentStatus === 'Paid' : year.paymentStatus !== 'Paid';
    }

    get countsLabel() {
        const years = this.data?.years?.length || 0;
        return `${years} year${years === 1 ? '' : 's'} · ${this.data?.paymentCount || 0} payment${this.data?.paymentCount === 1 ? '' : 's'}`;
    }

    // ---- years
    get years() {
        return (this.data?.years || [])
            .filter((year) => this.matchesChip(year, this.statusFilter))
            .map((year) => {
                const isOpen = this.openIds.has(year.id);
                const draft = this.draftFor(year);
                const payments = (year.payments || []).map((p, i) => {
                    const isEditing = this.editingPaymentId === p.id;
                    return {
                        ...p,
                        number: i + 1,
                        dateLabel: this.formatDateTime(p.paymentDate),
                        quarterLabel: p.quarterLabel || '—',
                        amountLabel: this.formatMoney(p.amount),
                        modeLabel: p.paymentMode || '—',
                        utrLabel: p.utrNumber || '—',
                        statusClass: PAYMENT_PILL[p.status] || 'pi-pill pi-pill_notpaid',
                        canEdit: p.status === 'In Progress',
                        isEditing,
                        editDraft: isEditing ? this.editDraftFor(p) : undefined,
                        editSaveDisabled: this.editSavingId !== undefined,
                        editRowError: this.editRowError[p.id],
                        editErrorKey: `${p.id}-error`
                    };
                });
                return {
                    ...year,
                    isOpen,
                    chevron: isOpen ? 'utility:chevrondown' : 'utility:chevronright',
                    headerClass: isOpen ? 'pi-year-header pi-year-header_open' : 'pi-year-header',
                    label: `Year ${year.yearNumber}`,
                    startDateLabel: this.formatDate(year.startDate),
                    countLabel: `${payments.length} payment${payments.length === 1 ? '' : 's'}`,
                    paidLabel: this.formatMoney(year.paidAmount),
                    dueLabel: this.formatMoney(year.dueAmount),
                    inProcessLabel: this.formatMoney(year.inProcessAmount),
                    balanceLabel: this.formatMoney(year.balanceAmount),
                    hasInProcess: year.inProcessAmount > 0,
                    statusLabel: year.paymentStatus || '—',
                    statusClass: STATUS_PILL[year.paymentStatus] || 'pi-pill pi-pill_notpaid',
                    approvalLabel: year.status || '—',
                    hasPayments: payments.length > 0,
                    payments,
                    draft,
                    remainingLabel: this.formatMoney(year.remainingToPay),
                    isSaving: this.savingId === year.id,
                    saveDisabled: this.savingId !== undefined,
                    rowError: this.rowError[year.id],
                    amountMax: year.remainingToPay
                };
            });
    }

    get hasYears() {
        return this.years.length > 0;
    }

    get showToggleAll() {
        return (this.data?.years || []).length > 1;
    }

    get allOpen() {
        const ids = this.years.map((y) => y.id);
        return ids.length > 0 && ids.every((id) => this.openIds.has(id));
    }

    get toggleAllLabel() {
        return this.allOpen ? 'Collapse all' : 'Expand all';
    }

    get paymentModeOptions() {
        return (this.data?.paymentModes || []).map((v) => ({ label: v, value: v }));
    }

    get paymentStatusOptions() {
        return (this.data?.paymentStatuses || []).map((v) => ({ label: v, value: v }));
    }

    // ---- add-payment row values
    draftFor(year) {
        if (!this.drafts[year.id]) {
            this.drafts[year.id] = {
                amount: year.remainingToPay > 0 ? String(year.remainingToPay) : '',
                mode: '',
                utr: '',
                status: 'Success',
                date: new Date().toISOString()
            };
        }
        return this.drafts[year.id];
    }

    // ---- edit-payment (In Progress rows only) values
    editDraftFor(payment) {
        if (!this.editDrafts[payment.id]) {
            this.editDrafts[payment.id] = {
                amount: payment.amount !== null && payment.amount !== undefined ? String(payment.amount) : '',
                mode: payment.paymentMode || '',
                utr: payment.utrNumber || '',
                status: payment.status || 'In Progress',
                date: payment.paymentDate
            };
        }
        return this.editDrafts[payment.id];
    }

    // ---- handlers
    handleCloseScreen() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    handleChipClick(event) {
        this.statusFilter = event.currentTarget.dataset.value;
    }

    handleToggleYear(event) {
        const id = event.currentTarget.dataset.id;
        const next = new Set(this.openIds);
        if (next.has(id)) {
            next.delete(id);
        } else {
            next.add(id);
        }
        this.openIds = next;
    }

    handleToggleAll() {
        this.openIds = this.allOpen ? new Set() : new Set(this.years.map((y) => y.id));
    }

    handleDraftChange(event) {
        const id = event.target.dataset.id;
        const field = event.target.dataset.field;
        const value = field === 'date' ? event.detail.value : event.detail.value;
        this.drafts = { ...this.drafts, [id]: { ...this.drafts[id], [field]: value } };
        if (this.rowError[id]) {
            this.rowError = { ...this.rowError, [id]: undefined };
        }
    }

    async handleSavePayment(event) {
        const id = event.currentTarget.dataset.id;
        const year = (this.data?.years || []).find((y) => y.id === id);
        const draft = this.drafts[id];
        if (!year || !draft) {
            return;
        }
        // required / range checks on the row's inputs
        const inputs = [...this.template.querySelectorAll(`[data-id="${id}"].pi-pay-field`)];
        const valid = inputs.reduce((ok, input) => (input.reportValidity ? input.reportValidity() && ok : ok), true);
        if (!valid) {
            return;
        }
        const amount = Number(draft.amount);
        let message;
        if (!(amount > 0)) {
            message = 'Enter an amount greater than zero.';
        } else if (draft.status !== 'Failed' && amount - year.remainingToPay > 0.005) {
            message = `The amount is more than what is left to pay (${this.formatMoney(year.remainingToPay)}).`;
        } else if (!draft.mode) {
            message = 'Select the payment mode.';
        } else if (draft.status === 'Success' && !String(draft.utr || '').trim()) {
            message = 'Enter the UTR number for a successful payment.';
        }
        if (message) {
            this.rowError = { ...this.rowError, [id]: message };
            return;
        }
        this.savingId = id;
        this.rowError = { ...this.rowError, [id]: undefined };
        try {
            await makePayment({
                yearlyInstallmentId: id,
                amount,
                paymentMode: draft.mode,
                utrNumber: draft.utr,
                paymentDate: draft.date,
                status: draft.status
            });
            this.dispatchEvent(new ShowToastEvent({ title: 'Payment saved', message: `Payment of ${this.formatMoney(amount)} recorded.`, variant: 'success' }));
            // Old: the draft was cleared here, before the reload. The screen re-rendered in between and built a new draft from the
            // OLD year data, so the amount of the new row still showed the previous "left to pay".
            // const next = { ...this.drafts };
            // delete next[id];
            // this.drafts = next;
            // await this.load();
            await this.load();
            // Clear the draft only now that the year holds its new figures, so the new row starts at the new "left to pay".
            const next = { ...this.drafts };
            delete next[id];
            this.drafts = next;
        } catch (e) {
            this.rowError = { ...this.rowError, [id]: this.errorMessage(e, 'Could not save the payment.') };
        } finally {
            this.savingId = undefined;
        }
    }

    handleRefresh() {
        this.load();
    }

    // ---- edit-payment handlers
    handleEditPayment(event) {
        const id = event.currentTarget.dataset.paymentId;
        const next = { ...this.editDrafts };
        delete next[id];
        this.editDrafts = next;
        this.editingPaymentId = id;
    }

    handleCancelEditPayment(event) {
        const id = event.currentTarget.dataset.paymentId;
        if (this.editingPaymentId === id) {
            this.editingPaymentId = undefined;
        }
        const next = { ...this.editDrafts };
        delete next[id];
        this.editDrafts = next;
        if (this.editRowError[id]) {
            this.editRowError = { ...this.editRowError, [id]: undefined };
        }
    }

    handleEditDraftChange(event) {
        const id = event.target.dataset.paymentId;
        const field = event.target.dataset.field;
        const value = event.detail.value;
        this.editDrafts = { ...this.editDrafts, [id]: { ...this.editDrafts[id], [field]: value } };
        if (this.editRowError[id]) {
            this.editRowError = { ...this.editRowError, [id]: undefined };
        }
    }

    async handleSaveEditedPayment(event) {
        const id = event.currentTarget.dataset.paymentId;
        const draft = this.editDrafts[id];
        if (!draft) {
            return;
        }
        const inputs = [...this.template.querySelectorAll(`[data-payment-id="${id}"].pi-pay-field`)];
        const valid = inputs.reduce((ok, input) => (input.reportValidity ? input.reportValidity() && ok : ok), true);
        if (!valid) {
            return;
        }
        const amount = Number(draft.amount);
        let message;
        if (!(amount > 0)) {
            message = 'Enter an amount greater than zero.';
        } else if (!draft.mode) {
            message = 'Select the payment mode.';
        } else if (draft.status === 'Success' && !String(draft.utr || '').trim()) {
            message = 'Enter the UTR number for a successful payment.';
        }
        if (message) {
            this.editRowError = { ...this.editRowError, [id]: message };
            return;
        }
        this.editSavingId = id;
        this.editRowError = { ...this.editRowError, [id]: undefined };
        try {
            await updatePayment({
                paymentId: id,
                amount,
                paymentMode: draft.mode,
                utrNumber: draft.utr,
                paymentDate: draft.date,
                status: draft.status
            });
            this.dispatchEvent(new ShowToastEvent({ title: 'Payment updated', message: `Payment of ${this.formatMoney(amount)} saved.`, variant: 'success' }));
            this.editingPaymentId = undefined;
            const next = { ...this.editDrafts };
            delete next[id];
            this.editDrafts = next;
            await this.load();
        } catch (e) {
            this.editRowError = { ...this.editRowError, [id]: this.errorMessage(e, 'Could not save the payment.') };
        } finally {
            this.editSavingId = undefined;
        }
    }
}