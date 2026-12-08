import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getCommitteeEvaluations from '@salesforce/apex/RMCommitteeEvaluationMatrixController.getCommitteeEvaluations';
import saveCommitteeDecision from '@salesforce/apex/RMCommitteeEvaluationMatrixController.saveCommitteeDecision';

export default class RmCommitteeEvaluationMatrix extends LightningElement {
    _recordId;
    // Proposal_Status__c the host opened this from (Committee Review or Chair/Co-Chair). Chair/Co-Chair
    // adds a Chair/Co-Chair Review tab and restricts the other tab to non-Chair members.
    @api currentStatus;
    isLoading = false;
    isSavingDecision = false;
    showRejectionReason = false;
    feedbackSummary = '';
    rejectionReason = '';
    error;
    members = [];
    chairMembers = [];

    // Public properties (record-id, filter-chair-co-chair-only) are assigned in markup order,
    // BEFORE connectedCallback runs - so recordId's setter firing loadData() immediately would
    // read filterChairCoChairOnly's default (false) whenever record-id is listed first in the
    // host's markup, loading the wrong (DCM) list even when opened for Chair/Co-Chair. Deferring
    // the initial load to connectedCallback guarantees every public property is already set.
    _connected = false;

    connectedCallback() {
        this._connected = true;
        this.activeTab = this.isChairStage ? 'chair' : 'committee';
        this.loadData();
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
            const [members, chairMembers] = await Promise.all([
                getCommitteeEvaluations({
                    proposalId: this._recordId,
                    memberGroup: 'Member'
                }),
                this.isChairStage
                    ? getCommitteeEvaluations({ proposalId: this._recordId, memberGroup: 'Chair' })
                    : Promise.resolve([])
            ]);
            this.members = members;
            this.chairMembers = chairMembers;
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

    get isChairStage() {
        return this.currentStatus === 'Chair/Co-Chair';
    }

    get proceedLabel() {
        return this.isChairStage ? 'Proceed to Committee Shortlisting' : 'Proceed to Chair/Co-Chair';
    }

    get feedbackLabel() {
        return this.isChairStage ? 'Chair/Co-Chair Feedback Summary (optional)' : 'Committee Feedback Summary';
    }

    handleProceed() {
        if (!this.isChairStage && (!this.feedbackSummary || !this.feedbackSummary.trim())) {
            this.showToast('Error', 'Committee Feedback Summary is required.', 'error');
            return;
        }
        this.saveDecision(
            'Proceed',
            this.isChairStage
                ? 'Proposal moved to Committee Shortlisting.'
                : 'Proposal moved to Chair/Co-Chair stage.'
        );
    }

    // Committee Review only (Chair/Co-Chair already has "Proceed to Committee Shortlisting"): moves the
    // proposal straight to Committee Shortlisting without the Chair/Co-Chair stage.
    get showShortlistButton() {
        return !this.isChairStage;
    }

    handleMoveToShortlisting() {
        if (!this.feedbackSummary || !this.feedbackSummary.trim()) {
            this.showToast('Error', 'Committee Feedback Summary is required.', 'error');
            return;
        }
        this.saveDecision('Shortlist', 'Proposal moved to Committee Shortlisting.');
    }

    async saveDecision(decision, successMessage) {
        if (!this._recordId) {
            return;
        }
        this.isSavingDecision = true;
        try {
            await saveCommitteeDecision({
                proposalId: this._recordId,
                currentStatus: this.currentStatus,
                decision,
                feedbackSummary: this.feedbackSummary,
                reasonForRejection: decision === 'Reject' ? this.rejectionReason : null
            });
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

    activeTab = 'committee';

    get isCommitteeTab() {
        return this.activeTab === 'committee';
    }

    get isChairReviewTab() {
        return this.activeTab === 'chair';
    }

    get activeMembers() {
        return this.isChairReviewTab ? this.chairMembers : this.members;
    }

    get bannerTitle() {
        return 'Committee Evaluation Responses';
    }

    get bannerSubtitle() {
        return this.isChairReviewTab
            ? 'Compare Committee Evaluation answers, grouped by section, across submitted Chair/Co-chair members.'
            : 'Compare Committee Evaluation answers, grouped by section, across submitted Committee members.';
    }

    get tabButtons() {
        const tabs = this.isChairStage
            ? [
                  { key: 'chair', label: 'Chair/Co-Chair Review' },
                  { key: 'committee', label: 'Committee Review' }
              ]
            : [{ key: 'committee', label: 'Committee Review' }];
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