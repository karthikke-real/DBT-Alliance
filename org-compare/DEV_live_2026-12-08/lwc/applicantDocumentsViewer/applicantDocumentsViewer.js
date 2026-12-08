import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getInterviewDocuments from '@salesforce/apex/InterviewDocumentsController.getInterviewDocuments';
import updateDocumentStatus from '@salesforce/apex/InterviewDocumentsController.updateDocumentStatus';
import moveToPostInterview from '@salesforce/apex/InterviewDocumentsController.moveToPostInterview';
import notifyApplicant from '@salesforce/apex/InterviewDocumentsController.notifyApplicant';
import LightningConfirm from 'lightning/confirm';

const STATUS_APPROVED = 'Approved';

// Status values used across Account_Document__c.Document_status__c,
// Publications__c.Status__c, Patents__c.Upload_Status__c and
// User_Documents__c.Upload_Status__c aren't identical picklists, but they're
// close enough (Pending / Submitted-Uploaded / Re-Submit / Approved, with
// small label variations) that one pill-class map covers all of them.
const PILL_CLASS_BY_STATUS = {
    Approved: 'adv-pill adv-pill_approved',
    'Re-Submit': 'adv-pill adv-pill_resubmit',
    Pending: 'adv-pill adv-pill_pending',
    Submitted: 'adv-pill adv-pill_submitted',
    Uploaded: 'adv-pill adv-pill_submitted',
    'Submitted/uploaded': 'adv-pill adv-pill_submitted',
    'Submitted/Uploaded': 'adv-pill adv-pill_submitted'
};

// Reusable "Verify Docs" content - takes a Proposal Id and lists every
// document link a reviewer needs: Host Account Documents, CV, Publications,
// Patents. No modal chrome of its own - the parent wraps it in a modal,
// same pattern as c-grants-manager-response-items etc. First used from
// myEligibilityChecks' Interview tab, but kept generic (just @api recordId)
// so any other screen can drop it in later. Each row has Approve/Re-Submit
// buttons that update that record's own status field directly - both are
// disabled once a row is already Approved.
// Re-Submit is NOT saved when clicked: the Grants Member gives a reason, the row is only marked "pending" on
// screen, and nothing is written until Notify Applicant is clicked - that one call saves the status + reason of
// every pending row and sends the applicant ONE notification and ONE email.
export default class ApplicantDocumentsViewer extends LightningElement {
    @api recordId;

    isLoading = true;
    isMoving = false;
    isNotifying = false;
    rawResult;
    // recordId -> reason, for rows marked Re-Submit on screen but not yet sent
    pending = {};
    editingId;
    draftReason = '';
    draftError;
    error;
    accountDocuments = [];
    cvDocuments = [];
    publications = [];
    patents = [];
    requiredDocuments = [];
    otherGrants = [];
    previousDbtGrants = [];

    connectedCallback() {
        this.loadDocuments();
    }

    // Once the documents have loaded, bring the header back into view: some browsers/layouts leave the popup's
    // scroll area scrolled past it, which hid the header.
    needsScrollToHeader = false;
    scrolledToHeader = false;

    renderedCallback() {
        if (this.needsScrollToHeader && !this.isLoading) {
            this.needsScrollToHeader = false;
            const banner = this.template.querySelector('.adv-banner');
            if (banner) {
                banner.scrollIntoView({ block: 'nearest' });
            }
        }
    }

