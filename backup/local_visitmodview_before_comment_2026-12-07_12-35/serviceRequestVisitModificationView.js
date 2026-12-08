import { LightningElement, api } from 'lwc';

export default class ServiceRequestVisitModificationView extends LightningElement {
    @api requestName;
    @api proposalId;
    @api requestType;
    @api dropReplace;
    @api justification;
    @api collaborationName;
    @api visits = [];

    get title() {
        const name = this.requestName || '';
        return name ? `View Details - ${name}` : 'View Details';
    }

    get proposalDisplay() {
        return this.proposalId || '—';
    }

    get typeDisplay() {
        return this.requestType || 'WOHI Visit Modification';
    }

    get dropReplaceDisplay() {
        return this.dropReplace || '—';
    }

    get justificationDisplay() {
        return this.justification || '—';
    }

    get collaborationDisplay() {
        return this.collaborationName || 'this collaborator';
    }

    get hasVisits() {
        return Array.isArray(this.visits) && this.visits.length > 0;
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}