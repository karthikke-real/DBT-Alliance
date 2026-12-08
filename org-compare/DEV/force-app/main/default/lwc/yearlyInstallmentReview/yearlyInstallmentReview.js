import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDraftInstallments from '@salesforce/apex/YearlyInstallmentReviewController.getDraftInstallments';
import saveInstallments from '@salesforce/apex/YearlyInstallmentReviewController.saveInstallments';

// the screen only offers Draft / Approved; Apex saves Approved as "Reviewed by Financial Officer"
const APPROVED = 'Approved';
const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// Draft Yearly Installments of one proposal: Revised Amount (starts at the approved amount, never negative) and Status
// are editable. Submit stays disabled until every row is Approved.
export default class YearlyInstallmentReview extends LightningElement {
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
    // Proposal.Total_Approved_Amount__c, from Apex
    totalApprovedFromField;
    error;
    rows = [];
    statusOptions = [
        { label: 'Draft', value: 'Draft' },
        { label: APPROVED, value: APPROVED }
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
            const result = await getDraftInstallments({ proposalId: this.recordId });
            this.proposalNumber = result.proposalNumber;
            this.totalApprovedFromField = result.totalApprovedAmount;
            this.rows = (result.rows || []).map((row) => ({ ...row }));
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not load the yearly installments.');
        } finally {
            this.isLoading = false;
        }
    }

    get tableRows() {
        return this.rows.map((row) => ({
            ...row,
            approvedLabel: money.format(row.amountApproved || 0),
            overApproved: this.isOverApproved(row),
            startLabel: this.formatDate(row.startDate),
            endLabel: this.formatDate(row.endDate),
            hasReason: !!row.reevaluateReason,
            locked: !row.editable,
            statusDisabled: this.isSaving,
            rowClass: row.editable ? 'yir-tr' : 'yir-tr yir-tr_locked',
            lockedLabel: row.savedStatus || row.status,
            lockedClass: this.lockedClass(row.savedStatus || row.status)
        }));
    }

    formatDate(value) {
        if (!value) {
            return '—';
        }
        const [year, month, day] = String(value).split('-').map(Number);
        return `${String(day).padStart(2, '0')} ${MONTHS[month - 1]} ${year}`;
    }

    // Badge of a locked row: its real status.
    lockedClass(status) {
        let color = '';
        if (status === 'Reviewed by Finance Manager' || status === 'Approved') {
            color = ' yir-badge_green';
        } else if (status === 'Reviewed by Financial Officer') {
            color = ' yir-badge_blue';
        } else if (status === 'Re-Evaluate') {
            color = ' yir-badge_amber';
        }
        return 'yir-badge' + color;
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    // ---- totals row: Total Approved comes from the Proposal's Total Approved Amount field; Total Revised is added up here.
    get totalApprovedLabel() {
        // falls back to adding up the rows when the proposal has no Total Approved Amount
        const total = this.totalApprovedFromField !== null && this.totalApprovedFromField !== undefined
            ? this.totalApprovedFromField
            : this.rows.reduce((sum, row) => sum + (row.amountApproved || 0), 0);
        return money.format(total);
    }

    get totalRevisedLabel() {
        // a blank Revised Amount counts as 0; rounded to paise to avoid floating point noise
        const total = this.rows.reduce((sum, row) => sum + (Number(row.revisedAmount) || 0), 0);
        return money.format(Math.round(total * 100) / 100);
    }

    // The Revised Amount of a year can not be more than its Amount Approved.
    isOverApproved(row) {
        return row.editable && row.revisedAmount !== null && row.revisedAmount !== undefined
            && row.amountApproved !== null && row.amountApproved !== undefined && Number(row.revisedAmount) > Number(row.amountApproved);
    }

    get overApprovedRows() {
        return this.rows.filter((row) => this.isOverApproved(row));
    }

    get hasOverApproved() {
        return this.overApprovedRows.length > 0;
    }

    get overApprovedMessage() {
        const names = this.overApprovedRows.map((row) => row.name).join(', ');
        return `Revised Amount cannot be greater than the Amount Approved (${names}).`;
    }

    get showEmpty() {
        return !this.error && !this.hasRows;
    }

    // Only the editable rows (Draft / Re-Evaluate) take part in Submit; the others are locked.
    get editableRows() {
        return this.rows.filter((row) => row.editable);
    }

    get hasLocked() {
        return this.rows.some((row) => !row.editable);
    }

    get pendingCount() {
        return this.editableRows.filter((row) => row.status !== APPROVED).length;
    }

    get allReviewed() {
        return this.editableRows.length > 0 && this.pendingCount === 0;
    }

    get saveDisabled() {
        // Old: return this.isSaving || !this.allReviewed;
        return this.isSaving || !this.allReviewed || this.hasOverApproved;
    }

    get showValidation() {
        return this.editableRows.length > 0 && !this.allReviewed;
    }

    get validationMessage() {
        return `Set Status to "${APPROVED}" for all yearly installments to enable Submit (${this.pendingCount} pending).`;
    }

    updateRow(id, changes) {
        this.rows = this.rows.map((row) => (row.id === id ? { ...row, ...changes } : row));
    }

    handleAmountChange(event) {
        const value = event.detail.value;
        this.updateRow(event.target.dataset.id, { revisedAmount: value === '' ? null : Number(value) });
    }

    handleStatusChange(event) {
        this.updateRow(event.target.dataset.id, { status: event.detail.value });
    }

    // "All Approved": approves every editable row at once, the pickers stay enabled so single rows can still be changed.
    get showApproveAll() {
        return this.editableRows.length > 0;
    }

    get approveAllDisabled() {
        // nothing left to approve (every changeable row is already Approved); changing a row enables it again
        return this.isSaving || this.editableRows.every((row) => row.status === APPROVED);
    }

    handleApproveAll() {
        this.rows = this.rows.map((row) => (row.editable ? { ...row, status: APPROVED } : row));
    }

    // The banner's close button: the popup that hosts this component listens for 'close'.
    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    async handleSave() {
        const inputs = [...this.template.querySelectorAll('.yir-amount')].filter((input) => !input.disabled);
        const valid = inputs.reduce((ok, input) => input.reportValidity() && ok, true);
        if (!valid || !this.allReviewed || this.hasOverApproved) {
            return;
        }
        this.isSaving = true;
        this.error = undefined;
        try {
            // Old: rows: this.rows.map(...) passed as an array of objects
            await saveInstallments({
                proposalId: this.recordId,
                rowsJson: JSON.stringify(
                    this.editableRows.map((row) => ({ id: row.id, revisedAmount: row.revisedAmount, status: row.status }))
                )
            });
            this.dispatchEvent(
                new ShowToastEvent({ title: 'Submitted', message: 'Yearly installments updated and proposal sent to the Finance Manager.', variant: 'success' })
            );
            this.dispatchEvent(new CustomEvent('saved'));
            await this.load();
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not submit the yearly installments.');
        } finally {
            this.isSaving = false;
        }
    }
}