    async loadDocuments() {
        if (!this.recordId) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            this.rawResult = await getInterviewDocuments({ proposalId: this.recordId });
            this.buildRows();
        } catch (e) {
            this.error = this.getErrorMessage(e);
        } finally {
            this.isLoading = false;
            // first load only - not after Approve / Notify reloads, which must keep the scroll position
            if (!this.scrolledToHeader) {
                this.scrolledToHeader = true;
                this.needsScrollToHeader = true;
            }
        }
    }

    // (Re)builds every list from the last server result + the on-screen pending Re-Submits.
    buildRows() {
        const result = this.rawResult || {};
        this.accountDocuments = this.mapRows(result.accountDocuments);
        this.cvDocuments = this.mapRows(result.cvDocuments);
        this.publications = this.mapRows((result.publications || []).map((pub) => ({ ...pub, name: pub.title })));
        this.patents = this.mapRows((result.patents || []).map((pat) => ({ ...pat, name: pat.title })));
        this.requiredDocuments = this.mapRows(result.requiredDocuments);
        this.otherGrants = this.mapRows(result.otherGrants);
        this.previousDbtGrants = this.mapRows(result.previousDbtGrants);
    }

    mapRows(rows) {
        return (rows || []).map((row) => {
            const pendingReason = this.pending[row.id];
            const isPending = pendingReason !== undefined;
            const savedReason = row.status === 'Re-Submit' ? row.reason : undefined;
            return {
                ...row,
                statusLabel: isPending ? 'Re-Submit (pending notify)' : row.status || 'Pending',
                statusClass: isPending
                    ? 'adv-pill adv-pill_pending-notify'
                    : PILL_CLASS_BY_STATUS[row.status] || 'adv-pill adv-pill_pending',
                reasonText: isPending ? pendingReason : savedReason,
                resubmitLabel: isPending ? 'Undo' : 'Re-Submit',
                isEditing: this.editingId === row.id,
                hasUrl: !!row.url,
                fileName: this.fileNameFromUrl(row.url),
                metaLine: row.description || this.fileNameFromUrl(row.url),
                showMeta: !!(row.description || this.fileNameFromUrl(row.url) || row.url),
                isApproved: row.status === STATUS_APPROVED
            };
        });
    }

    async handleMoveToPreAward() {
        if (!this.recordId || this.isMoving) {
            return;
        }
        if (this.pendingCount > 0) {
            this.showToast('Pending Re-Submit requests', 'Click Notify Applicant (or Undo the pending Re-Submits) before moving to Pre-Award.', 'warning');
            return;
        }
        this.isMoving = true;
        try {
            await moveToPostInterview({ proposalId: this.recordId });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Moved to Pre-Award',
                    message: 'Interview stage updated to Post-Interview.',
                    variant: 'success'
                })
            );
            this.dispatchEvent(new CustomEvent('movecomplete'));
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Error',
                    message: this.getErrorMessage(e),
                    variant: 'error'
                })
            );
        } finally {
            this.isMoving = false;
        }
    }

    async handleApprove(event) {
        const recordId = event.currentTarget.dataset.id;
        if (this.pending[recordId] !== undefined) {
            // approving a row cancels its pending Re-Submit
            const { [recordId]: removed, ...rest } = this.pending; // eslint-disable-line no-unused-vars
            this.pending = rest;
        }
        this.editingId = undefined;
        await this.updateStatus(recordId, STATUS_APPROVED);
    }

    // Re-Submit: opens the reason box for the row; on an already-pending row it is "Undo".
    handleResubmit(event) {
        const recordId = event.currentTarget.dataset.id;
        if (this.pending[recordId] !== undefined) {
            const { [recordId]: removed, ...rest } = this.pending; // eslint-disable-line no-unused-vars
            this.pending = rest;
            this.editingId = undefined;
        } else {
            this.editingId = recordId;
            this.draftReason = '';
            this.draftError = undefined;
        }
        this.buildRows();
    }

    handleDraftChange(event) {
        this.draftReason = event.target.value;
        if (this.draftError) {
            this.draftError = undefined;
        }
    }

    handleCancelDraft() {
        this.editingId = undefined;
        this.draftReason = '';
        this.draftError = undefined;
        this.buildRows();
    }

    // "Add Re-Submit": reason is mandatory; only marks the row on screen.
    handleSaveDraft(event) {
        const recordId = event.currentTarget.dataset.id;
        const reason = (this.draftReason || '').trim();
        if (!reason) {
            this.draftError = 'Please enter the reason for re-submission.';
            return;
        }
        this.pending = { ...this.pending, [recordId]: reason };
        this.editingId = undefined;
        this.draftReason = '';
        this.draftError = undefined;
        this.buildRows();
    }

    // "Notify Applicant": the single point where Re-Submits are saved and the applicant is told.
    async handleNotifyApplicant() {
        if (this.pendingCount === 0 || this.isNotifying) {
            return;
        }
        const count = this.pendingCount;
        const confirmed = await LightningConfirm.open({
            message: `Are you sure you want to send the email to the applicant? They will receive ONE email and ONE notification listing ${count} document${count === 1 ? '' : 's'} to re-submit, and the status of ${count === 1 ? 'this document' : 'these documents'} will be changed to Re-Submit.`,
            variant: 'header',
            label: 'Send email to applicant?',
            theme: 'warning'
        });
        if (!confirmed) {
            return;
        }
        this.isNotifying = true;
        try {
            // plain { recordId: reason } map - copy the reactive object into a plain one
            const reasonByRecordId = JSON.parse(JSON.stringify(this.pending));
            const result = await notifyApplicant({ proposalId: this.recordId, reasonByRecordId });
            this.pending = {};
            this.editingId = undefined;
            this.showToast(
                'Applicant notified',
                `${result.applicantName || 'The applicant'} has been emailed and notified about ${result.documentCount} document${result.documentCount === 1 ? '' : 's'}.`,
                'success'
            );
            await this.loadDocuments();
        } catch (e) {
            this.showToast('Could not notify the applicant', this.getErrorMessage(e), 'error');
        } finally {
            this.isNotifying = false;
        }
    }

    // Lets the parent warn before it closes the popup with unsent Re-Submits.
    @api
    get hasPendingChanges() {
        return this.pendingCount > 0;
    }

    get pendingCount() {
        return Object.keys(this.pending).length;
    }

    get notifyDisabled() {
        return this.pendingCount === 0 || this.isNotifying;
    }

    get notifyLabel() {
        return this.pendingCount > 0 ? `Notify Applicant (${this.pendingCount})` : 'Notify Applicant';
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    async updateStatus(recordId, status) {
        if (!recordId) {
            return;
        }
        try {
            await updateDocumentStatus({ recordId, status });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Status updated',
                    message: `Marked as ${status}.`,
                    variant: 'success'
                })
            );
            await this.loadDocuments();
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Error',
                    message: this.getErrorMessage(e),
                    variant: 'error'
                })
            );
        }
    }

    // S3 keys look like '<folder>/<uuid>_<original file name>' - show just the
    // file name. Same helper as used elsewhere in the proposal review forms
    // (e.g. proposalApplicationFormFull.fileNameFromUrl).
    fileNameFromUrl(url) {
        const raw = (url || '').split('?')[0].split('/').pop() || '';
        let name = raw;
        try {
            name = decodeURIComponent(raw);
        } catch (e) {
            name = raw;
        }
        return name.replace(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_/i, '');
    }

    get hasAccountDocuments() {
        return this.accountDocuments.length > 0;
    }

    get hasCvDocuments() {
        return this.cvDocuments.length > 0;
    }

    get hasPublications() {
        return this.publications.length > 0;
    }

    get hasPatents() {
        return this.patents.length > 0;
    }

    get hasRequiredDocuments() {
        return this.requiredDocuments.length > 0;
    }

    get hasOtherGrants() {
        return this.otherGrants.length > 0;
    }

    get hasPreviousDbtGrants() {
        return this.previousDbtGrants.length > 0;
    }

    get hasAnyDocuments() {
        return (
            this.hasRequiredDocuments ||
            this.hasAccountDocuments ||
            this.hasCvDocuments ||
            this.hasPublications ||
            this.hasPatents ||
            this.hasOtherGrants ||
            this.hasPreviousDbtGrants
        );
    }

    get requiredDocumentsCountLabel() {
        return `${this.requiredDocuments.length} document${this.requiredDocuments.length === 1 ? '' : 's'}`;
    }

    get otherGrantsCountLabel() {
        return `${this.otherGrants.length} record${this.otherGrants.length === 1 ? '' : 's'}`;
    }

    get previousDbtGrantsCountLabel() {
        return `${this.previousDbtGrants.length} record${this.previousDbtGrants.length === 1 ? '' : 's'}`;
    }

    // Host institution (Account) name(s) of the proposal, shown in the header
    get hostName() {
        return this.rawResult && this.rawResult.hostName;
    }

    get accountDocumentsCountLabel() {
        return `${this.accountDocuments.length} document${this.accountDocuments.length === 1 ? '' : 's'}`;
    }

    get cvDocumentsCountLabel() {
        return `${this.cvDocuments.length} document${this.cvDocuments.length === 1 ? '' : 's'}`;
    }

    get publicationsCountLabel() {
        return `${this.publications.length} record${this.publications.length === 1 ? '' : 's'}`;
    }

    get patentsCountLabel() {
        return `${this.patents.length} record${this.patents.length === 1 ? '' : 's'}`;
    }

    getErrorMessage(error) {
        if (Array.isArray(error?.body)) {
            return error.body.map((e) => e.message).join(', ');
        }
        if (error?.body?.message) {
            return error.body.message;
        }
        if (typeof error?.message === 'string') {
            return error.message;
        }
        return 'An unexpected error occurred while loading documents.';
    }
}