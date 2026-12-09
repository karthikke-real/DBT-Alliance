import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getInstallments from '@salesforce/apex/FinanceMgrInstallmentReviewController.getInstallments';
import submitInstallments from '@salesforce/apex/FinanceMgrInstallmentReviewController.submitInstallments';

const APPROVED = 'Approved';
const RE_EVALUATE = 'Re-Evaluate';
const money = new Intl.NumberFormat('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 2 });
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// Finance Manager view of the yearly installments the Financial Officer reviewed: everything is read-only except the
// decision, Approved or Re-Evaluate (Re-Evaluate asks for a reason). Apex saves Approved as "Reviewed by Finance Manager".
// Submit stays disabled until every row has a decision (and a reason for each Re-Evaluate).
export default class FinanceManagerInstallmentReview extends LightningElement {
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
    statusOptions = [
        { label: APPROVED, value: APPROVED },
        { label: RE_EVALUATE, value: RE_EVALUATE }
    ];

    // reason dialog
    reasonRowId;
    reasonPrevious;
    reasonText = '';
    reasonError;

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
            const result = await getInstallments({ proposalId: this.recordId });
            this.proposalNumber = result.proposalNumber;
            // Locked rows (not waiting for the Finance Manager) keep their saved status and reason; editable ones start undecided.
            this.rows = (result.rows || []).map((row) => ({ ...row, status: undefined, reason: row.editable ? '' : row.reason }));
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
            startLabel: this.formatDate(row.startDate),
            endLabel: this.formatDate(row.endDate),
            revisedLabel: money.format(row.revisedAmount || 0),
            showReason: row.status === RE_EVALUATE && !!row.reason,
            locked: !row.editable,
            statusDisabled: this.isSaving,
            rowClass: row.editable ? 'fmr-tr' : 'fmr-tr fmr-tr_locked',
            lockedLabel: row.savedStatus,
            lockedClass: this.lockedClass(row.savedStatus)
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

    // Only the rows the Financial Officer reviewed take part in Submit; the others are locked.
    get editableRows() {
        return this.rows.filter((row) => row.editable);
    }

    get hasLocked() {
        return this.rows.some((row) => !row.editable);
    }

    get pendingCount() {
        return this.editableRows.filter((row) => !(row.status === APPROVED || (row.status === RE_EVALUATE && row.reason))).length;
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
        return `Choose Approved or Re-Evaluate for all yearly installments to enable Submit (${this.pendingCount} pending).`;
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

    // ---- decision picklist
    handleStatusChange(event) {
        const id = event.target.dataset.id;
        const status = event.detail.value;
        const row = this.rows.find((r) => r.id === id);
        if (status === RE_EVALUATE) {
            this.openReasonDialog(row);
        }
        this.rows = this.rows.map((r) => (r.id === id ? { ...r, status } : r));
    }

    // ---- reason dialog (opens when Re-Evaluate is chosen)
    get hasReasonDialog() {
        return !!this.reasonRowId;
    }

    get reasonTitle() {
        const row = this.rows.find((r) => r.id === this.reasonRowId);
        return row ? `Reason to re-evaluate ${row.name}` : 'Reason to re-evaluate';
    }

    openReasonDialog(row) {
        this.reasonRowId = row.id;
        this.reasonPrevious = row.status;
        this.reasonText = row.reason || '';
        this.reasonError = undefined;
    }

    handleEditReason(event) {
        const row = this.rows.find((r) => r.id === event.currentTarget.dataset.id);
        if (row) {
            this.openReasonDialog(row);
        }
    }

    handleReasonInput(event) {
        this.reasonText = event.detail.value;
        this.reasonError = undefined;
    }

    handleReasonConfirm() {
        const reason = (this.reasonText || '').trim();
        if (!reason) {
            this.reasonError = 'Enter the reason for Re-Evaluate.';
            return;
        }
        const id = this.reasonRowId;
        this.rows = this.rows.map((r) => (r.id === id ? { ...r, status: RE_EVALUATE, reason } : r));
        this.reasonRowId = undefined;
    }

    // Cancel puts the row back to what it was before Re-Evaluate was picked (or keeps the earlier Re-Evaluate reason)
    handleReasonCancel() {
        const id = this.reasonRowId;
        this.rows = this.rows.map((r) => {
            if (r.id !== id) {
                return r;
            }
            return r.reason ? r : { ...r, status: this.reasonPrevious };
        });
        this.reasonRowId = undefined;
    }

    handleReasonKeydown(event) {
        if (event.key === 'Escape') {
            this.handleReasonCancel();
        }
    }

    stopClick(event) {
        event.stopPropagation();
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
        const allApproved = this.editableRows.every((row) => row.status === APPROVED);
        try {
            await submitInstallments({
                proposalId: this.recordId,
                rowsJson: JSON.stringify(
                    this.editableRows.map((row) => ({
                        id: row.id,
                        decision: row.status,
                        reason: row.status === RE_EVALUATE ? row.reason : null
                    }))
                )
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Submitted',
                    message: allApproved
                        ? 'Yearly installments updated and the proposal is Finance Manager Approved.'
                        : 'Yearly installments updated. The proposal is sent back for Re-Evaluate with your reason.',
                    variant: 'success'
                })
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