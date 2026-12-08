import { LightningElement, api } from 'lwc';
import getDisseminationPlans from '@salesforce/apex/CollaborativeApplicationFormController.getDisseminationPlans';

// Labels and help text mirror MCGDisseminationPlans.jsx.
const FIELDS = [
    {
        key: 'intellectualProperty',
        label: 'a. Intellectual Property and Commercialization',
        help: 'What IP will your research generate?\nHow will you pursue Intellectual Property and Commercialization activities — such as filing patents, obtaining licenses, developing prototypes (if applicable), or engaging with industry partners?'
    },
    {
        key: 'policyEngagement',
        label: 'b. Policy and Practice Engagement',
        help: 'How will you engage in Policy and Practice Engagement activities — such as preparing policy briefs or white papers, making submissions to regulatory or standards bodies, and conducting consultations with policymakers, NGOs, or practitioners?'
    },
    {
        key: 'conferences',
        label: 'c. Conferences and Academic Presentations',
        help: 'Mention any national and international conferences where the work would likely be presented.'
    },
    {
        key: 'knowledgeToSociety',
        label: 'd. Dissemination of knowledge to society',
        help: 'Describe how the team plans to contribute to outreach and workshops for the public'
    }
];

/*
 * 11. Dissemination Plans - read-only staff view.
 */
export default class CollaborativeApplicationFormDissemination extends LightningElement {
    _recordId;
    data;
    isLoading = false;
    error;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        if (value && value !== this._recordId) {
            this._recordId = value;
            this.load();
        }
    }

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            this.data = await getDisseminationPlans({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Dissemination Plans.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    get fields() {
        return FIELDS.map((field) => ({
            key: field.key,
            label: field.label,
            help: field.help,
            value: this.data?.[field.key]
        }));
    }

    handleRetry() {
        this.load();
    }
}