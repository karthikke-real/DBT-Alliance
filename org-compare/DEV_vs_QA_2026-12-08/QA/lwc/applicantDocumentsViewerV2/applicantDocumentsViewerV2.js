import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getInterviewDocuments from '@salesforce/apex/InterviewDocumentsV2Controller.getInterviewDocuments';
import updateDocumentStatus from '@salesforce/apex/InterviewDocumentsV2Controller.updateDocumentStatus';
import moveToPostInterview from '@salesforce/apex/InterviewDocumentsV2Controller.moveToPostInterview';
import notifyApplicant from '@salesforce/apex/InterviewDocumentsV2Controller.notifyApplicant';
import LightningConfirm from 'lightning/confirm';

const STATUS_APPROVED = 'Approved';

// Same status -> pill map as applicantDocumentsViewer (the status picklists of the different
// objects aren't identical but are close enough for one map).
const PILL_CLASS_BY_STATUS = {
    Approved: 'adv-pill adv-pill_approved',
    'Re-Submit': 'adv-pill adv-pill_resubmit',
    Pending: 'adv-pill adv-pill_pending',
    Submitted: 'adv-pill adv-pill_submitted',
    Uploaded: 'adv-pill adv-pill_submitted',
    'Submitted/uploaded': 'adv-pill adv-pill_submitted',
    'Submitted/Uploaded': 'adv-pill adv-pill_submitted'
};

// "Verify Docs" content for Collaborative Grants (MCG / CCG / CDG) - clone of
// applicantDocumentsViewer. These schemes have several applicants (PIs) per proposal, so it shows
// the Host Institution documents first, then the Proposal's own documents, then one tab per
// applicant (tab name = the applicant's name) listing that applicant's CV, Publications, Patents
// and Other-grants supporting documents, laid out the same way as the original component. Approve / Re-Submit / Notify Applicant / Move to Pre-Award
// behave exactly as in the original: Re-Submit is only marked on screen until Notify Applicant is
// clicked, which saves every pending row and sends ONE notification and ONE email.
export default class ApplicantDocumentsViewerV2 extends LightningElement {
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
    sections = [];
    activeApplicantKey;

    connectedCallback() {
        this.loadDocuments();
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
        }
    }

    // (Re)builds the visible list from the last server result + the on-screen pending Re-Submits:
    // Host Institution Documents, Proposal Documents, then a tab per applicant (APA) showing that
    // applicant's CV / Publications / Patents / Other grants documents.
    buildRows() {
        const result = this.rawResult || {};
        const applicants = result.applicants || [];
        const visible = [];

        const hostRows = this.mapRows(result.accountDocuments);
        if (hostRows.length > 0) {
            visible.push(this.toSection('host', 'Host Institution Documents', 'document', hostRows, true));
        }

        const proposalRows = this.mapRows(result.proposalDocuments);
        if (proposalRows.length > 0) {
            visible.push(this.toSection('proposal', 'Proposal Documents', 'document', proposalRows, false));
        }

        if (applicants.length > 0) {
            if (!applicants.some((applicant) => applicant.apaId === this.activeApplicantKey)) {
                this.activeApplicantKey = applicants[0].apaId;
            }
            visible.push({
                key: 'applicant-tabs',
                isTabBar: true,
                tabs: applicants.map((applicant) => {
                    const isActive = applicant.apaId === this.activeApplicantKey;
                    return {
                        key: applicant.apaId,
                        label: applicant.contactName || 'Applicant',
                        className: 'adv-tab' + (isActive ? ' adv-tab_active' : ''),
                        selected: isActive ? 'true' : 'false'
                    };
                })
            });

            const active = applicants.find((applicant) => applicant.apaId === this.activeApplicantKey);
            const sectionDefs = [
                { key: 'cv', title: 'CV / Curriculum Vitae', unit: 'document', rows: active.cvDocuments },
                {
                    key: 'publications',
                    title: 'Publications',
                    unit: 'record',
                    rows: (active.publications || []).map((pub) => ({ ...pub, name: pub.title }))
                },
                {
                    key: 'patents',
                    title: 'Patents',
                    unit: 'record',
                    rows: (active.patents || []).map((pat) => ({ ...pat, name: pat.title }))
                },
                { key: 'otherGrants', title: 'Other Grants Supporting Docs', unit: 'record', rows: active.otherGrants }
            ];
            let shown = 0;
            sectionDefs.forEach((def) => {
                const rows = this.mapRows(def.rows);
                if (rows.length > 0) {
                    shown += 1;
                    visible.push(this.toSection(def.key + '-' + active.apaId, def.title, def.unit, rows, false));
                }
            });
            if (shown === 0) {
                visible.push({ key: 'applicant-empty', isEmptyNote: true });
            }
        }

        this.sections = visible;
    }

    handleSelectApplicantTab(event) {
        this.activeApplicantKey = event.currentTarget.dataset.key;
        this.editingId = undefined;
        this.buildRows();
    }

    toSection(key, title, unit, rows, showHostNote) {
        return {
            key,
            title,
            countLabel: `${rows.length} ${unit}${rows.length === 1 ? '' : 's'}`,
            rows,
            isSection: true,
            showHostNote
        };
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
            this.showToast('Moved to Pre-Award', 'Interview stage updated to Post-Interview.', 'success');
            this.dispatchEvent(new CustomEvent('movecomplete'));
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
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

    get hasAnyDocuments() {
        return this.sections.length > 0;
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
            this.showToast('Status updated', `Marked as ${status}.`, 'success');
            await this.loadDocuments();
        } catch (e) {
            this.showToast('Error', this.getErrorMessage(e), 'error');
        }
    }

    // S3 keys look like '<folder>/<uuid>_<original file name>' - show just the file name.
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