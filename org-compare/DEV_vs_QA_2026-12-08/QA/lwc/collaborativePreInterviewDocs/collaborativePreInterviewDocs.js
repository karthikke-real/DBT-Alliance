import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDetails from '@salesforce/apex/CollabPreInterviewDetailsCtrl.getDetails';
import markEligibleForPostInterviewPreAward from '@salesforce/apex/InterviewDocumentsV2Controller.markEligibleForPostInterviewPreAward';
import updatePreInterviewDocumentationVerification from '@salesforce/apex/InterviewDocumentsV2Controller.updatePreInterviewDocumentationVerification';
// Host Institution (Account) Documents: Approve / Re-Submit / Notify Applicant behave as in Applicant Documents Viewer V2
import getInterviewDocuments from '@salesforce/apex/InterviewDocumentsV2Controller.getInterviewDocuments';
import updateDocumentStatus from '@salesforce/apex/InterviewDocumentsV2Controller.updateDocumentStatus';
import notifyApplicant from '@salesforce/apex/InterviewDocumentsV2Controller.notifyApplicant';
import makeHostNotForProfit from '@salesforce/apex/InterviewDocumentsV2Controller.makeHostNotForProfit';
import LightningConfirm from 'lightning/confirm';
import getPreInterviewReturnComment from '@salesforce/apex/InterviewDocumentsV2Controller.getPreInterviewReturnComment';
import PreInterviewReturnCommentModal from 'c/preInterviewReturnCommentModal';

const STATUS_APPROVED = 'Approved';
const STATUS_PILL = {
    Approved: 'slds-badge slds-theme_success',
    'Re-Submit': 'slds-badge slds-theme_warning',
    Pending: 'slds-badge'
};

// Column definitions per table: [label, row field, kind]. Every table ends with the read-only
// "Added at Pre-Interview" checkbox (addedInPreInterview). The first column of every row links to the record
// (objectApiName), opened in a new browser tab.
const TABLES = [
    {
        key: 'publications', title: 'Publications', icon: 'utility:knowledge_base', source: 'publications', objectApiName: 'Publications__c',
        columns: [
            ['Title of publication', 'title'], ['Author names', 'authorNames'], ['Applicant role', 'applicantRole'],
            ['Journal name', 'journalName'], ['Number of citations', 'numberOfCitations', 'number'], ['PMID / DOI / URL', 'pmidDoiUrl']
        ]
    },
    {
        key: 'patents', title: 'Patents', icon: 'utility:light_bulb', source: 'patents', objectApiName: 'Patents__c',
        columns: [
            ['Title', 'title'], ['Patent Number', 'patentNumber'], ['Inventors', 'inventors'], ['Filing / Granted Date', 'filingGrantedDate', 'date'],
            ['Country and agency', 'grantingAgencyCountry'], ['Status', 'status']
        ]
    },
    {
        key: 'previousGrants', title: 'Previous Grants', icon: 'utility:record', source: 'previousDbtGrants', objectApiName: 'Other_Grants__c',
        columns: [
            ['ID', 'name'], ['Reference Number', 'previousReferenceNumber'], ['Scheme', 'previousScheme'],
            ['Project Title', 'previousProjectTitle'], ['Decision', 'previousDecision'],
            ['Key Differences From Previous Application', 'keyDifferences']
        ]
    },
    {
        key: 'otherGrants', title: 'Other Ongoing Grants', icon: 'utility:file', source: 'otherGrants', objectApiName: 'Other_Grants__c',
        columns: [
            ['ID', 'name'], ['Funding Agency & Scheme', 'fundingAgencyAndScheme'], ['Project Title', 'ongoingProjectTitle'],
            ['Abstract', 'ongoingAbstract', 'richtext'], ['Overlap With Current Application', 'overlap', 'richtext'],
            ['Type of Funding', 'typeOfFunding'], ['Your Role', 'roleOnApplication'],
            ['Expected Date of Decision', 'expectedDecisionDate', 'date']
        ]
    },
    {
        key: 'existingGrants', title: 'Existing Grants', icon: 'utility:moneybag', source: 'existingGrants', objectApiName: 'Existing_Grants__c',
        columns: [
            ['Funding Source', 'fundingSource'], ['Project Title', 'title'], ['Start Date', 'startDate', 'date'], ['End Date', 'endDate', 'date'],
            ['Amount', 'amount', 'number'], ['Currency', 'currencyName'], ['Your role in the project', 'roleInProject']
        ]
    }
];

