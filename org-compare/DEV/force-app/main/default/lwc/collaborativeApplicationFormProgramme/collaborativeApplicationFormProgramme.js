import { LightningElement, api } from 'lwc';
import getProgrammeIntegration from '@salesforce/apex/CollaborativeApplicationFormController.getProgrammeIntegration';

// Labels, letters, limits and help text mirror programIntegrationSchema.js in the applicant portal.
const FIELDS_BEFORE_TABLE = [
    {
        key: 'collaboration', letter: 'a', label: 'Collaboration', limit: 400,
        help: 'Plans to coordinate data, resources and knowledge exchange within the team as well as the mechanisms to ensure synergy and collaboration across teams.'
    },
    {
        key: 'institutionalSupport', letter: 'b', label: 'Institutional support across participating Institutions', limit: 200,
        help: 'Brief overview of the core facilities, infrastructure and the shared resources that the investigators are going to avail (list them under each PI and their corresponding institutes).'
    },
    {
        key: 'teamManagement', letter: 'c', label: 'Team structure and management', limit: 400,
        help: 'Outline; Justification for team assembly; Coordination structure; Decision-making mechanisms (e.g., Change in Research Strategy/Go-No Go decision etc.)'
    }
];

const FIELDS_AFTER_TABLE = [
    {
        key: 'leadExperience', letter: 'e', limit: 200,
        label: 'Describe the Team Lead PI’s prior experience in leading consortia or large collaborative grants, providing evidence of coordination, interdisciplinary engagement, and successful delivery of outcomes.'
    },
    {
        key: 'riskMitigation', letter: 'f', label: 'Risk assessment and mitigation', limit: 200,
        help: 'Identify key scientific and operational risks (like relocation/change in investigators/others) within the project workflow. Provide contingency plans and alternative strategies to mitigate these risks.'
    }
];

/*
 * 6. Programme Integration - read-only staff view of MCGProgramIntegration.jsx.
 */
export default class CollaborativeApplicationFormProgramme extends LightningElement {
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
            this.data = await getProgrammeIntegration({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Programme Integration.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    toField(field) {
        return {
            key: field.key,
            heading: field.letter + '. ' + field.label,
            limitLabel: '(' + field.limit + ' words)',
            help: field.help,
            value: this.data?.[field.key]
        };
    }

    get fieldsBeforeTable() {
        return FIELDS_BEFORE_TABLE.map((field) => this.toField(field));
    }

    get fieldsAfterTable() {
        return FIELDS_AFTER_TABLE.map((field) => this.toField(field));
    }

    get investigators() {
        return (this.data?.investigators || []).map((investigator) => ({
            key: investigator.associationId,
            typeLabel: investigator.typeLabel,
            name: investigator.name,
            role: investigator.role,
            objectives: investigator.objectives,
            hours: investigator.hours === null || investigator.hours === undefined ? '' : String(investigator.hours)
        }));
    }

    get noInvestigators() {
        return (this.data?.investigators || []).length === 0;
    }

    handleRetry() {
        this.load();
    }
}