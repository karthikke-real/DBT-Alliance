import { LightningElement, api } from 'lwc';
import getProjectSummary from '@salesforce/apex/CollaborativeApplicationFormController.getProjectSummary';

/*
 * Section list mirrors the applicant portal's CCG workspace
 * (reactproject/src/pages/schemes/CCG/ccgSections.js and CCGApplication.jsx).
 */
const SIDEBAR_SECTIONS = [
    { key: 'projectSummary', label: 'Project Summary' },
    { key: 'researchProposal', label: 'Research Proposal' },
    { key: 'researchTeam', label: 'Research Team' },
    { key: 'investigatorProfiles', label: 'Investigator Profiles / CV' },
    { key: 'collaborativeEngagement', label: 'Collaborative Engagement' },
    { key: 'milestonesGantt', label: 'Milestones & Gantt' },
    { key: 'outputDissemination', label: 'Proposed Output & Dissemination Plans' },
    { key: 'dataManagement', label: 'Data Management and Sharing' },
    { key: 'humanParticipants', label: 'Human Participants' },
    { key: 'animalExperiments', label: 'Animal Experiments' },
    { key: 'budget', label: 'Budget and Justification' },
    { key: 'otherRoles', label: 'Other Roles' },
    { key: 'collaboration', label: 'Collaboration' },
    { key: 'reviewers', label: 'Reviewers' },
    { key: 'attachments', label: 'Attachments' },
    { key: 'declarations', label: 'Declarations' }
].map((section, index) => ({ ...section, number: index + 1 }));

const MAX_KEYWORDS = 5;

/*
 * Read-only staff view of a Catalytic Collaborative Grants (CCG) application, opened from
 * the Collaborative Applications dashboard (via c-collaborative-application-form, which
 * routes CCG proposals here). Each section is its own child component; sections shared
 * with MCG are reused with CCG numbering and rules.
 */
export default class CollaborativeCcgApplicationForm extends LightningElement {
    _recordId;
    isLoading = false;
    error;
    data;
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
    }

    isActive(key) {
        return this.activeSectionKey === key;
    }

    get isProjectSummaryActive() {
        return this.isActive('projectSummary');
    }
    get isResearchProposalActive() {
        return this.isActive('researchProposal');
    }
    get isResearchTeamActive() {
        return this.isActive('researchTeam');
    }
    get isInvestigatorProfilesActive() {
        return this.isActive('investigatorProfiles');
    }
    get isEngagementActive() {
        return this.isActive('collaborativeEngagement');
    }
    get isMilestonesActive() {
        return this.isActive('milestonesGantt');
    }
    get isOutputActive() {
        return this.isActive('outputDissemination');
    }
    get isDataManagementActive() {
        return this.isActive('dataManagement');
    }
    get isHumanActive() {
        return this.isActive('humanParticipants');
    }
    get isAnimalsActive() {
        return this.isActive('animalExperiments');
    }
    get isBudgetActive() {
        return this.isActive('budget');
    }
    get isOtherRolesActive() {
        return this.isActive('otherRoles');
    }
    get isCollaborationActive() {
        return this.isActive('collaboration');
    }
    get isReviewersActive() {
        return this.isActive('reviewers');
    }
    get isAttachmentsActive() {
        return this.isActive('attachments');
    }
    get isDeclarationsActive() {
        return this.isActive('declarations');
    }

    /* ---------------- 1. project summary ---------------- */

    get schemeItemName() {
        return this.data?.schemeItemName || 'Catalytic Collaborative Grants [CCG]';
    }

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
}