const numberFormat = new Intl.NumberFormat('en-IN');
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function formatDate(value) {
    const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(value || '');
    return match ? `${match[3]} ${MONTHS[Number(match[2]) - 1]} ${match[1]}` : '';
}

function formatCell(record, field, kind) {
    const value = record[field];
    if (value === null || value === undefined || value === '') {
        return '';
    }
    if (kind === 'date') {
        return formatDate(value);
    }
    if (kind === 'number') {
        return numberFormat.format(value);
    }
    return String(value);
}

// Read-only view of the Publications, Patents, Previous Grants, Other Ongoing Grants and Existing Grants of every
// applicant, one tab per applicant. A table with no records is not shown. The Close button fires 'close' for the
// parent to hide the modal.
export default class CollaborativePreInterviewDocs extends NavigationMixin(LightningElement) {
    _recordId;
    applicants = [];
    isLoading = true;
    isMoving = false;
    isVerifying = false;
    error;

    // Host Institution documents (Proposal > Applicant Host Association > Host > Account Documents)
    accountDocs = [];
    // recordId -> reason, for rows marked Re-Submit on screen but not yet sent by Notify Applicant
    pending = {};
    editingId;
    draftReason = '';
    draftError;
    isNotifying = false;
    isMarkingNfp = false;
    hostNotForProfit = false;
    hostAccountName = '';
    // Host Institution Documents is its own custom collapsible section (not lightning-accordion)
    // so the host name + Verified badge can share the same header line as the title.
    hostSectionExpanded = true;

    // Set by the caller on Committee Pack only - hides Return/Verified there and shows
    // "Eligible for Pre-Award" instead. Defaults to false (Return/Verified shown) everywhere
    // else, unchanged from before.
    @api hideVerificationButtons = false;

    // Passed in by the caller (Eligible_For_Post_Interview_Pre_Award__c on the Proposal) - once
    // true, "Eligible for Pre-Award" has already done its job and is disabled to prevent
    // re-clicking.
    @api eligibleForPostInterviewPreAward = false;

    get showVerificationButtons() {
        return !this.hideVerificationButtons;
    }

    get isMoveToPreAwardDisabled() {
        return this.isMoving || this.eligibleForPostInterviewPreAward;
    }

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

    get hasApplicants() {
        return this.applicants.length > 0;
    }

    async load(proposalId) {
        this.isLoading = true;
        this.error = undefined;
        try {
            const result = await getDetails({ proposalId });
            await this.loadAccountDocuments(proposalId);
            const applicants = (result || []).map((applicant) => this.buildApplicant(applicant));
            await this.addRecordLinks(applicants);
            this.applicants = applicants;
        } catch (error) {
            this.applicants = [];
            this.error = (error && error.body && error.body.message) || (error && error.message) || 'Unable to load the details.';
        } finally {
            this.isLoading = false;
        }
    }

    // Host Institution documents of the proposal; a failure here must not hide the rest of the details.
    async loadAccountDocuments(proposalId) {
        try {
            const docs = await getInterviewDocuments({ proposalId });
            this.rawAccountDocs = (docs && docs.accountDocuments) || [];
            this.hostNotForProfit = !!(docs && docs.hostNotForProfit);
            this.hostAccountName = (docs && docs.hostAccountName) || '';
        } catch (e) {
            this.rawAccountDocs = [];
            this.hostNotForProfit = false;
            this.hostAccountName = '';
        }
        this.buildAccountDocs();
    }

