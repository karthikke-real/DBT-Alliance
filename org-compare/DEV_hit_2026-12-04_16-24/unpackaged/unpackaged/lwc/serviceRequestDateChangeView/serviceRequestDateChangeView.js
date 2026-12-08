import { LightningElement, api } from 'lwc';

export default class ServiceRequestDateChangeView extends LightningElement {
    @api requestName;
    @api proposalId;
    @api requestType;
    @api startDate;
    @api endDate;
    @api newStartDate;
    @api newEndDate;
    @api visitStatus;
    @api documents = [];

    get title() {
        const name = this.requestName || '';
        return name ? `View Details - ${name}` : 'View Details';
    }

    get proposalDisplay() {
        return this.proposalId || '—';
    }

    get typeDisplay() {
        return this.requestType || 'Work Outside Host Institution (WOHI) - Date Change';
    }

    get sponsorLetter() {
        return this.findLetter('sponsor');
    }

    get supervisorLetter() {
        return this.findLetter('supervisor');
    }

    findLetter(kind) {
        const list = Array.isArray(this.documents) ? this.documents : [];
        const match = list.find((d) => {
            const hay = [d.documentType, d.name, d.title].filter(Boolean).join(' ').toLowerCase();
            return hay.includes(kind);
        });
        const link = match?.documentLink || match?.url || '';
        return {
            meta: match?.uploadStatus || (link ? '' : 'No file'),
            hasUrl: !!link,
            url: link
        };
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}