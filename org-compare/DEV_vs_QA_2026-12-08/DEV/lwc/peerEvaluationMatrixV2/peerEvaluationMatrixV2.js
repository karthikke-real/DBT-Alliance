import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getPeerEvaluations from '@salesforce/apex/PeerEvaluationMatrixController.getPeerEvaluations';
import saveCommitteeDecision from '@salesforce/apex/PeerEvaluationMatrixControllerV2.saveCommitteeDecision';
import saveReviewerFeedbackSummary from '@salesforce/apex/PeerEvaluationMatrixController.saveReviewerFeedbackSummary';
import getReviewerFeedbackSummary from '@salesforce/apex/PeerEvaluationMatrixController.getReviewerFeedbackSummary';
import getReviewerGateStatus from '@salesforce/apex/PeerEvaluationMatrixControllerV2.getReviewerGateStatus';

export default class PeerEvaluationMatrixV2 extends LightningElement {
    _recordId;
    isLoading = false;
    error;
    reviewers = [];
    isSavingDecision = false;
    showRejectionReason = false;
    rejectionReason = '';
    showFeedbackSummary = false;
    feedbackSummary = '';
    savedFeedbackSummary = '';
    // Process for Pre-Interview needs at least requiredReviewerCount submitted reviewer reviews.
    submittedReviewerCount = 0;
    requiredReviewerCount = 2;
    isSavingFeedbackOnly = false;
    @api hideDecisionPanel = false;
    @api hideBanner = false;
    // Peer Review tab: just a Reviewer Feedback Summary textbox + Save, no Reject/Process to
    // Committee (that decision belongs to the Peer Shortlisting stage's full decision panel).
    @api simpleFeedbackMode = false;

    get showBanner() {
        return !this.hideBanner;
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
        // Deferred to a microtask so sibling @api properties set in the same markup tag (e.g.
        // simple-feedback-mode) - whose setters may run after this one, since LWC assigns
        // public properties in markup declaration order - are already applied by the time
        // loadData reads them. Without this, loadData could run before simpleFeedbackMode is
        // set and silently skip prefilling the Reviewer Feedback Summary textbox.
        Promise.resolve().then(() => this.loadData());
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
            this.reviewers = await getPeerEvaluations({ proposalId: this._recordId });
            const gateStatus = await getReviewerGateStatus({ proposalId: this._recordId });
            this.submittedReviewerCount = gateStatus.submittedCount;
            this.requiredReviewerCount = gateStatus.requiredCount;
            this.savedFeedbackSummary = (await getReviewerFeedbackSummary({ proposalId: this._recordId })) || '';
            this.feedbackSummary = this.savedFeedbackSummary;
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Unable to load Peer Evaluation responses.';
            this.reviewers = [];
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !this.isLoading && !this.error && this.reviewers && this.reviewers.length > 0;
    }

    get showNoData() {
        return !this.isLoading && !this.error && (!this.reviewers || this.reviewers.length === 0);
    }

    // Reject/Process to Committee should always be available once the component has
    // finished loading without error - regardless of whether there's any submitted Peer
    // Evaluation data to show yet, so the Grants Team can still make a committee decision
    // even when no Full-stage reviewer has responded.
    get showDecisionPanel() {
        return !this.isLoading && !this.error && !this.hideDecisionPanel;
    }

    // Save button only in the plain feedback mode; with the decision panel the comment is saved
    // automatically by Reject / Process for Pre-Interview (same as the Committee Review screen).
    get showSaveButton() {
        return this.simpleFeedbackMode;
    }

    get isProcessDisabled() {
        return this.isSavingDecision || this.submittedReviewerCount < this.requiredReviewerCount;
    }

    get showReviewerGateMessage() {
        return this.submittedReviewerCount < this.requiredReviewerCount;
    }

    get reviewerGateMessage() {
        return 'Eligible for Interview is disabled until at least ' + this.requiredReviewerCount
            + ' reviewers have submitted their review (submitted so far: ' + this.submittedReviewerCount + ').';
    }

    get showSimpleFeedbackPanel() {
        // The Reviewer Feedback Summary box + Save is also shown above the decision panel, so the
        // Grants Team can write / save a comment before using Reject / Process for Pre-Interview.
        return !this.isLoading && !this.error && (this.simpleFeedbackMode || !this.hideDecisionPanel);
    }

    get reviewerColumns() {
        return (this.reviewers || []).map((reviewer) => ({
            key: reviewer.mappingId,
            label: reviewer.reviewerName || 'Unnamed Reviewer',
            reviewerType: reviewer.reviewerType || '—',
            status: reviewer.status || '—'
        }));
    }

    get reviewerColumnCount() {
        return this.reviewerColumns.length;
    }

    get totalColumns() {
        return this.reviewerColumnCount + 1;
    }