    buildAccountDocs() {
        this.accountDocs = (this.rawAccountDocs || []).map((doc) => {
            const pendingReason = this.pending[doc.id];
            const isPending = pendingReason !== undefined;
            const statusIsPending = (doc.status || 'Pending') === 'Pending';
            return {
                ...doc,
                fileNameLabel: doc.fileName || '—',
                statusLabel: isPending ? 'Re-Submit (pending notify)' : doc.status || 'Pending',
                statusClass: isPending ? 'slds-badge slds-theme_warning' : STATUS_PILL[doc.status] || 'slds-badge',
                reasonText: isPending ? pendingReason : doc.status === 'Re-Submit' ? doc.reason : undefined,
                resubmitLabel: isPending ? 'Undo' : 'Re-Submit',
                // Already committed as Re-Submit on the server - disabled so it can't be re-submitted
                // again. A still-local pending edit (resubmitLabel 'Undo') stays clickable.
                resubmitDisabled: doc.status === STATUS_APPROVED || (doc.status === 'Re-Submit' && !isPending),
                // Approve only makes sense once the applicant has actually submitted a file - enabled
                // for Submitted/Uploaded, disabled for Pending, Re-Submit and already-Approved.
                approveDisabled: doc.status !== 'Submitted' && doc.status !== 'Uploaded',
                hasUrl: !!doc.url,
                // View is disabled while the document's own Status is Pending (nothing to review yet).
                viewEnabled: !!doc.url && !statusIsPending,
                viewTitle: statusIsPending ? 'Not available while this document is Pending' : 'No file attached',
                isApproved: doc.status === STATUS_APPROVED,
                isEditing: this.editingId === doc.id,
                editKey: doc.id + '-edit'
            };
        });
    }

    get hasAccountDocs() {
        return this.accountDocs.length > 0;
    }

    // Set by the Collaborative Applications screen only: the Host Institution Documents section stays visible and says
    // "No document found." when the host has none. Defaults to false, so Fellowship Applications (which uses this same
    // component) keeps hiding the section when there are no documents.
    @api alwaysShowHostSection = false;

    get showHostSection() {
        return this.alwaysShowHostSection || this.hasAccountDocs;
    }

    get showNoHostDocs() {
        return !this.isLoading && !this.hasAccountDocs;
    }

    // "Make Host as NFP" is only enabled once every Host Institution document is Approved.
    get allAccountDocsApproved() {
        return this.hasAccountDocs && (this.rawAccountDocs || []).every((doc) => doc.status === STATUS_APPROVED);
    }

    get isMakeHostNfpDisabled() {
        return this.isMarkingNfp || this.hostNotForProfit || !this.allAccountDocsApproved;
    }

    get hostSectionLabel() {
        return 'Host Institution Documents (' + this.accountDocs.length + ')';
    }

    get showHostAccountName() {
        return !!this.hostAccountName;
    }

    get hostToggleIconName() {
        return this.hostSectionExpanded ? 'utility:chevrondown' : 'utility:chevronright';
    }

    toggleHostSection() {
        this.hostSectionExpanded = !this.hostSectionExpanded;
    }

    get pendingCount() {
        return Object.keys(this.pending).length;
    }

    // Lets the parent warn before it closes the popup with unsent Re-Submits.
    @api
    get hasPendingChanges() {
        return this.pendingCount > 0;
    }

    get notifyDisabled() {
        return this.pendingCount === 0 || this.isNotifying;
    }

    get notifyLabel() {
        return this.pendingCount > 0 ? 'Notify Applicant (' + this.pendingCount + ')' : 'Notify Applicant';
    }

