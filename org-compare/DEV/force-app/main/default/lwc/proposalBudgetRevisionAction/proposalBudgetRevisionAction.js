import { LightningElement, wire, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CurrentPageReference } from 'lightning/navigation';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';

import getBudgetData from '@salesforce/apex/ProposalBudgetRevisionController.getBudgetData';
import saveBudget from '@salesforce/apex/ProposalBudgetRevisionController.saveBudget';

const fmt = new Intl.NumberFormat('en-IN');
const sumApproved = (rows) => rows.reduce((sum, r) => sum + (Number(r.approvedAmount) || 0), 0);

export default class ProposalBudgetRevisionAction extends LightningElement {

    @api recordId;
    // true when a parent (e.g. myEligibilityChecks' Award tab) wraps this in its own modal: the Quick Action
    // modal-widening hack below must then be skipped, and the parent is told via plain events.
    @api embedded = false;

    sections = [];
    grandTotalCost = 0;
    totalApprovedAmount = 0;
    activeTab = 'Transferable';
    hasCoordinator = true;
    isLoading = true;
    isSaving = false;
    hasLoaded = false;
    hasResizedModal = false;

    @wire(CurrentPageReference)
    getStateParameters(currentPageReference) {
        if (!this.recordId && currentPageReference) {
            this.recordId = currentPageReference.attributes?.recordId
                || currentPageReference.state?.recordId
                || currentPageReference.state?.c__recordId;
        }
        this.loadOnce();
    }

    connectedCallback() {
        this.loadOnce();
    }

    loadOnce() {
        if (this.recordId && !this.hasLoaded) {
            this.hasLoaded = true;
            this.loadData();
        }
    }

    async loadData() {
        this.isLoading = true;
        try {
            const data = await getBudgetData({ proposalId: this.recordId });
            this.hasCoordinator = data.hasCoordinator;
            this.grandTotalCost = data.grandTotalCost || 0;
            this.totalApprovedAmount = data.totalApprovedAmount || 0;
            this.sections = (data.sections || []).map((s) => ({
                type: s.sectionType,
                totalRequested: s.totalRequested || 0,
                totalReason: s.totalReason || '',
                rows: (s.rows || []).map((r) => ({
                    ...r,
                    // default the approved amount to the requested amount until the GT member edits it
                    approvedAmount: r.approvedAmount ?? r.requestedAmount,
                    reason: r.reason || ''
                }))
            }));
            this.activeTab = this.sections[0]?.type || 'Transferable';
        } catch (error) {
            console.error('ProposalBudgetRevisionAction loadData error:', error);
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    get displaySections() {
        return this.sections.map((s) => {
            const totalApproved = sumApproved(s.rows);
            const isActive = s.type === this.activeTab;
            return {
                type: s.type,
                isActive,
                tabClass: isActive ? 'bra-tab bra-tab_active' : 'bra-tab',
                // inactive panels stay rendered (hidden) so their inputs keep validating and keep their values
                panelClass: isActive ? '' : 'slds-hide',
                tabLabel: `${s.type} (${s.rows.length})`,
                totalReason: s.totalReason,
                totalRequestedDisplay: fmt.format(s.totalRequested),
                totalApprovedDisplay: fmt.format(totalApproved),
                badgeClass: totalApproved < s.totalRequested
                    ? 'bra-total-badge bra-total-badge_reduced'
                    : 'bra-total-badge bra-total-badge_ok',
                rows: s.rows.map((r, index) => ({
                    ...r,
                    rowNumber: index + 1,
                    requestedDisplay: fmt.format(r.requestedAmount || 0)
                }))
            };
        });
    }

    get grandTotalCostDisplay() {
        return fmt.format(this.grandTotalCost);
    }

    // Saved value of Proposal.Total_Approved_Amount__c (Apex sets it to Transferable + Ring Fenced on Save)
    get totalApprovedAmountDisplay() {
        return fmt.format(this.totalApprovedAmount);
    }

    get noCoordinator() {
        return !this.isLoading && !this.hasCoordinator;
    }

    get showTable() {
        return !this.isLoading && this.hasCoordinator;
    }

    handleTabClick(event) {
        this.activeTab = event.currentTarget.dataset.type;
    }

    updateRow(type, head, changes) {
        this.sections = this.sections.map((s) =>
            s.type !== type
                ? s
                : { ...s, rows: s.rows.map((r) => (r.budgetHead === head ? { ...r, ...changes } : r)) }
        );
    }

    handleApprovedChange(event) {
        const { type, head } = event.target.dataset;
        const value = event.detail.value;
        this.updateRow(type, head, { approvedAmount: value === '' ? null : Number(value) });
    }

    handleReasonChange(event) {
        const { type, head } = event.target.dataset;
        this.updateRow(type, head, { reason: event.detail.value });
    }

    handleTotalReasonChange(event) {
        const type = event.target.dataset.type;
        const value = event.detail.value;
        this.sections = this.sections.map((s) => (s.type === type ? { ...s, totalReason: value } : s));
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
        this.dispatchEvent(new CustomEvent('cancel'));
    }

    async handleSave() {
        // Only the open tab is rendered, so check every tab's data here, not just the visible inputs.
        const exceeding = this.sections.flatMap((s) =>
            s.rows
                .filter((r) => (Number(r.approvedAmount) || 0) > (Number(r.requestedAmount) || 0))
                .map((r) => ({ type: s.type, head: r.budgetHead }))
        );
        if (exceeding.length) {
            this.activeTab = exceeding[0].type;
            this.showToast(
                'Error',
                `Approved Amount cannot be greater than Amount Requested for: ${exceeding
                    .map((e) => `${e.head} (${e.type})`)
                    .join(', ')}`,
                'error'
            );
            return;
        }
        const allValid = [...this.template.querySelectorAll('lightning-input, lightning-textarea')]
            .reduce((valid, el) => el.reportValidity() && valid, true);
        if (!allValid) {
            return;
        }
        this.isSaving = true;
        try {
            await saveBudget({
                proposalId: this.recordId,
                sectionsJson: JSON.stringify(this.sections.map((s) => ({
                    sectionType: s.type,
                    totalRequested: s.totalRequested,
                    totalApproved: sumApproved(s.rows),
                    totalReason: s.totalReason,
                    rows: s.rows.map((r) => ({
                        expenseId: r.expenseId,
                        budgetHead: r.budgetHead,
                        requestedAmount: r.requestedAmount,
                        approvedAmount: r.approvedAmount,
                        reason: r.reason
                    }))
                })))
            });
            this.showToast('Success', 'Budget revision saved.', 'success');
            await notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            this.dispatchEvent(new CloseActionScreenEvent());
            this.dispatchEvent(new CustomEvent('savecomplete', { detail: { proposalId: this.recordId } }));
        } catch (error) {
            console.error('ProposalBudgetRevisionAction save error:', error);
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isSaving = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    getErrorMessage(error) {
        return error?.body?.message || error?.message || 'Unexpected error';
    }

    renderedCallback() {
        // Quick Action screens render inside a fixed-width .slds-modal__container
        // that lives outside this component's shadow DOM (in the parent page),
        // so we widen it directly via the global document the first time we render.
        if (this.hasResizedModal || this.embedded) {
            return;
        }
        const modal = document.querySelector('.slds-modal__container');
        if (modal) {
            modal.style.width = '98vw';
            modal.style.maxWidth = '98vw';
            this.hasResizedModal = true;
        }
    }
}