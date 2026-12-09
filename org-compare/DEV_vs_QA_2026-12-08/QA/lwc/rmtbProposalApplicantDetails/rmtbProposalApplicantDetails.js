import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { loadStyle } from 'lightning/platformResourceLoader';
import modalResizeCss from '@salesforce/resourceUrl/CustomModelCSS1';
import getProposalSummary from '@salesforce/apex/ProposalApplicantDetailsController.getProposalSummary';

// RMTB version of proposalApplicantDetails: same header and header actions, but the body is the
// RMTB application (rmtbApplicationDetails) and Check Eligibility / Grant Team Response use the RM
// clones. Reviewer Mapping and Re-Open Section reuse the existing components unchanged.
export default class RmtbProposalApplicantDetails extends LightningElement {
    _recordId;
    proposalSummary = {};
    _cssLoaded = false;

    proposalIdInput = '';
    showGrantManagerModal = false;
    showGrantTeamResponseModal = false;
    showReviewerMappingModal = false;
    showReOpenSectionModal = false;

    connectedCallback() {
        if (this._cssLoaded) {
            return;
        }
        this._cssLoaded = true;
        loadStyle(this, modalResizeCss).catch(() => {
            // Non-fatal: the component still works at default modal width.
        });
    }

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        this.loadSummary();
    }

    @wire(CurrentPageReference)
    wiredPageReference(pageReference) {
        const pageRecordId = pageReference?.state?.c__recordId || pageReference?.state?.recordId;
        if (pageRecordId && !this.recordId) {
            this.recordId = pageRecordId;
        }
    }

    async loadSummary() {
        if (!this._recordId) {
            return;
        }
        try {
            this.proposalSummary = await getProposalSummary({ proposalId: this._recordId });
        } catch (e) {
            this.proposalSummary = {};
        }
    }

    get bannerSubtitle() {
        const parts = [
            this.proposalSummary?.proposalIdDisplay,
            this.proposalSummary?.applicantName,
            this.proposalSummary?.schemeItemName
        ].filter(Boolean);
        return parts.length > 0
            ? parts.join(' / ')
            : 'View and manage all details related to the proposal and applicant.';
    }

    get showInput() {
        return !this.recordId;
    }

    handleProposalIdChange(event) {
        this.proposalIdInput = event.target.value;
    }

    handleLoad() {
        if (this.proposalIdInput) {
            this.recordId = this.proposalIdInput;
        }
    }

    handleOpenGrantManager() {
        this.showGrantManagerModal = true;
    }

    handleCloseGrantManager() {
        this.showGrantManagerModal = false;
    }

    handleOpenGrantTeamResponse() {
        this.showGrantTeamResponseModal = true;
    }

    handleCloseGrantTeamResponse() {
        this.showGrantTeamResponseModal = false;
    }

    handleOpenReviewerMapping() {
        this.showReviewerMappingModal = true;
    }

    handleCloseReviewerMapping() {
        this.showReviewerMappingModal = false;
    }

    handleOpenReOpenSection() {
        this.showReOpenSectionModal = true;
    }

    handleCloseReOpenSection() {
        this.showReOpenSectionModal = false;
    }
}