    async handleApproveDoc(event) {
        const recordId = event.currentTarget.dataset.id;
        if (this.pending[recordId] !== undefined) {
            const { [recordId]: removed, ...rest } = this.pending; // eslint-disable-line no-unused-vars
            this.pending = rest;
        }
        this.editingId = undefined;
        try {
            await updateDocumentStatus({ recordId, status: STATUS_APPROVED });
            this.dispatchEvent(new ShowToastEvent({ title: 'Status updated', message: 'Marked as Approved.', variant: 'success' }));
            await this.loadAccountDocuments(this._recordId);
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message: this.errorMessage(e), variant: 'error' }));
        }
    }

    // Re-Submit opens the reason box; on a row that is already pending it is Undo.
    handleResubmitDoc(event) {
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
        this.buildAccountDocs();
    }

    handleDraftChange(event) {
        this.draftReason = event.target.value;
        this.draftError = undefined;
    }

    handleCancelDraft() {
        this.editingId = undefined;
        this.draftReason = '';
        this.draftError = undefined;
        this.buildAccountDocs();
    }

    // Add Re-Submit: the reason is mandatory; the row is only marked on screen until Notify Applicant.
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
        this.buildAccountDocs();
    }

    // Notify Applicant: saves every pending Re-Submit and sends ONE email + ONE notification.
    async handleNotifyApplicant() {
        if (this.pendingCount === 0 || this.isNotifying) {
            return;
        }
        const count = this.pendingCount;
        const confirmed = await LightningConfirm.open({
            message: 'Are you sure you want to send the email to the applicant? They will receive ONE email and ONE notification listing ' + count + ' document' + (count === 1 ? '' : 's') + ' to re-submit, and the status of ' + (count === 1 ? 'this document' : 'these documents') + ' will be changed to Re-Submit.',
            variant: 'header',
            label: 'Send email to applicant?',
            theme: 'warning'
        });
        if (!confirmed) {
            return;
        }
        this.isNotifying = true;
        try {
            const reasonByRecordId = JSON.parse(JSON.stringify(this.pending));
            const result = await notifyApplicant({ proposalId: this._recordId, reasonByRecordId });
            this.pending = {};
            this.editingId = undefined;
            this.dispatchEvent(new ShowToastEvent({
                title: 'Applicant notified',
                message: (result.applicantName || 'The applicant') + ' has been emailed and notified about ' + result.documentCount + ' document' + (result.documentCount === 1 ? '' : 's') + '.',
                variant: 'success'
            }));
            await this.loadAccountDocuments(this._recordId);
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({ title: 'Could not notify the applicant', message: this.errorMessage(e), variant: 'error' }));
        } finally {
            this.isNotifying = false;
        }
    }

    // "Make Host as NFP": sets Account.Not_for_Profit__c = true for this proposal's Host
    // Institution(s). The Apex side re-validates that every document is Approved.
    async handleMakeHostNfp() {
        if (!this._recordId || this.isMarkingNfp) {
            return;
        }
        this.isMarkingNfp = true;
        try {
            await makeHostNotForProfit({ proposalId: this._recordId });
            this.hostNotForProfit = true;
            this.dispatchEvent(new ShowToastEvent({ title: 'Host updated', message: 'Host Institution marked as Not for Profit.', variant: 'success' }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message: this.errorMessage(error), variant: 'error' }));
        } finally {
            this.isMarkingNfp = false;
        }
    }

    errorMessage(error) {
        if (Array.isArray(error?.body)) {
            return error.body.map((e) => e.message).join(', ');
        }
        return error?.body?.message || error?.message || 'An unexpected error occurred.';
    }

    // The first cell of every row becomes a link to the record. The URLs are generated up front (not on click) so the
    // browser opens them in a new tab as a normal link.
    async addRecordLinks(applicants) {
        const jobs = [];
        applicants.forEach((applicant) => applicant.tables.forEach((table) => table.rows.forEach((row) => {
            if (!row.recordId) {
                return;
            }
            jobs.push(this[NavigationMixin.GenerateUrl]({
                type: 'standard__recordPage',
                attributes: { recordId: row.recordId, objectApiName: table.objectApiName, actionName: 'view' }
            }).then((url) => {
                row.url = url;
                row.cells[0].isLink = true;
                row.cells[0].value = row.cells[0].value || 'Open record';
            }).catch(() => {}));
        })));
        await Promise.all(jobs);
    }

    buildApplicant(applicant) {
        const tables = TABLES.filter((table) => (applicant[table.source] || []).length > 0).map((table) => {
            const records = applicant[table.source] || [];
            return {
                key: applicant.apaId + '-' + table.key,
                title: table.title + ' (' + records.length + ')',
                icon: table.icon,
                objectApiName: table.objectApiName,
                columns: table.columns.map(([label]) => ({ key: label, label })),
                rows: records.map((record, index) => ({
                    key: record.id || String(index),
                    recordId: record.id,
                    url: undefined,
                    cells: table.columns.map(([label, field, kind]) => ({
                        key: label,
                        value: formatCell(record, field, kind),
                        isLink: false,
                        isRichText: kind === 'richtext'
                    })),
                    added: record.addedInPreInterview === true
                }))
            };
        });

        return {
            key: applicant.apaId,
            tabLabel: applicant.contactName || 'Applicant',
            hasTables: tables.length > 0,
            tables,
            // All sections expanded by default, matching the previous always-visible card layout.
            activeSectionNames: tables.map((table) => table.key)
        };
    }

    // Sets Eligible_For_Post_Interview_Pre_Award__c = true and advances Interview_Stage__c to
    // 'Post-Interview' (InterviewDocumentsV2Controller.markEligibleForPostInterviewPreAward) -
    // then tells the parent ('movecomplete') to close the modal and refresh the list.
    async handleMoveToPreAward() {
        if (!this._recordId || this.isMoving) {
            return;
        }
        this.isMoving = true;
        try {
            await markEligibleForPostInterviewPreAward({ proposalId: this._recordId });
            this.dispatchEvent(new ShowToastEvent({ title: 'Marked for Pre-Award', message: 'Proposal marked Eligible for Post-Interview/Pre-Award.', variant: 'success' }));
            this.dispatchEvent(new CustomEvent('movecomplete'));
        } catch (error) {
            const message = (error && error.body && error.body.message) || (error && error.message) || 'Unable to move to Pre-Award.';
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message, variant: 'error' }));
        } finally {
            this.isMoving = false;
        }
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    // Return asks for a comment first. The popup saves it together with the 'Returned' status;
    // Cancel changes nothing.
    async handleReturn() {
        if (!this._recordId || this.isVerifying) {
            return;
        }
        this.isVerifying = true;
        try {
            const proposalId = this._recordId;
            // Read every time, so the popup shows the comments saved so far.
            const previousComment = await getPreInterviewReturnComment({ proposalId });
            const result = await PreInterviewReturnCommentModal.open({
                size: 'small',
                description: 'Enter the comment for returning the Pre-Interview documentation',
                proposalId,
                previousComment
            });
            if (result === 'saved') {
                this.dispatchEvent(new ShowToastEvent({ title: 'Status updated', message: 'Pre-Interview documentation marked Returned.', variant: 'success' }));
            }
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message: this.errorMessage(error), variant: 'error' }));
        } finally {
            this.isVerifying = false;
        }
    }

    // Verified moves the proposal from Pre-Interview to Committee Pack, so the popup closes and
    // the list refreshes right away (same 'movecomplete' handling as "Eligible for Pre-Award").
    async handleVerified() {
        const success = await this.setVerificationStatus('Verified');
        if (success) {
            this.dispatchEvent(new CustomEvent('movecomplete'));
        }
    }

    // Sets Pre_Interview_Documentation_Verified__c on the Proposal (used by Verified).
    async setVerificationStatus(status) {
        if (!this._recordId || this.isVerifying) {
            return false;
        }
        this.isVerifying = true;
        try {
            await updatePreInterviewDocumentationVerification({ proposalId: this._recordId, status });
            this.dispatchEvent(new ShowToastEvent({ title: 'Status updated', message: 'Pre-Interview documentation marked ' + status + '.', variant: 'success' }));
            return true;
        } catch (error) {
            const message = (error && error.body && error.body.message) || (error && error.message) || 'Unable to update the status.';
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message, variant: 'error' }));
            return false;
        } finally {
            this.isVerifying = false;
        }
    }
}