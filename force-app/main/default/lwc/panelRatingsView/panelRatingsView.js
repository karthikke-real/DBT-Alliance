import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import getPanelRatings from '@salesforce/apex/PanelRatingsController.getPanelRatings';
import setPostAwardDecision from '@salesforce/apex/InterviewDocumentsV2Controller.setPostAwardDecision';
import DECISION_FIELD from '@salesforce/schema/Proposal__c.Eligible_For_Post_Interview_Pre_Award__c';

export default class PanelRatingsView extends LightningElement {
    _recordId;
    data = [];
    overallScore;
    isLoading = true;
    error;
    isSaving = false;
    decision;
    // Reject asks for the Reason for Rejection first (required by the Proposal validation rule)
    showRejectBox = false;
    rejectReason = '';
    rejectError;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value) {
            this.load(value);
        }
    }

    // current value of Proposal__c.Eligible_For_Post_Interview_Pre_Award__c (the picklist behind the 3 buttons)
    @wire(getRecord, { recordId: '$_recordId', fields: [DECISION_FIELD] })
    wiredProposal({ data }) {
        this.decision = data ? getFieldValue(data, DECISION_FIELD) : undefined;
    }

    // Once Approved, the decision is final: all 3 buttons are disabled (no re-clicking Waitlisted/Reject either).
    get isApproved() {
        return this.decision === 'Approved';
    }

    get eligibleDisabled() {
        return this.isSaving || this.isApproved;
    }

    get undecidedDisabled() {
        return this.isSaving || this.isApproved;
    }

    get rejectDisabled() {
        return this.isSaving || this.isApproved;
    }

    get decisionLabel() {
        return this.decision ? 'Current decision: ' + this.decision : 'No decision yet';
    }

    get decisionBadgeClass() {
        if (this.decision === 'Approved') {
            return 'prv-badge prv-badge_submitted';
        }
        if (this.decision === 'Reject') {
            return 'prv-badge prv-badge_reject';
        }
        return 'prv-badge prv-badge_pending';
    }

    // Approved / Waitlisted / Reject: saves the decision on the Proposal. Approved
    // also moves it to the Post-Interview stage, so the parent closes this popup and refreshes the list.
    // Reject: opens the Reason for Rejection box (nothing is saved until it is confirmed).
    handleReject() {
        this.showRejectBox = true;
        this.rejectReason = '';
        this.rejectError = undefined;
    }

    handleRejectReasonChange(event) {
        this.rejectReason = event.target.value;
        this.rejectError = undefined;
    }

    handleCancelReject() {
        this.showRejectBox = false;
        this.rejectReason = '';
        this.rejectError = undefined;
    }

    // Confirm Reject: the reason is mandatory; then the decision is saved and the Proposal Status becomes Rejected.
    async handleConfirmReject() {
        const reason = (this.rejectReason || '').trim();
        if (!reason) {
            this.rejectError = 'Please enter the reason for rejection.';
            return;
        }
        await this.saveDecision('Reject', reason);
    }

    // Approved / Waitlisted (Reject goes through handleReject + handleConfirmReject).
    async handleDecision(event) {
        const decision = event.currentTarget.dataset.decision;
        if (!this._recordId || !decision || this.isSaving) {
            return;
        }
        if (decision === 'Approved') {
            const confirmed = await LightningConfirm.open({
                message: 'Mark this proposal as Approved?',
                variant: 'header',
                label: decision,
                theme: 'warning'
            });
            if (!confirmed) {
                return;
            }
        }
        await this.saveDecision(decision, null);
    }

    async saveDecision(decision, reason) {
        if (!this._recordId || this.isSaving) {
            return;
        }
        this.isSaving = true;
        try {
            await setPostAwardDecision({ proposalId: this._recordId, decision, reason });
            await notifyRecordUpdateAvailable([{ recordId: this._recordId }]);
            this.dispatchEvent(new ShowToastEvent({ title: 'Saved', message: 'Marked as ' + decision + '.', variant: 'success' }));
            this.dispatchEvent(new CustomEvent('decisionsaved', { detail: { decision } }));
        } catch (error) {
            const message = (error && error.body && error.body.message) || (error && error.message) || 'Unable to save the decision.';
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message, variant: 'error' }));
        } finally {
            this.isSaving = false;
        }
    }
    async load(proposalId) {
        this.isLoading = true;
        this.error = undefined;
        try {
            const response = await getPanelRatings({ proposalId });
            this.data = (response && response.rows) || [];
            this.overallScore = response ? response.overallScore : undefined;
        } catch (error) {
            this.data = [];
            this.overallScore = undefined;
            this.error = (error && error.body && error.body.message) || (error && error.message) || 'Unable to load panel ratings.';
        } finally {
            this.isLoading = false;
        }
    }

    get overallScoreLabel() {
        return this.overallScore === null || this.overallScore === undefined ? '—' : this.overallScore;
    }

    // Only members with Conflict_Status__c = 'No Conflict' count toward this - a conflicted
    // member isn't expected to rate, so they shouldn't count against the submitted total.
    get noConflictMembers() {
        return this.data.filter((row) => row.conflictStatus === 'No Conflict');
    }

    get noConflictSubmittedCount() {
        return this.noConflictMembers.filter((row) => row.ratingSubmitted === true).length;
    }

    get noConflictTotalCount() {
        return this.noConflictMembers.length;
    }

    get submittedCountLabel() {
        return this.noConflictSubmittedCount + ' / ' + this.noConflictTotalCount;
    }

    get hasRows() {
        return !this.isLoading && !this.error && this.data.length > 0;
    }

    get rows() {
        return this.data.map((row) => ({
            key: row.id,
            committeeMasterName: row.committeeMasterName || '—',
            type: row.type || '—',
            conflictStatus: row.conflictStatus || '—',
            isNoConflict: row.conflictStatus === 'No Conflict',
            iDcmLabel: row.iDcm ? 'Yes' : 'No',
            ratingLabel: row.rating === null || row.rating === undefined ? '—' : row.rating,
            submittedLabel: row.ratingSubmitted ? 'Submitted' : 'Pending',
            submittedClass: row.ratingSubmitted ? 'prv-badge prv-badge_submitted' : 'prv-badge prv-badge_pending',
            rowClass: row.iDcm ? 'prv-row_idcm' : ''
        }));
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}