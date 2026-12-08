import { LightningElement, api } from 'lwc';
import getMilestones from '@salesforce/apex/CollaborativeApplicationFormController.getMilestones';
import getRiskMitigation from '@salesforce/apex/CollaborativeApplicationFormController.getRiskMitigation';
import { formatDate } from 'c/cafUtils';

const MAX_MILESTONES = 10;

const hasText = (html) =>
    String(html ?? '')
        .replace(/<[^>]*>/g, ' ')
        .replace(/&nbsp;/g, ' ')
        .trim().length > 0;

/*
 * 5. Milestones & Gantt - read-only staff view of MilestonesGantt.jsx. The table
 * lists the saved Project_Milestone__c rows; the existing c-project-milestone-gantt
 * component draws the chart from the same rows.
 */
export default class CollaborativeApplicationFormMilestones extends LightningElement {
    @api heading = 'Milestones & Gantt';
    // CCG adds "c. Risk Mitigation and Alternative Strategies" below the Gantt chart.
    @api showRiskMitigation = false;
    _recordId;
    _connected = false;
    milestones = [];
    riskMitigation;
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

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            this.milestones = await getMilestones({ proposalId: this._recordId });
            this.riskMitigation = this.showRiskMitigation
                ? await getRiskMitigation({ proposalId: this._recordId })
                : undefined;
        } catch (e) {
            this.milestones = [];
            this.error = e?.body?.message || e?.message || 'Unable to load the milestones.';
        } finally {
            this.isLoading = false;
        }
    }

    get rows() {
        return this.milestones.map((milestone, index) => ({
            key: milestone.recordId || String(index),
            milestone: milestone.milestone,
            deliverable: milestone.deliverable,
            startDate: formatDate(milestone.startDate),
            endDate: formatDate(milestone.endDate),
            location: milestone.location
        }));
    }

    get hasRows() {
        return this.milestones.length > 0;
    }

    get noRows() {
        return this.milestones.length === 0;
    }

    // The applicant portal always charts five years (a MCG grant's length).
    get ganttYears() {
        return 5;
    }

    get limitReached() {
        return this.milestones.length >= MAX_MILESTONES;
    }

    // Same rule as completeMilestones() in the applicant portal: a milestone is
    // charted once it has a name plus either a deliverable or both dates.
    get ganttMilestones() {
        return this.milestones
            .filter(
                (milestone) =>
                    hasText(milestone.milestone) &&
                    (hasText(milestone.deliverable) || (milestone.startDate && milestone.endDate))
            )
            .map((milestone) => ({
                milestone: milestone.milestone,
                startDate: milestone.startDate,
                endDate: milestone.endDate
            }));
    }

    handleRetry() {
        this.load();
    }
}