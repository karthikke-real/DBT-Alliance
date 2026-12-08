import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import getProjectSummary from '@salesforce/apex/CollaborativeApplicationFormController.getProjectSummary';
import getResearchProposal from '@salesforce/apex/CollaborativeApplicationFormController.getResearchProposal';

/*
 * Section list mirrors the applicant portal's MCG workspace
 * (reactproject/src/pages/schemes/MCG/mcgSections.js). Only 'projectSummary'
 * is built so far; every other section renders the shared placeholder.
 */
const SIDEBAR_SECTIONS = [
    { key: 'projectSummary', label: 'Project Summary' },
    { key: 'researchProposal', label: 'Research Proposal' },
    { key: 'researchTeam', label: 'Research Team' },
    { key: 'investigatorProfiles', label: 'Investigator Profiles / CV' },
    { key: 'milestonesGantt', label: 'Milestones & Gantt' },
    { key: 'programmeIntegration', label: 'Programme Integration' },
    { key: 'humanParticipants', label: 'Human Participants' },
    { key: 'animalExperiments', label: 'Animal Experiments' },
    { key: 'budget', label: 'Budget and Justification' },
    { key: 'dataManagement', label: 'Data Management' },
    { key: 'disseminationPlans', label: 'Dissemination Plans' },
    { key: 'governanceOversight', label: 'Governance and Oversight' },
    { key: 'otherRoles', label: 'Other Roles' },
    { key: 'collaboration', label: 'Collaboration' },
    { key: 'reviewers', label: 'Reviewers' },
    { key: 'documentUploads', label: 'Document Uploads' },
    { key: 'declarations', label: 'Declarations' }
].map((section, index) => ({ ...section, number: index + 1 }));

const SCHEME_CODE_BY_RECORD_TYPE = {
    Multi_institutional_Collaborative_Grants_MCG: 'MCG',
    Catalytic_Collaborative_Grants_CCG: 'CCG',
    Career_Development_Grants_CDG: 'CDG'
};

const MAX_KEYWORDS = 6;

/* 2. Research Proposal - labels, limits and help text mirror MCGResearchProposal.jsx / researchProposalSchema.js. */
const RESEARCH_FIELDS_TOP = [
    {
        key: 'background', letter: 'a', title: 'Background', limit: 500, valueKey: 'background',
        help: 'Concisely describe the current global and national research landscape, key knowledge gaps, the limitations of existing approaches, and the competitive context of the proposal.'
    },
    {
        key: 'aims', letter: 'b', title: 'Aims', limit: 500, valueKey: 'aims',
        help: 'State the central hypothesis/ research question, the specific aims, and the scientific inter-dependencies among the aims.'
    },
    {
        key: 'researchPlan', letter: 'c', title: 'Research plan', limit: 500, valueKey: 'researchPlan',
        help: 'Idea: Conceptual framework, the key concepts, variables, and their interconnections guiding the research design.\n\nMethodology and approach:\nDetailed objectives and the corresponding research plans/work packages. Include any preliminary work leading up to the proposal.\nInform access to cohorts, datasets, samples or platforms, as applicable.'
    },
    {
        key: 'innovation', letter: 'd', title: 'Innovation', limit: 100, valueKey: 'innovation',
        help: '(Programmes may focus on translational impact or foundational advances and can have one component operating at Translational Readiness level, TRL 4 or above).\nMention the key innovative outcomes expected from the proposed grant, either as fundamental advances or as an outcome that will reach Translational Readiness Level 4 (TRL 4) or above.'
    }
];

const RESEARCH_FIELDS_BOTTOM = [
    {
        key: 'references', letter: 'f', title: 'References', limit: 1000, valueKey: 'references',
        help: 'Limit 30 or fewer key references. Please enter each reference as a separate paragraph. Provide full citation, including title of paper and all authors. "et al" should not be used unless there are more than six authors. Use Vancouver referencing style.'
    },
    {
        key: 'aiTools', letter: 'g', title: 'AI tools used', limit: 100, valueKey: 'aiToolsUsed',
        help: 'Indicate whether Artificial Intelligence tools were used in preparing this proposal. If yes, please describe the nature and extent of their use. (100 words)'
    }
];

const RESEARCH_ATTACHMENTS = [
    {
        key: 'schematic', dataKey: 'schematic', required: true,
        label: 'Provide a schematic overview illustrating the interactions, workflows, and dependencies among the components of the research.'
    },
    {
        key: 'proof', dataKey: 'proofOfConcept', required: false,
        label: 'Supporting information as proof of concept.'
    },
    {
        key: 'figures', dataKey: 'figures', required: false,
        label: 'Graphs and figures (clearly labelled and with simple legends, minimum font size Arial 9), tables (minimum font size Arial 9)'
    }
];

