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

    // Position / Organization shown as pills beside the collaborator name. One pill each when every visit agrees;
    // when they differ (a Replace can change them) one pill per visit, labelled with that visit's role.
    get detailPills() {
        return [
            ...this.pillsFor('Position', 'position'),
            ...this.pillsFor('Organization', 'organisation')
        ];
    }

    pillsFor(label, field) {
        const visits = this.visits || [];
        if (!visits.length) {
            return [];
        }
        const same = visits.every((v) => v[field] === visits[0][field]);
        return (same ? [visits[0]] : visits).map((v) => ({
            key: `${field}-${v.id}`,
            label: same ? label : `${label} (${v.roleLabel})`,
            value: v[field] || '—'
        }));
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}