import { LightningElement, api } from 'lwc';

const DATE_CHANGE_TYPE = 'Work Outside Host Institution (WOHI) - Date Change';

export default class ServiceRequestDateChangeView extends LightningElement {
    @api requestName;
    @api visitName;
    @api proposalId;
    @api requestType;
    @api startDate;
    @api endDate;
    @api newStartDate;
    @api newEndDate;
    @api visitStatus;
    @api fromDate;
    @api toDate;
    @api rejoinDate;
    @api justification;
    @api documents = [];

    get title() {
        const name = this.requestName || this.visitName || '';
        return name ? `View Details - ${name}` : 'View Details';
    }

    get isDateChange() {
        return this.requestType === DATE_CHANGE_TYPE;
    }

    get showLeaveFields() {
        return !this.isDateChange && !!(this.fromDate || this.toDate || this.rejoinDate || this.justification);
    }

    get hasDocuments() {
        return Array.isArray(this.documents) && this.documents.length > 0;
    }

    get statusDisplay() {
        return this.visitStatus || '—';
    }

    get proposalDisplay() {
        return this.proposalId || '—';
    }

    get typeDisplay() {
        return this.requestType || '—';
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}