export default class CollaborativeApplicationForm extends LightningElement {
    _recordId;
    isLoading = false;
    error;
    data;
    researchData;
    researchError;
    isResearchLoading = false;
    activeSectionKey = 'projectSummary';

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        if (value && value !== this._recordId) {
            this._recordId = value;
            this.loadData();
        }
    }

    @wire(CurrentPageReference)
    wiredPageReference(pageReference) {
        const urlId = pageReference?.state?.c__recordId || pageReference?.state?.recordId;
        if (urlId && !this._recordId) {
            this._recordId = urlId;
            this.loadData();
        }
    }

    async loadData() {
        if (!this._recordId) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            this.data = await getProjectSummary({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load the application.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    // CDG applications have their own sections and numbering (collaborativeCdgApplicationForm).
    get isCdg() {
        return this.data?.recordTypeDeveloperName === 'Career_Development_Grants_CDG';
    }

    // CCG applications have their own sections and numbering (collaborativeCcgApplicationForm).
    get isCcg() {
        return this.data?.recordTypeDeveloperName === 'Catalytic_Collaborative_Grants_CCG';
    }

    /* ---------------- header ---------------- */

    get pageTitle() {
        const code = SCHEME_CODE_BY_RECORD_TYPE[this.data?.recordTypeDeveloperName];
        return code ? 'Full Application - ' + code : 'Full Application';
    }

    get proposalIdDisplay() {
        return this.data?.proposalIdDisplay;
    }

    /* ---------------- sidebar ---------------- */

    get sidebarItems() {
        return SIDEBAR_SECTIONS.map((section) => {
            const isActive = section.key === this.activeSectionKey;
            return {
                ...section,
                itemClass: 'caf-step' + (isActive ? ' caf-step_active' : ''),
                badgeClass: 'caf-step-badge' + (isActive ? ' caf-step-badge_active' : '')
            };
        });
    }

    handleSelectSection(event) {
        this.activeSectionKey = event.currentTarget.dataset.key;
        if (this.activeSectionKey === 'researchProposal') {
            this.loadResearchProposal();
        }
    }

    // Reloaded on every visit, since the applicant may still be editing while
    // staff have this form open.
    async loadResearchProposal() {
        if (!this._recordId) {
            return;
        }
        this.isResearchLoading = true;
        this.researchError = undefined;
        try {
            this.researchData = await getResearchProposal({ proposalId: this._recordId });
        } catch (e) {
            this.researchData = undefined;
            this.researchError = e?.body?.message || e?.message || 'Unable to load the Research Proposal.';
        } finally {
            this.isResearchLoading = false;
        }
    }

    get activeSection() {
        return SIDEBAR_SECTIONS.find((section) => section.key === this.activeSectionKey);
    }

    get isProjectSummaryActive() {
        return this.activeSectionKey === 'projectSummary';
    }

    get isResearchProposalActive() {
        return this.activeSectionKey === 'researchProposal';
    }

    get isResearchTeamActive() {
        return this.activeSectionKey === 'researchTeam';
    }

    get isInvestigatorProfilesActive() {
        return this.activeSectionKey === 'investigatorProfiles';
    }

    get isMilestonesActive() {
        return this.activeSectionKey === 'milestonesGantt';
    }

    get isProgrammeActive() {
        return this.activeSectionKey === 'programmeIntegration';
    }

    get isHumanActive() {
        return this.activeSectionKey === 'humanParticipants';
    }

    get isReviewersActive() {
        return this.activeSectionKey === 'reviewers';
    }

    get isDocumentsActive() {
        return this.activeSectionKey === 'documentUploads';
    }

    get isDeclarationsActive() {
        return this.activeSectionKey === 'declarations';
    }

    get isOtherRolesActive() {
        return this.activeSectionKey === 'otherRoles';
    }

    get isCollaborationActive() {
        return this.activeSectionKey === 'collaboration';
    }

    get isDataManagementActive() {
        return this.activeSectionKey === 'dataManagement';
    }

    get isDisseminationActive() {
        return this.activeSectionKey === 'disseminationPlans';
    }

    get isGovernanceActive() {
        return this.activeSectionKey === 'governanceOversight';
    }

    get isAnimalsActive() {
        return this.activeSectionKey === 'animalExperiments';
    }

    get isBudgetActive() {
        return this.activeSectionKey === 'budget';
    }

    /* ---------------- 1. project summary ---------------- */

    get projectTitle() {
        return this.data?.projectTitle;
    }

    get researchSummary() {
        return this.data?.researchSummary;
    }

    get nonSpecialistSummary() {
        return this.data?.nonSpecialistSummary;
    }

    get keywordChips() {
        return (this.data?.keywords || []).map((keyword, index) => ({
            key: index + '-' + keyword,
            label: keyword
        }));
    }

    get hasKeywords() {
        return this.keywordChips.length > 0;
    }

    get keywordCountLabel() {
        return this.keywordChips.length + ' / ' + MAX_KEYWORDS + ' keywords';
    }

    /* ---------------- 2. research proposal ---------------- */

    get hasResearchData() {
        return !!this.researchData;
    }

    toResearchField(field) {
        return {
            key: field.key,
            label: field.letter + '. ' + field.title,
            limitLabel: '(' + field.limit + ' words)',
            help: field.help,
            value: this.researchData?.[field.valueKey]
        };
    }

    get researchFieldsTop() {
        return RESEARCH_FIELDS_TOP.map((field) => this.toResearchField(field));
    }

    get researchFieldsBottom() {
        return RESEARCH_FIELDS_BOTTOM.map((field) => this.toResearchField(field));
    }

    get researchAttachments() {
        return RESEARCH_ATTACHMENTS.map((attachment) => {
            const docs = (this.researchData?.[attachment.dataKey] || []).map((doc) => ({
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
                emptyNote: attachment.required ? 'Required document not uploaded.' : 'No document uploaded.'
            };
        });
    }
}