    // Rows are the distinct Questions, in first-seen order across all reviewers - the same
    // "column-per-reviewer, row-per-item" transposition reviewerRatingMatrix.js uses for
    // Scheme_Section__c, applied here to Peer_Evaluation__c's Question/Answer pairs instead.
    get questionRows() {
        const orderedQuestions = [];
        const sameItem = (a, b) => a.question === b.question && (a.description || '') === (b.description || '');
        (this.reviewers || []).forEach((reviewer) => {
            (reviewer.answers || []).forEach((qa) => {
                if (!orderedQuestions.some((q) => sameItem(q, qa))) {
                    orderedQuestions.push({ question: qa.question, description: qa.description });
                }
            });
        });

        // Sorted alphabetically by the question's own lettering (A., B., C., ...). A question
        // with no letter prefix - "Confidential Comments to Committee (Optional)" - has nothing
        // to sort by, so it's pushed to the end instead of landing arbitrarily among the rest.
        const letterOf = (q) => {
            const match = /^\s*([A-Za-z])[.)]/.exec(q.question || '');
            return match ? match[1].toUpperCase() : null;
        };
        const sortedQuestions = [...orderedQuestions].sort((a, b) => {
            const letterA = letterOf(a);
            const letterB = letterOf(b);
            if (letterA && letterB) {
                return letterA.localeCompare(letterB);
            }
            if (letterA && !letterB) {
                return -1;
            }
            if (!letterA && letterB) {
                return 1;
            }
            return 0;
        });

        return sortedQuestions.map((q, index) => ({
            key: 'q-' + index,
            question: q.question,
            showQuestion: index === 0 || sortedQuestions[index - 1].question !== q.question,
            description: q.description,
            cells: (this.reviewers || []).map((reviewer) => {
                const match = (reviewer.answers || []).find((qa) => sameItem(qa, q));
                return {
                    key: reviewer.mappingId + '-' + index,
                    value: match?.answer || ''
                };
            })
        }));
    }

    // First click on Reject just reveals the Reason for Rejection field - the actual
    // rejection only saves once handleConfirmRejection runs with a non-blank reason.
    handleReject() {
        this.showRejectionReason = true;
    }

    handleCancelRejection() {
        this.showRejectionReason = false;
        this.rejectionReason = '';
    }

    handleRejectionReasonChange(event) {
        this.rejectionReason = event.target.value;
    }

    handleConfirmRejection() {
        if (!this.rejectionReason || !this.rejectionReason.trim()) {
            this.showToast('Error', 'Reason for Rejection is required.', 'error');
            return;
        }
        this.saveDecision('Reject');
    }

    // Same reveal-then-confirm shape as Reject above - the first click just reveals the
    // Reviewer Feedback Summary field - the actual save only happens once
    // handleConfirmProcessToCommittee runs with a non-blank summary.
    handleProcessToCommittee() {
        // The summary box is already on screen above the buttons, so no extra reveal step.
        this.handleConfirmProcessToCommittee();
    }

    handleCancelProcessToCommittee() {
        this.showFeedbackSummary = false;
        this.feedbackSummary = this.savedFeedbackSummary;
    }

    handleFeedbackSummaryChange(event) {
        this.feedbackSummary = event.target.value;
    }

    handleConfirmProcessToCommittee() {
        if (!this.feedbackSummary || !this.feedbackSummary.trim()) {
            this.showToast('Error', 'Reviewer Feedback Summary is required.', 'error');
            return;
        }
        this.saveDecision('ProceedToPreInterview');
    }

    async saveDecision(decision) {
        if (!this._recordId) {
            return;
        }
        this.isSavingDecision = true;
        try {
            await saveCommitteeDecision({
                proposalId: this._recordId,
                decision,
                rejectionReason: decision === 'Reject' ? this.rejectionReason : null,
                reviewerFeedbackSummary: this.feedbackSummary
            });
            const message = decision === 'Reject' ? 'Proposal Rejected.' : 'Proposal marked Eligible for Interview. Use Move to Interview on the list to move it.';
            this.showToast('Success', message, 'success');
            this.showRejectionReason = false;
            this.rejectionReason = '';
            this.showFeedbackSummary = false;
            this.feedbackSummary = '';
            this.dispatchEvent(new CustomEvent('close'));
        } catch (e) {
            this.showToast('Error', e?.body?.message || e?.message || 'Unable to save decision.', 'error');
        } finally {
            this.isSavingDecision = false;
        }
    }

    async handleSaveFeedbackSummaryOnly() {
        if (!this._recordId) {
            return;
        }
        this.isSavingFeedbackOnly = true;
        try {
            await saveReviewerFeedbackSummary({
                proposalId: this._recordId,
                feedbackSummary: this.feedbackSummary
            });
            this.savedFeedbackSummary = this.feedbackSummary;
            this.showToast('Success', 'Reviewer Feedback Summary saved.', 'success');
        } catch (e) {
            this.showToast('Error', e?.body?.message || e?.message || 'Unable to save feedback summary.', 'error');
        } finally {
            this.isSavingFeedbackOnly = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}