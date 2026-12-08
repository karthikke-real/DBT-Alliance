import { LightningElement, api } from 'lwc';
import getCcgResearchProposal from '@salesforce/apex/CollaborativeApplicationFormController.getCcgResearchProposal';

// Titles, limits, help text and order mirror RESEARCH_FIELDS in CCG/researchProposalSchema.js.
const FIELDS = [
    {
        key: 'background',
        title: 'Background and Scientific Rationale',
        limit: 500,
        help: 'Concisely describe the research context, current knowledge, limitations of existing approaches and the gap the proposal addresses.'
    },
    { key: 'aims', title: 'Objectives and Testable Hypotheses / Research Questions', limit: 200 },
    {
        key: 'researchPlan',
        title: 'Research Plan addressing the following',
        limit: 3500,
        bullets: [
            'Conceptual framework',
            'Work leading up to the proposal',
            'Work packages (break down by Aims)',
            'Schematic overview of interactions, workflows, and dependencies',
            'Access to unique cohorts, datasets, samples, or platforms.'
        ],
        tall: true
    },
    {
        key: 'studyElements',
        title: 'Study elements, as applicable',
        limit: 250,
        bullets: [
            'Sample size justification and Power calculations',
            'Case definition',
            'Inclusion and exclusion criteria',
            'Model organisms –anticipated number per objective (if applicable)',
            'Cell lines/organoids etc. (if applicable)',
            'Human participant related study details (if applicable)',
            'Cohort study details (if applicable)'
        ]
    },
    {
        key: 'expectedOutcomes',
        letter: 'a',
        title: 'Describe the concrete scientific, collaborative, and strategic position expected by the end of the award.',
        limit: 250,
        groupHeading: 'Expected outcomes anticipated from the proposed work'
    },
    {
        key: 'fundingTransition',
        letter: 'b',
        title: 'Explain how the aforementioned achievements will enable a credible transition from catalytic seed support to sustained, competitive, large-scale collaborative funding.',
        limit: 200
    }
];

// Upload slots mirror ATTACHMENTS in CCGResearchProposal.jsx.
const ATTACHMENTS = [
    {
        key: 'schematic',
        dataKey: 'schematic',
        required: true,
        label: 'Provide a schematic overview illustrating the interactions, workflows, and dependencies among the components of the research.'
    },
    { key: 'proof', dataKey: 'proofOfConcept', required: false, label: 'Supporting information as proof of concept.' },
    {
        key: 'figures',
        dataKey: 'figures',
        required: false,
        label: 'Graphs and figures (clearly labelled and with simple legends, minimum font size Arial 9), tables (minimum font size Arial 9)'
    }
];

/*
 * CCG 2. Research Proposal - read-only staff view of CCGResearchProposal.jsx.
 */
export default class CollaborativeCcgResearchProposal extends LightningElement {
    @api heading = '2. Research Proposal';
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
            this.data = await getCcgResearchProposal({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load the Research Proposal.';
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
            groupHeading: field.groupHeading,
            hasGroupHeading: !!field.groupHeading,
            label: (field.letter ? field.letter + '. ' : '') + field.title,
            limitLabel: '(' + field.limit + ' words)',
            help: field.help,
            hasHelp: !!field.help,
            bullets: (field.bullets || []).map((text) => ({ key: text, text })),
            hasBullets: !!field.bullets,
            value: this.data?.[field.key],
            boxClass: 'ccr-box' + (field.tall ? ' ccr-box_tall' : '')
        }));
    }

    get attachments() {
        return ATTACHMENTS.map((attachment) => {
            const docs = (this.data?.[attachment.dataKey] || []).map((doc) => ({
                key: doc.recordId,
                name: doc.name,
                url: doc.url
            }));
            return {
                key: attachment.key,
                label: attachment.label,
                required: attachment.required,
                docs,
                hasDocs: docs.length > 0,
                multiple: docs.length > 1,
                emptyNote: attachment.required ? 'Required document not uploaded.' : 'No document uploaded.'
            };
        });
    }

    handleRetry() {
        this.load();
    }
}