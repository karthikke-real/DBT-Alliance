import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';

import getBudgetData from '@salesforce/apex/CollabBudgetRevisionCtrl.getBudgetData';
import saveBudget from '@salesforce/apex/CollabBudgetRevisionCtrl.saveBudget';

const fmt = new Intl.NumberFormat('en-IN');
const sumApproved = (rows) => rows.reduce((sum, r) => sum + (Number(r.approvedAmount) || 0), 0);
// Mirrors CollabBudgetRevisionCtrl.distributeApprovedAmount exactly, so the live yearly
// preview matches what Save will actually persist: each year gets its proportional share of the
// Approved Amount (by its share of the total Requested), and the last year with a non-zero
// Requested amount absorbs the rounding remainder so the years always sum to the Approved Amount.
const distributeApprovedAmount = (approvedAmount, requestedYearValues) => {
    const result = [0, 0, 0, 0, 0];
    const approved = Number(approvedAmount) || 0;
    if (!approved) {
        return result;
    }
    const requested = [0, 1, 2, 3, 4].map((i) => Number((requestedYearValues || [])[i]) || 0);
    let requestedTotal = 0;
    let lastNonZeroIndex = -1;
    requested.forEach((v, i) => {
        requestedTotal += v;
        if (v !== 0) {
            lastNonZeroIndex = i;
        }
    });
    if (requestedTotal === 0 || lastNonZeroIndex === -1) {
        return result;
    }
    const ratio = approved / requestedTotal;
    let runningSum = 0;
    for (let i = 0; i < 5; i++) {
        if (i === lastNonZeroIndex) {
            result[i] = Number((approved - runningSum).toFixed(2));
        } else {
            const part = Number((requested[i] * ratio).toFixed(2));
            result[i] = part;
            runningSum += part;
        }
    }
    return result;
};
// Mirrors CollabBudgetRevisionCtrl.reductionPercentage: how much the Approved Amount was
// reduced below the Requested Amount, as a percent.
const reductionPercent = (requestedAmount, approvedAmount) => {
    const requested = Number(requestedAmount) || 0;
    if (requested === 0) {
        return 0;
    }
    const approved = approvedAmount === null || approvedAmount === undefined || approvedAmount === '' ? 0 : Number(approvedAmount);
    return (1 - approved / requested) * 100;
};

// Year-wise Budget Revision for Collaborative Applications (Pre-Award and Award tabs), laid out like
// proposalBudgetRevisionAction. The data comes from CollabBudgetRevisionCtrl (Ring Fenced = Host Institution Salary only,
// Transferable + Internship / Faculty Training). The number of year columns follows the scheme's duration.
// Opened inside a popup of the parent (no Quick Action).
export default class CollaborativeBudgetRevision extends LightningElement {

    @api recordId;

    sections = [];
    grandTotalCost = 0;
    totalApprovedAmount = 0;
    activeTab = 'Transferable';
    hasCoordinator = true;
    yearCount = 5;
    isLoading = true;
    isSaving = false;
    hasLoaded = false;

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
            this.yearCount = data.yearCount || 5;
            this.sections = (data.sections || []).map((s) => ({
                type: s.sectionType,
                totalRequested: s.totalRequested || 0,
                totalReason: s.totalReason || '',
                rows: (s.rows || []).map((r) => {
                    // default the approved amount to the requested amount until the GT member edits it
                    const approvedAmount = r.approvedAmount ?? r.requestedAmount;
                    // Expense_Detail__c not saved yet for this head: no yearApproved split exists -
                    // default it to match the (also-defaulted) Approved Amount, same ratio as yearRequested.
                    const yearApproved = (r.yearApproved && r.yearApproved.length === 5)
                        ? r.yearApproved
                        : distributeApprovedAmount(approvedAmount, r.yearRequested);
                    return {
                        ...r,
                        approvedAmount,
                        yearApproved,
                        reason: r.reason || ''
                    };
                })
            }));
            this.activeTab = this.sections[0]?.type || 'Transferable';
        } catch (error) {
            console.error('CollaborativeBudgetRevision loadData error:', error);
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    get displaySections() {
        return this.sections.map((s) => {
            const totalApproved = sumApproved(s.rows);
            const isActive = s.type === this.activeTab;
            // Column-wise Year 1-5 totals across every Budget Head in this section, for the
            // bottom Total row's own Req/App breakdown (mirrors each row's own yearRows).
            const sectionYearRequested = [0, 1, 2, 3, 4].map((i) =>
                s.rows.reduce((sum, r) => sum + (Number((r.yearRequested || [])[i]) || 0), 0));
            const sectionYearApproved = [0, 1, 2, 3, 4].map((i) =>
                s.rows.reduce((sum, r) => sum + (Number((r.yearApproved || [])[i]) || 0), 0));
            const totalYearRows = this.buildYearRows({ yearRequested: sectionYearRequested, yearApproved: sectionYearApproved });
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
                totalReductionPercentDisplay: reductionPercent(s.totalRequested, totalApproved).toFixed(2),
                badgeClass: totalApproved < s.totalRequested
                    ? 'bra-total-badge bra-total-badge_reduced'
                    : 'bra-total-badge bra-total-badge_ok',
                totalYearRows,
                totalYearRequestedSumDisplay: fmt.format(sectionYearRequested.reduce((sum, v) => sum + v, 0)),
                totalYearApprovedSumDisplay: fmt.format(sectionYearApproved.reduce((sum, v) => sum + v, 0)),
                rows: s.rows.map((r, index) => {
                    const yearRows = this.buildYearRows(r);
                    const totalYearRequested = (r.yearRequested || []).reduce((sum, v) => sum + (Number(v) || 0), 0);
                    const totalYearApproved = (r.yearApproved || []).reduce((sum, v) => sum + (Number(v) || 0), 0);
                    return {
                        ...r,
                        rowKey: `${s.type}|${r.budgetHead}`,
                        rowNumber: index + 1,
                        requestedDisplay: fmt.format(r.requestedAmount || 0),
                        reductionPercentDisplay: reductionPercent(r.requestedAmount, r.approvedAmount).toFixed(2),
                        yearRows,
                        totalYearRequestedDisplay: fmt.format(totalYearRequested),
                        totalYearApprovedDisplay: fmt.format(totalYearApproved)
                    };
                })
            };
        });
    }

    get yearIndexes() {
        return Array.from({ length: this.yearCount }, (value, i) => i);
    }

    get yearLabels() {
        return this.yearIndexes.map((i) => `Year ${i + 1}`);
    }

    // Read-only year-wise breakdown, shown as two extra rows per Budget Head (Requested / Approved).
    buildYearRows(row) {
        const yearRequested = row.yearRequested || [];
        const yearApproved = row.yearApproved || [];
        return this.yearIndexes.map((i) => ({
            year: `year${i + 1}`,
            requestedDisplay: fmt.format(yearRequested[i] || 0),
            approvedDisplay: fmt.format(yearApproved[i] || 0)
        }));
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

    get isSaveDisabled() {
        return this.isSaving;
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
                : {
                    ...s,
                    rows: s.rows.map((r) => {
                        if (r.budgetHead !== head) {
                            return r;
                        }
                        const updated = { ...r, ...changes };
                        // Approved Amount changed: live-recompute the Year 1-5 split the same way
                        // Save will persist it, so the preview always matches what gets saved.
                        if ('approvedAmount' in changes) {
                            updated.yearApproved = distributeApprovedAmount(updated.approvedAmount, r.yearRequested);
                        }
                        return updated;
                    })
                }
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
            console.error('CollaborativeBudgetRevision save error:', error);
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
}