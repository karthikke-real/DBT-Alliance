import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getCommitteeEvaluations from '@salesforce/apex/CommitteeEvaluationMatrixController.getCommitteeEvaluations';
import saveCommitteeDecision from '@salesforce/apex/CommitteeEvaluationMatrixController.saveCommitteeDecision';
import getFeedbackSummary from '@salesforce/apex/CommitteeEvaluationMatrixController.getFeedbackSummary';
import getDecisionGateStatus from '@salesforce/apex/CommitteeEvaluationMatrixController.getDecisionGateStatus';

export default class CommitteeEvaluationMatrix extends LightningElement {
    _recordId;
    // true (set by the host when opened from Assign Chair/Co-Chair) restricts the Committee
    // Review tab's table to Chair/Co-chair members only. Default false shows every member.
    @api filterChairCoChairOnly = false;
    isLoading = false;
    isSavingDecision = false;
    showRejectionReason = false;
    feedbackSummary = '';
    rejectionReason = '';
    error;
    members = [];
    chairMembers = [];
    // Committee Review variant only (see getDecisionGateStatus) - Reject/Release buttons stay
    // disabled until both are true/'Submitted'.
    committeeReviewSubmitted = false;
    peerReviewerEligibilityStatus;

    // Public properties (record-id, filter-chair-co-chair-only) are assigned in markup order,
    // BEFORE connectedCallback runs - so recordId's setter firing loadData() immediately would
    // read filterChairCoChairOnly's default (false) whenever record-id is listed first in the
    // host's markup, loading the wrong (DCM) list even when opened for Chair/Co-Chair. Deferring
    // the initial load to connectedCallback guarantees every public property is already set.
    _connected = false;

    connectedCallback() {
        this._connected = true;
        this.activeTab = this.filterChairCoChairOnly ? 'chair' : 'committee';
        this.loadData();
    }

