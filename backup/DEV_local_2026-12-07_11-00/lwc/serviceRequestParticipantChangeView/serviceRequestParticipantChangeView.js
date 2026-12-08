import { LightningElement, api } from 'lwc';
import getParticipantChangeDetails from '@salesforce/apex/ServiceRequestApprovalController.getParticipantChangeDetails';

const DASH = '—';

export default class ServiceRequestParticipantChangeView extends LightningElement {
    @api requestId;
    @api requestName;
    @api proposalId;
    @api requestType;
    // the names shown in the list, used until / unless the details come back
    @api replacedName;
    @api newName;

    isLoading = true;
    error;
    role;
    oldCard;
    newCard;

    connectedCallback() {
        this.loadDetails();
    }

    async loadDetails() {
        this.isLoading = true;
        this.error = undefined;
        try {
            const result = await getParticipantChangeDetails({ serviceRequestId: this.requestId });
            this.role = result.role;
            this.oldCard = result.oldParticipant;
            this.newCard = result.newParticipant;
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Unable to load the request details.';
        } finally {
            this.isLoading = false;
        }
    }

    get title() {
        return this.requestName ? `View Details - ${this.requestName}` : 'View Details';
    }

    get proposalDisplay() {
        return this.proposalId || DASH;
    }

    get typeDisplay() {
        return this.requestType || DASH;
    }

    // "Sponsor", "Supervisor" or both (the role is a multi-select value)
    get roleLabel() {
        const role = (this.role || '').split(';').map((r) => r.trim()).filter(Boolean).join(' / ');
        return role || 'Participant';
    }

    get replacedDisplayName() {
        return this.oldCard?.name || this.replacedName || DASH;
    }

    get newDisplayName() {
        return this.newCard?.name || this.newName || DASH;
    }

    get bannerTitle() {
        return `${this.roleLabel} replaced`;
    }

    get hasAnyParticipant() {
        return !!(this.oldCard || this.newCard);
    }

    get showNoParticipant() {
        return !this.isLoading && !this.error && !this.hasAnyParticipant;
    }

    get replacedChip() {
        return `Replaced ${this.roleLabel}`;
    }

    get newChip() {
        return `New ${this.roleLabel}`;
    }

    get oldFacts() {
        return this.facts(this.oldCard, 'Replaced');
    }

    get newFacts() {
        return this.facts(this.newCard, 'New');
    }

    // the card's fields in the order of the form; the Status is the change's own (Replaced / New), not the PPA's Active / Inactive
    facts(card, statusLabel) {
        const value = (v) => (v === undefined || v === null || v === '' ? DASH : v);
        const c = card || {};
        return [
            { key: 'email', label: 'Email', value: value(c.email) },
            { key: 'phone', label: 'Telephone', value: value(c.phone) },
            { key: 'institution', label: 'Host Institution', value: value(c.institution) },
            { key: 'department', label: 'Department', value: value(c.department) },
            { key: 'position', label: 'Current Position', value: value(c.currentPosition) },
            { key: 'nationality', label: 'Nationality', value: value(c.nationality) },
            { key: 'gender', label: 'Gender', value: value(c.gender) },
            { key: 'status', label: 'Status', value: statusLabel }
        ];
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}
