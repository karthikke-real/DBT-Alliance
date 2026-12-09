import { LightningElement } from 'lwc';
import getProposalPage from '@salesforce/apex/ProposalDocumentController.getProposalPage';
import getDocumentsForProposal from '@salesforce/apex/ProposalDocumentController.getDocumentsForProposal';
import updateDocumentStatus from '@salesforce/apex/ProposalDocumentController.updateDocumentStatus';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

const PAGE_SIZE = 10;

export default class ProposalDocumentTable extends LightningElement {
    proposals = [];
    pageNumber = 1;
    pageSize = PAGE_SIZE;
    hasNext = false;
    isInitialLoading = true;
    isLoadingPage = false;
    lastCreatedDate = null;
    lastProposalId = null;
    cursorHistory = [];

    showDocumentModal = false;
    isDocumentLoading = false;
    selectedProposalId = null;
    selectedProposalIdentifier = '';
    selectedDocuments = [];
    searchKey = '';
    searchTimeout;

        actionOptions = [
        { label: 'Re-submit', value: 'Re-submit' },
        { label: 'Approved', value: 'Approved' }
        ];

    connectedCallback() {
        this.loadPage();
    }

    async loadPage() {
        this.isLoadingPage = true;
        try {
            const result = await getProposalPage({
                pageSize: this.pageSize,
                lastCreatedDate: this.lastCreatedDate,
                lastProposalId: this.lastProposalId,
                searchKey: this.searchKey
            });

            this.proposals = (result.proposals || []).map(proposal => ({
                ...proposal,
                statusClass: this.getStatusClass(proposal.proposalStatus)
            }));

            this.hasNext = result.hasNext;
            this.lastCreatedDate = result.lastCreatedDate;
            this.lastProposalId = result.lastProposalId;
        } catch (error) {
            console.error('Error loading proposal page', error);
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isInitialLoading = false;
            this.isLoadingPage = false;
        }
    }

    handleSearch(event) {
        this.searchKey = event.target.value.trim();

        clearTimeout(this.searchTimeout);

        this.searchTimeout = setTimeout(() => {
            this.pageNumber = 1;
            this.lastCreatedDate = null;
            this.lastProposalId = null;
            this.cursorHistory = [];
            this.loadPage();
        }, 400);
    }

    async handleViewDocuments(event) {
        const proposalId = event.currentTarget.dataset.id;
        const proposal = this.proposals.find(item => item.proposalId === proposalId);

        if (!proposalId) {
            return;
        }

        this.selectedProposalId = proposalId;
        this.selectedProposalIdentifier = proposal ? proposal.proposalIdentifier : '';
        this.selectedDocuments = [];
        this.showDocumentModal = true;
        this.isDocumentLoading = true;

        try {
            const documents = await getDocumentsForProposal({
                proposalId: proposalId
            });

            this.selectedDocuments = (documents || []).map(doc => ({
                ...doc,
                hasDocumentUrl: !!doc.documentUrl,
                actionValue: doc.status || '',
                statusClass: this.getStatusClass(doc.status)
            }));
        } catch (error) {
            console.error('Error loading documents for ' + proposalId, error);
            this.showToast('Error', this.getErrorMessage(error), 'error');
            this.selectedDocuments = [];
        } finally {
            this.isDocumentLoading = false;
        }
    }

    handleCloseModal() {
        this.showDocumentModal = false;
        this.selectedProposalId = null;
        this.selectedProposalIdentifier = '';
        this.selectedDocuments = [];
    }

    get showModalNoDocuments() {
        return !this.selectedDocuments.length;
    }

    getStatusClass(status) {
        if (!status) {
            return 'status-text status-default';
        }

        switch (status.toLowerCase()) {
            case 'approved':
                return 'status-text status-approved';
            case 'pending':
                return 'status-text status-pending';
            case 'submitted':
            case 'uploaded':
            case 'submitted/uploaded':
                return 'status-text status-submitted';
            case 're-submit':
                return 'status-text status-resubmit';
            case 'updated':
            case 'svgupdated':
                return 'status-text status-updated';
            case 'rejected':
                return 'status-text status-rejected';
            default:
                return 'status-text status-default';
        }
    }

  async handleActionChange(event) {
    const documentId = event.target.dataset.id;
    const objectApiName = event.target.dataset.object;
    const newStatus = event.detail.value;

    if (!documentId || !objectApiName || !newStatus) {
        return;
    }

    let oldStatus;

    this.selectedDocuments = this.selectedDocuments.map(doc => {
        if (doc.documentId === documentId) {
            oldStatus = doc.status;

            return {
                ...doc,
                status: newStatus,
                actionValue: newStatus,
                statusClass: this.getStatusClass(newStatus)
            };
        }

        return doc;
    });

    try {
        await updateDocumentStatus({
            documentId: documentId,
            objectApiName: objectApiName,
            status: newStatus
        });

        this.showToast(
            'Success',
            `Document status updated to ${newStatus}.`,
            'success'
        );

    } catch (error) {
        // Revert UI if backend update fails
        this.selectedDocuments = this.selectedDocuments.map(doc => {
            if (doc.documentId === documentId) {
                return {
                    ...doc,
                    status: oldStatus,
                    actionValue: oldStatus,
                    statusClass: this.getStatusClass(oldStatus)
                };
            }

            return doc;
        });

        this.showToast(
            'Error',
            this.getErrorMessage(error),
            'error'
        );
    }
}

    async handleNext() {
        if (!this.hasNext || this.isLoadingPage) {
            return;
        }

        this.cursorHistory.push({
            createdDate: this.lastCreatedDate,
            proposalId: this.lastProposalId
        });

        this.pageNumber++;
        await this.loadPage();
    }

    async handlePrevious() {
        if (this.pageNumber <= 1 || this.isLoadingPage) {
            return;
        }

        this.cursorHistory.pop();

        const previousCursor = this.cursorHistory.length > 0 ? this.cursorHistory[this.cursorHistory.length - 1] : null;

        if (!previousCursor) {
            this.lastCreatedDate = null;
            this.lastProposalId = null;
        } else {
            this.lastCreatedDate = previousCursor.createdDate;
            this.lastProposalId = previousCursor.proposalId;
        }

        this.pageNumber--;
        await this.loadPage();
    }

    get isPreviousDisabled() {
        return this.pageNumber <= 1 || this.isLoadingPage;
    }

    get isNextDisabled() {
        return !this.hasNext || this.isLoadingPage;
    }

    getErrorMessage(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        if (error && error.message) {
            return error.message;
        }
        return 'An unexpected error occurred.';
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({
            title: title,
            message: message,
            variant: variant
        }));
    }
}