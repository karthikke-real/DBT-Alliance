import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getPayments from '@salesforce/apex/FinancePaymentReviewController.getPayments';
import submitPayments from '@salesforce/apex/FinancePaymentReviewController.submitPayments';

const APPROVED = 'Approved';
const RE_EVALUATE = 'Re-Evaluate';
const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// Finance Manager view of the payments of one proposal (same idea as financeManagerInstallmentReview, on Payments__c): every payment
// is listed; the ones the Financial Officer reviewed that are still Pending can be decided, Approved or Re-Evaluate, the others are
// locked. Apex saves Approved as Approval Status "Reviewed by Finance Manager" and Re-Evaluate as "Re-Evaluate".
// Submit stays disabled until every changeable row has a decision.
export default class FinanceManagerPaymentReview extends LightningElement {
    _recordId;
    isConnectedToDom = false;

    // the Proposal__c Id, passed in by the hosting component
    @api
    get recordId() {
        return this._recordId;
    }

    set recordId(value) {
        if (value === this._recordId) {
            return;
        }
        this._recordId = value;
        if (this.isConnectedToDom) {
            this.load();
        }
    }

    isLoading = true;
    isSaving = false;
    proposalNumber;
    error;
    rows = [];
    years = [];
    statusOptions = [
        { label: APPROVED, value: APPROVED },
        { label: RE_EVALUATE, value: RE_EVALUATE }
    ];

    connectedCallback() {
        this.isConnectedToDom = true;
        this.load();
    }

    errorMessage(e, fallback) {
        return e?.body?.message || e?.message || fallback;
    }

    async load() {
        if (!this.recordId) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            const result = await getPayments({ proposalId: this.recordId });
            this.proposalNumber = result.proposalNumber;
            this.years = result.years || [];
            // locked rows keep their saved approval status; changeable ones start undecided
            this.rows = (result.rows || []).map((row) => ({ ...row, decision: undefined }));
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not load the payments.');
        } finally {
            this.isLoading = false;
        }
    }

    get tableRows() {
        return this.rows.map((row) => ({
            ...row,
            startLabel: this.formatDate(row.startDate),
            endLabel: this.formatDate(row.endDate),
            amountLabel: money.format(row.amount || 0),
            revisedLabel: money.format(row.revisedAmount || 0),
            locked: !row.editable,
            decisionDisabled: this.isSaving,
            rowClass: row.editable ? 'fmr-tr' : 'fmr-tr fmr-tr_locked',
            lockedLabel: row.approvalStatus || row.paymentStatus,
            lockedClass: this.lockedClass(row.approvalStatus)
        }));
    }

    // the section at the top: one line per yearly installment that has payments in this review
    get summaryRows() {
        return this.years.map((year) => ({
            ...year,
            revisedLabel: money.format(year.revisedAmount || 0),
            paidLabel: money.format(year.paidAmount || 0),
            inProcessLabel: money.format(year.inProcessAmount || 0),
            pendingLabel: money.format(year.pendingAmount || 0),
            balanceLabel: money.format(year.balanceAmount || 0)
        }));
    }

    formatDate(value) {
        if (!value) {
            return '—';
        }
        const [year, month, day] = String(value).split('-').map(Number);
        return `${String(day).padStart(2, '0')} ${MONTHS[month - 1]} ${year}`;
    }

    // Badge of a locked row: its real approval status.
    lockedClass(status) {
        let color = '';
        if (status === 'Reviewed by Finance Manager') {
            color = ' fmr-badge_green';
        } else if (status === 'Reviewed by Financial Officer') {
            color = ' fmr-badge_blue';
        } else if (status === 'Re-Evaluate') {
            color = ' fmr-badge_amber';
        }
        return 'fmr-badge' + color;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    get showEmpty() {
        return !this.error && !this.hasRows;
    }

    get editableRows() {
        return this.rows.filter((row) => row.editable);
    }

    get hasLocked() {
        return this.rows.some((row) => !row.editable);
    }

    get pendingCount() {
        return this.editableRows.filter((row) => !row.decision).length;
    }

    get allDecided() {
        return this.editableRows.length > 0 && this.pendingCount === 0;
    }

    get submitDisabled() {
        return this.isSaving || !this.allDecided;
    }

    get showValidation() {
        return this.editableRows.length > 0 && !this.allDecided;
    }

    get validationMessage() {
        return `Choose Approved or Re-Evaluate for all payments to enable Submit (${this.pendingCount} pending).`;
    }

    get showApproveAll() {
        return this.editableRows.length > 0;
    }

    get approveAllDisabled() {
        return this.isSaving || this.editableRows.every((row) => row.decision === APPROVED);
    }

    handleApproveAll() {
        this.rows = this.rows.map((row) => (row.editable ? { ...row, decision: APPROVED } : row));
    }

    handleDecisionChange(event) {
        const id = event.target.dataset.id;
        const decision = event.detail.value;
        this.rows = this.rows.map((r) => (r.id === id ? { ...r, decision } : r));
    }

    // The banner's close button: the popup that hosts this component listens for 'close'.
    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    async handleSubmit() {
        if (!this.allDecided) {
            return;
        }
        this.isSaving = true;
        this.error = undefined;
        const allApproved = this.editableRows.every((row) => row.decision === APPROVED);
        try {
            await submitPayments({
                proposalId: this.recordId,
                rowsJson: JSON.stringify(this.editableRows.map((row) => ({ id: row.id, decision: row.decision })))
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Submitted',
                    message: allApproved ? 'Payments reviewed by the Finance Manager.' : 'Payments updated. The ones marked Re-Evaluate are sent back.',
                    variant: 'success'
                })
            );
            this.dispatchEvent(new CustomEvent('saved'));
            await this.load();
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not submit the payments.');
        } finally {
            this.isSaving = false;
        }
    }
}