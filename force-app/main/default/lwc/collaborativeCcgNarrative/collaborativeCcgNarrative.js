import { LightningElement, api } from 'lwc';
import getCollaborativeEngagement from '@salesforce/apex/CollaborativeApplicationFormController.getCollaborativeEngagement';
import getOutputDissemination from '@salesforce/apex/CollaborativeApplicationFormController.getOutputDissemination';

// Titles, limits and help text mirror COLLABORATIVE_FIELDS (collaborativeEngagementSchema.js).
const ENGAGEMENT_FIELDS = [
    {
        key: 'structure',
        title: 'How is the collaboration structured to deliver a coherent and integrated research programme that advances beyond the capabilities of individual laboratories?',
        limit: 250
    },
    {
        key: 'coordination',
        title: 'What are the mechanisms to ensure effective integration, coordination, and synergy among the PI and Co-Investigator(s), including decision-making processes and clearly defined responsibilities?',
        limit: 250
    },
    { key: 'expertise', title: 'What expertise do the co-investigator(s) contribute?', limit: 250 },
    {
        key: 'resources',
        title: 'How will resources, expertise, infrastructure, data etc. be shared and jointly leveraged to achieve the programme’s objectives?',
        limit: 200
    },
    {
        key: 'timeCommitment',
        title: 'What proportion of time will each investigator commit to the programme, and how does this level of engagement align with the proposed scope, milestones, and deliverables over the grant period?',
        limit: 200
    }
];

// Titles, limits and help text mirror OUTPUT_FIELDS (outputDisseminationSchema.js).
const OUTPUT_FIELDS = [
    {
        key: 'publications',
        title: 'Publications',
        limit: 200,
        help: 'Provide a realistic projection of the scholarly outputs expected from the research programme, including the likely type. Projections should align with the scope and ambition of this work while recognizing that specific outputs may evolve as the research progresses'
    },
    {
        key: 'conferences',
        title: 'Conferences and Academic Presentations',
        limit: 100,
        help: 'National and international conferences or research consortia where the work would likely be of interest.'
    },
    {
        key: 'policy',
        title: 'Policy and Practice Engagement',
        limit: 100,
        help: 'How will you engage in Policy and Practice Engagement activities relevant to the research supported, such as preparing policy briefs or white papers, contributing submissions to regulatory or standards bodies, and conducting consultations with policymakers, NGOs, or practitioners?'
    },
    {
        key: 'strategicImpact',
        title: 'Strategic Impact',
        limit: 200,
        help: 'Intellectual property, developing prototypes, Commercialization; engaging with industry partners; Data, tools, or resources made available to the broader community: How will you pursue these? (answer if relevant)'
    },
    {
        key: 'society',
        title: 'Dissemination of knowledge to society',
        limit: 100,
        help: 'Describe how the team plans to contribute to outreach and workshops for the public. Note that all such outputs must appropriately acknowledge the funding support and be reported in accordance with grant conditions.'
    }
];

/*
 * CCG rich-text sections that are plain Proposal__c fields: "Collaborative Engagement"
 * (CollaborativeEngagement.jsx) and "Proposed Output & Dissemination Plans"
 * (OutputDissemination.jsx). Read-only staff view.
 */
export default class CollaborativeCcgNarrative extends LightningElement {
    @api section = 'engagement'; // engagement | output
    @api heading;
    _recordId;
    _connected = false;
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
            if (this._connected) {
                this.load();
            }
        }
    }

    // Loads once every public property (section / showRiskMitigation) has been set.
    connectedCallback() {
        this._connected = true;
        if (this._recordId) {
            this.load();
        }
    }

    get isOutput() {
        return this.section === 'output';
    }

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            const loader = this.isOutput ? getOutputDissemination : getCollaborativeEngagement;
            this.data = await loader({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load this section.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    get fields() {
        const definitions = this.isOutput ? OUTPUT_FIELDS : ENGAGEMENT_FIELDS;
        return definitions.map((field) => ({
            key: field.key,
            label: field.title,
            limitLabel: '(' + field.limit + ' words)',
            help: field.help,
            hasHelp: !!field.help,
            value: this.data?.[field.key],
            boxClass: field.key === 'publications' ? 'ccn-box ccn-box_tall' : 'ccn-box'
        }));
    }

    handleRetry() {
        this.load();
    }
}