    // A native <textarea value={...}> binding doesn't reliably show the loaded summary, so
    // push it into each freshly rendered textarea once (data-synced guards later typing).
    renderedCallback() {
        this.template.querySelectorAll('textarea[data-feedback]').forEach((el) => {
            if (el.dataset.synced !== 'true') {
                el.value = this.feedbackSummary || '';
                el.dataset.synced = 'true';
            }
        });
    }

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (this._connected) {
            this.loadData();
        }
    }

    @wire(CurrentPageReference)
    wiredPageReference(pageReference) {
        const urlId = pageReference?.state?.c__recordId || pageReference?.state?.recordId;
        if (urlId && !this._recordId) {
            this._recordId = urlId;
            if (this._connected) {
                this.loadData();
            }
        }
    }

    async loadData() {
        if (!this._recordId) {
            return;
        }
        this.isLoading = true;
        this.error = undefined;
        try {
            const [members, chairMembers, gateStatus, savedSummary] = await Promise.all([
                getCommitteeEvaluations({
                    proposalId: this._recordId,
                    memberGroup: this.filterChairCoChairOnly ? 'Member' : 'All'
                }),
                this.filterChairCoChairOnly
                    ? getCommitteeEvaluations({ proposalId: this._recordId, memberGroup: 'Chair' })
                    : Promise.resolve([]),
                !this.filterChairCoChairOnly
                    ? getDecisionGateStatus({ proposalId: this._recordId })
                    : Promise.resolve(null),
                getFeedbackSummary({ proposalId: this._recordId, isChairStage: this.filterChairCoChairOnly })
            ]);
            this.feedbackSummary = savedSummary || '';
            this.members = members;
            this.chairMembers = chairMembers;
            if (gateStatus) {
                this.committeeReviewSubmitted = gateStatus.committeeReviewSubmitted;
                this.peerReviewerEligibilityStatus = gateStatus.peerReviewerEligibilityStatus;
            }
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Unable to load Committee Evaluation responses.';
            this.members = [];
            this.chairMembers = [];
        } finally {
            this.isLoading = false;
        }
    }

    handleFeedbackChange(event) {
        this.feedbackSummary = event.target.value;
    }

    handleRejectionReasonChange(event) {
        this.rejectionReason = event.target.value;
    }

    // First click on Reject just reveals the Reason for Rejection field - the rejection
    // only saves once handleConfirmRejection runs with a non-blank reason.
    handleRejectClick() {
        this.showRejectionReason = true;
    }

    handleCancelRejection() {
        this.showRejectionReason = false;
        this.rejectionReason = '';
    }

    handleConfirmRejection() {
        if (!this.rejectionReason || !this.rejectionReason.trim()) {
            this.showToast('Error', 'Reason for Rejection is required.', 'error');
            return;
        }
        this.saveDecision('Reject', 'Proposal rejected.');
    }

    get feedbackLabel() {
        return this.filterChairCoChairOnly ? 'Chair/Co-Chair Feedback Summary' : 'Committee Feedback Summary';
    }

    get proceedLabel() {
        return this.filterChairCoChairOnly ? 'Eligible for Interview' : 'Eligible for Chair/Co-Chair';
    }

    // Hover tooltips of the decision buttons: which fields the click updates (mirrors CommitteeEvaluationMatrixController.saveCommitteeDecision).
    get feedbackFieldName() {
        return this.filterChairCoChairOnly ? 'Chair_Co_Chair_Feedback_Summary__c' : 'Committee_Feedback_Summary__c';
    }

    get decisionFieldName() {
        return this.filterChairCoChairOnly ? 'GT_Chair_Co_Chair_Decision__c' : 'GT_Committee_Evaluation_Response__c';
    }

    get rejectTooltip() {
        return `Opens the Reason for Rejection box. On Confirm Rejection, updates: ${this.decisionFieldName} = 'Reject', `
            + `Proposal_Status__c = 'Rejected', Reason_for_Rejection__c = the reason entered, `
            + `${this.feedbackFieldName} = the feedback summary (if entered).`;
    }

    get confirmRejectionTooltip() {
        return `Updates: ${this.decisionFieldName} = 'Reject', Proposal_Status__c = 'Rejected', `
            + `Reason_for_Rejection__c = the reason entered (required), ${this.feedbackFieldName} = the feedback summary (if entered).`;
    }

    get proceedTooltip() {
        if (this.filterChairCoChairOnly) {
            return `Updates: GT_Chair_Co_Chair_Decision__c = 'Eligible for Interview', Chair_Co_Chair_Feedback_Summary__c = the feedback summary (if entered). `
                + `Saved only when every Chair/Co-chair member of the proposal's current stage has Submitted; otherwise nothing is saved. `
                + `Proposal_Status__c is not changed.`;
        }
        return `Updates: GT_Committee_Evaluation_Response__c = 'Eligible for Chair/Co-Chair', Recommended_for_Chair_Co_Chair_Stage__c = 'Yes', `
            + `Committee_Feedback_Summary__c = the feedback summary (required). Proposal_Status__c is not changed here; `
            + `use Move to Chair/Co-Chair on the list to move it.`;
    }

    get undecidedTooltip() {
        return `Updates: ${this.decisionFieldName} = 'Undecided', ${this.feedbackFieldName} = the feedback summary (if entered). `
            + `Proposal_Status__c is not changed.`;
    }

    handleProceed() {
        if (this.filterChairCoChairOnly) {
            this.saveDecision('Pre-Interview', 'Marked Eligible for Interview.');
            return;
        }
        if (!this.feedbackSummary || !this.feedbackSummary.trim()) {
            this.showToast('Error', 'Committee Feedback Summary is required.', 'error');
            return;
        }
        this.saveDecision('Proceed', 'Proposal moved to Chair/Co-Chair stage.');
    }

    // Chair/Co-Chair Review tab only - marks GT_Chair_Co_Chair_Decision__c = 'Undecided'
    // without changing Proposal_Status__c / Interview_Stage__c.
    handleUndecided() {
        this.saveDecision('Undecided', 'Marked Undecided.');
    }

    async saveDecision(decision, successMessage) {
        // Re-entrancy guard: disabled={isDecisionButtonsDisabled} only takes effect on the next
        // render, so a fast double-click can fire this twice before the button visually disables -
        // which duplicated the "hasn't submitted" info toast. Block a second call while one is in flight.
        if (!this._recordId || this.isSavingDecision) {
            return;
        }
        this.isSavingDecision = true;
        try {
            const blockedMessage = await saveCommitteeDecision({
                proposalId: this._recordId,
                decision,
                feedbackSummary: this.feedbackSummary,
                reasonForRejection: decision === 'Reject' ? this.rejectionReason : null,
                isChairStage: this.filterChairCoChairOnly
            });
            if (blockedMessage) {
                // Not saved: a Chair/Co-chair hasn't submitted (or has rejected) - informational only.
                this.showToast('Information', blockedMessage, 'info');
                return;
            }
            this.showToast('Success', successMessage, 'success');
            this.showRejectionReason = false;
            this.rejectionReason = '';
            this.dispatchEvent(new CustomEvent('close'));
        } catch (e) {
            this.showToast('Error', e?.body?.message || e?.message || 'Unable to save decision.', 'error');
        } finally {
            this.isSavingDecision = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    activeTab = 'reviewers';

    get isCommitteeTab() {
        return this.activeTab === 'committee';
    }

    get isChairReviewTab() {
        return this.activeTab === 'chair';
    }

    get isReviewersTab() {
        return this.activeTab === 'reviewers';
    }

    get activeMembers() {
        return this.isChairReviewTab ? this.chairMembers : this.members;
    }

    get bannerTitle() {
        if (this.isReviewersTab) {
            return 'Peer Evaluation Responses';
        }
        return this.filterChairCoChairOnly ? 'Chair/Co-Chair Evaluation Response' : 'Committee Evaluation Responses';
    }

    get bannerSubtitle() {
        if (this.isReviewersTab) {
            return 'Compare Peer Evaluation question answers across all submitted Full-stage reviewers.';
        }
        return this.isChairReviewTab
            ? 'Compare Committee Evaluation answers, grouped by section, across submitted Chair/Co-chair members.'
            : 'Compare Committee Evaluation answers, grouped by section, across submitted Committee members.';
    }

    get tabButtons() {
        const tabs = this.filterChairCoChairOnly
            ? [
                  { key: 'chair', label: 'Chair/Co-Chair Review' },
                  { key: 'committee', label: 'Committee Review' },
                  { key: 'reviewers', label: 'Reviewers Review' }
              ]
            : [
                  { key: 'committee', label: 'Committee Review' },
                  { key: 'reviewers', label: 'Reviewers Review' }
              ];
        return tabs.map((tab) => {
            const selected = this.activeTab === tab.key;
            return {
                ...tab,
                selected,
                className: 'cem-tab' + (selected ? ' cem-tab_active' : '')
            };
        });
    }

    handleTabClick(event) {
        this.activeTab = event.currentTarget.dataset.tab;
    }

    get showDecisionPanel() {
        return !this.isLoading && !this.error;
    }

    // Committee Review variant only - Reject/Release require BOTH Committee_Review_Submitted__c
    // and Peer_Reviewer_Eligibility_Status__c = 'Submitted' on the Proposal. Chair/Co-Chair
    // variant (filterChairCoChairOnly) is never gated by this.
    get isDecisionGateOk() {
        return this.filterChairCoChairOnly
            || (this.committeeReviewSubmitted === true && this.peerReviewerEligibilityStatus === 'Submitted');
    }

    get isDecisionButtonsDisabled() {
        return this.isSavingDecision || !this.isDecisionGateOk;
    }

    get showDecisionGateMessage() {
        return !this.isLoading && !this.error && !this.isDecisionGateOk;
    }

    get decisionGateMessage() {
        const missing = [];
        if (this.committeeReviewSubmitted !== true) {
            missing.push('Committee Review Submitted');
        }
        if (this.peerReviewerEligibilityStatus !== 'Submitted') {
            missing.push('Peer Reviewer Eligibility Status is Submitted');
        }
        return 'Reject, Eligible for Chair/Co-Chair and Undecided are disabled until ' + missing.join(' and ') + '.';
    }

    get hasData() {
        return !this.isLoading && !this.error && this.activeMembers && this.activeMembers.length > 0;
    }

    get showNoData() {
        return !this.isLoading && !this.error && (!this.activeMembers || this.activeMembers.length === 0);
    }

    get memberColumns() {
        return (this.activeMembers || []).map((member) => ({
            key: member.committeeId,
            label: member.memberName || 'Unnamed Member',
            status: member.status || '—'
        }));
    }

    get totalColumns() {
        return this.memberColumns.length + 1;
    }

    get memberCount() {
        return this.memberColumns.length;
    }

    // Sections (and, within each section, questions) are ordered by first appearance across
    // all members, the same "first-seen order" convention reviewerRatingMatrix.js and
    // peerEvaluationMatrix.js already use - just with an extra grouping level here, since
    // Committee_Member_Evaluation__c carries a real Section_Detail__c the Peer_Evaluation__c
    // object doesn't.
    get sections() {
        const sectionOrder = [];
        const questionsBySection = new Map();

        (this.activeMembers || []).forEach((member) => {
            (member.answers || []).forEach((qa) => {
                const sectionName = qa.section || 'General';
                if (!questionsBySection.has(sectionName)) {
                    questionsBySection.set(sectionName, []);
                    sectionOrder.push(sectionName);
                }
                const questions = questionsBySection.get(sectionName);
                if (!questions.some((q) => q === qa.question)) {
                    questions.push(qa.question);
                }
            });
        });

        const sections = sectionOrder.map((sectionName, sIndex) => ({
            key: 'section-' + sIndex,
            sectionName,
            rows: questionsBySection.get(sectionName).map((question, qIndex) => ({
                key: 'section-' + sIndex + '-q-' + qIndex,
                question,
                cells: (this.activeMembers || []).map((member) => {
                    const match = (member.answers || []).find(
                        (qa) => (qa.section || 'General') === sectionName && qa.question === question
                    );
                    return {
                        key: member.committeeId + '-' + sIndex + '-' + qIndex,
                        value: match?.answer || ''
                    };
                })
            }))
        }));

        const overallFields = [
            {
                key: 'interview',
                header: 'Would you recommend the candidate for the interview? *',
                hint: 'Yes / No / Maybe',
                field: 'shortlistedForInterview'
            },
            {
                key: 'score',
                header: 'Please give overall score (between 1 to 5) *',
                hint: '1 to 5',
                field: 'overallScore'
            },
            {
                key: 'feedback',
                header: 'Feedback to Applicants *',
                hint: 'Reviewers are requested to provide applicant-facing comments that address the strengths and weaknesses of the proposal, including grantsmanship and provide suggestions, if they wish, for improving the project. Reviewers may paraphrase comments from the above sections into this section. Please do not leave this section blank.',
                field: 'feedbackToApplicants'
            }
        ];
        const members = this.activeMembers || [];
        if (members.length > 0) {
            overallFields.forEach((item) => {
                sections.push({
                    key: 'section-' + item.key,
                    sectionName: item.header,
                    rows: [
                        {
                            key: 'overall-' + item.key,
                            question: item.hint,
                            cells: members.map((member) => ({
                                key: member.committeeId + '-overall-' + item.key,
                                value: member[item.field] != null ? String(member[item.field]) : ''
                            }))
                        }
                    ]
                });
            });
        }
        return sections;
    }
}