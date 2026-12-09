import { LightningElement, api } from 'lwc';
import getDeclarations from '@salesforce/apex/CollaborativeApplicationFormController.getDeclarations';

// Options and wording mirror InvestigatorDeclarations.jsx / declarationModel.js.
// "aliases" are older stored picklist spellings that still map to the same choice.
const INTERESTS = [
    { label: 'Research sponsorship agreements', aliases: ['Research sponsorship agreement'] },
    { label: 'Consultancies', aliases: [] },
    { label: 'Equity holdings', aliases: [] },
    { label: 'Directorships', aliases: [] },
    { label: 'Other organisational affiliations', aliases: ['Other affiliations'] },
    { label: 'None', aliases: [] }
];
const AGREEMENTS = [
    {
        label: 'Use of patented or IP-related technology, materials or inventions',
        aliases: ['Patented/IP technology, materials or inventions']
    },
    {
        label: 'Agreements with commercial/ academic/ other organisations',
        aliases: ['Agreements with commercial, academic or other organisations']
    }
];
const TERMS = [
    'I understand the programme’s remit and eligibility criteria; and meet all the specified requirements.',
    'To the best of my knowledge, the information provided in this application is accurate and complete and I agree to inform the India Alliance of any changes to this information during the period of the grant.',
    'If awarded, I will ensure all required regulatory approvals are obtained and renewed as necessary.',
    'All the information provided in the application is accurate and true to the best of my knowledge. I understand that providing incorrect or incomplete information could disqualify me from the competition.',
    'The proposal is free from plagiarism and self-plagiarism. Any use of generative AI tools has been limited to non-intellectual tasks. The proposal has been checked using a plagiarism-check software. I confirm that no plagiarism charges have been filed against me in the past five years. I agree to abide by the decision of India Alliance in case any plagiarism is detected.'
];

const normalize = (value) => String(value || '').toLowerCase().replace(/[^a-z0-9]/g, '');
const wordCount = (text) => (text || '').trim().split(/\s+/).filter(Boolean).length;

/*
 * 17. Declarations - read-only staff view of MCGDeclarations.jsx. Each investigator's
 * declaration is stored on their Applicant_Proposal_Association__c.
 */
export default class CollaborativeApplicationFormDeclarations extends LightningElement {
    @api heading = '17. Declarations';
    _recordId;
    members = [];
    isLoading = false;
    error;
    selectedAssociationId;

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
            this.members = await getDeclarations({ proposalId: this._recordId });
        } catch (e) {
            this.members = [];
            this.error = e?.body?.message || e?.message || 'Unable to load Declarations.';
        } finally {
            this.isLoading = false;
        }
    }

    // Complete = marked Complete with a completion time, as saved by the investigator.
    isComplete(member) {
        return member.status === 'Complete' && Boolean(member.completedAt);
    }

    get rows() {
        return this.members.map((member) => {
            const complete = this.isComplete(member);
            return {
                key: member.associationId,
                name: member.name || member.email,
                email: member.email,
                statusText: complete ? 'Declaration Complete' : 'Declaration Pending',
                statusClass: 'cad-pill ' + (complete ? 'cad-pill_ok' : 'cad-pill_pending')
            };
        });
    }

    get noMembers() {
        return this.members.length === 0;
    }

    /* ---------------- declaration popup ---------------- */

    get selected() {
        return this.members.find((member) => member.associationId === this.selectedAssociationId);
    }

    get showDeclaration() {
        return Boolean(this.selected);
    }

    get popupTitle() {
        return 'Declaration — ' + (this.selected?.name || this.selected?.email || '');
    }

    get popupSubtitle() {
        return this.selected?.piRole === 'lead' ? 'Team Lead PI' : 'Team PI';
    }

    choices(options, stored) {
        const values = (stored || []).map(normalize);
        return options.map((option) => {
            const accepted = [option.label, ...option.aliases].map(normalize);
            const checked = values.some((value) => accepted.includes(value));
            return {
                key: option.label,
                label: option.label,
                itemClass: 'cad-choice' + (checked ? ' cad-choice_on' : ''),
                boxClass: 'cad-box' + (checked ? ' cad-box_on' : ''),
                checked
            };
        });
    }

    get riskOptions() {
        const risk = normalize(this.selected?.risk);
        return [
            ['no', 'No risks have been identified'],
            ['yes', 'Yes, potential risks have been identified']
        ].map(([value, label]) => {
            const selected = risk === value;
            return {
                key: value,
                label,
                itemClass: 'cad-choice' + (selected ? ' cad-choice_rose' : ''),
                dotClass: 'cad-dot' + (selected ? ' cad-dot_on' : '')
            };
        });
    }

    get riskIsYes() {
        return normalize(this.selected?.risk) === 'yes';
    }

    get riskDetails() {
        return this.selected?.riskDetails || '';
    }

    get riskCount() {
        return wordCount(this.selected?.riskDetails) + '/50 words';
    }

    get interestChoices() {
        return this.choices(INTERESTS, this.selected?.interests);
    }

    get agreementChoices() {
        return this.choices(AGREEMENTS, this.selected?.agreements);
    }

    get termChoices() {
        return TERMS.map((text, index) => {
            const checked = this.selected?.terms?.[index] === true;
            return {
                key: String(index),
                text,
                boxClass: 'cad-box' + (checked ? ' cad-box_on' : ''),
                checked
            };
        });
    }

    handleView(event) {
        this.selectedAssociationId = event.currentTarget.dataset.id;
    }

    handleClose() {
        this.selectedAssociationId = undefined;
    }

    handleKeyDown(event) {
        if (event.key === 'Escape') {
            this.handleClose();
        }
    }

    handleRetry() {
        this.load();
    }
}