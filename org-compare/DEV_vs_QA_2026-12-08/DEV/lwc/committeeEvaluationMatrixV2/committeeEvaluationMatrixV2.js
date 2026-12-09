import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getCommitteeEvaluations from '@salesforce/apex/CommitteeEvaluationMatrixController.getCommitteeEvaluations';
import saveCommitteeDecision from '@salesforce/apex/CommitteeEvaluationMatrixControllerV2.saveCommitteeDecision';
import getFeedbackSummary from '@salesforce/apex/CommitteeEvaluationMatrixController.getFeedbackSummary';
import getDecisionGateStatus from '@salesforce/apex/CommitteeEvaluationMatrixControllerV2.getDecisionGateStatus';

export default class CommitteeEvaluationMatrixV2 extends LightningElement {
    _recordId;
    // true (set by the host when opened from Assign Chair/Co-Chair) restricts the Committee
    // Review tab's table to Chair/Co-chair members only. Default false shows every member.
    @api filterChairCoChairOnly = false;
    // true (set by the host on the Peer Review tab) shows three review tabs - Reviewer Review (with the
    // Peer Review decision panel), Committee Review and Chair/Co-Chair Review - and hides this
    // component's own Reject / Release decision panel.
    @api peerReviewMode = false;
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
    submittedCommitteeCount = 0;
    requiredCommitteeCount = 2;

    // Public properties (record-id, filter-chair-co-chair-only) are assigned in markup order,
    // BEFORE connectedCallback runs - so recordId's setter firing loadData() immediately would
    // read filterChairCoChairOnly's default (false) whenever record-id is listed first in the
    // host's markup, loading the wrong (DCM) list even when opened for Chair/Co-Chair. Deferring
    // the initial load to connectedCallback guarantees every public property is already set.
    _connected = false;

    connectedCallback() {
        this._connected = true;
        this.activeTab = this.peerReviewMode ? 'reviewers' : (this.filterChairCoChairOnly ? 'chair' : 'committee');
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
                    memberGroup: this.loadsChairSeparately ? 'Member' : 'All'
                }),
                this.loadsChairSeparately
                    ? getCommitteeEvaluations({ proposalId: this._recordId, memberGroup: 'Chair' })
                    : Promise.resolve([]),
                !this.loadsChairSeparately
                    ? getDecisionGateStatus({ proposalId: this._recordId })
                    : Promise.resolve(null),
                getFeedbackSummary({ proposalId: this._recordId, isChairStage: this.filterChairCoChairOnly })
            ]);
            this.feedbackSummary = savedSummary || '';
            this.members = members;
            this.chairMembers = chairMembers;
            if (gateStatus) {
                this.committeeReviewSubmitted = gateStatus.committeeReviewSubmitted;
                this.submittedCommitteeCount = gateStatus.submittedCount;
                this.requiredCommitteeCount = gateStatus.requiredCount;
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
        return this.filterChairCoChairOnly ? 'Eligible for Peer Review' : 'Eligible for Chair/Co-Chair';
    }

    handleProceed() {
        if (this.filterChairCoChairOnly) {
            this.saveDecision('Pre-Interview', 'Proposal marked Eligible for Peer Review. Use Move to Peer Review on the list to move it.');
            return;
        }
        if (!this.feedbackSummary || !this.feedbackSummary.trim()) {
            this.showToast('Error', 'Committee Feedback Summary is required.', 'error');
            return;
        }
        this.saveDecision('Proceed', 'Proposal marked Eligible for Chair/Co-Chair. Use Move to Chair/Co-Chair on the list to move it.');
    }

    async saveDecision(decision, successMessage) {
        if (!this._recordId) {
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

    // Chair/Co-chair evaluations are loaded as their own list (Chair/Co-Chair Review tab).
    get loadsChairSeparately() {
        return this.filterChairCoChairOnly || this.peerReviewMode;
    }

    // The embedded Peer Review decision panel (Reject / Proceed to Pre-Interview) is shown only
    // on the Peer Review tab's Reviewer Review tab.
    get hidePeerDecisionPanel() {
        return !this.peerReviewMode;
    }

    handlePeerClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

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
        return this.isReviewersTab ? 'Peer Evaluation Responses' : 'Committee Evaluation Responses';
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
        // 'Reviewers Review' tab removed from the Committee Review and Chair/Co-Chair screens
        // (reviewers have not reviewed at those stages yet) - it is only shown on the Peer Review tab.
        let tabs;
        if (this.peerReviewMode) {
            tabs = [
                { key: 'reviewers', label: 'Reviewer Review' },
                { key: 'committee', label: 'Committee Review' },
                { key: 'chair', label: 'Chair/Co-Chair Review' }
            ];
        } else if (this.filterChairCoChairOnly) {
            tabs = [
                { key: 'chair', label: 'Chair/Co-Chair Review' },
                { key: 'committee', label: 'Committee Review' }
            ];
        } else {
            tabs = [{ key: 'committee', label: 'Committee Review' }];
        }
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
        return !this.isLoading && !this.error && !this.peerReviewMode;
    }

    // Committee Review variant only - Reject/Release need at least 2 submitted committee member reviews
    // (counted live by CommitteeEvaluationMatrixControllerV2.getDecisionGateStatus; a Chair / Co-chair
    // counts only when assigned as DCM). Chair/Co-Chair variant (filterChairCoChairOnly) is never gated
    // by this.
    get isDecisionGateOk() {
        return this.filterChairCoChairOnly || this.committeeReviewSubmitted === true;
    }

    get isDecisionButtonsDisabled() {
        return this.isSavingDecision || !this.isDecisionGateOk;
    }

    get showDecisionGateMessage() {
        return !this.isLoading && !this.error && !this.isDecisionGateOk;
    }

    get decisionGateMessage() {
        return 'Reject and Eligible for Chair/Co-Chair are disabled until at least ' + this.requiredCommitteeCount
            + ' committee members have submitted their review (submitted so far: ' + this.submittedCommitteeCount + ').';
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