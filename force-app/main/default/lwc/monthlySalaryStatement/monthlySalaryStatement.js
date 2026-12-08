import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';

import getExpenses from
    '@salesforce/apex/MonthlySalaryStatementController.getExpenses';

export default class MonthlySalaryStatement extends LightningElement {

    expenses = [];
    error;
    isLoading = true;

    // Filters are hidden initially
    isFilterVisible = false;

    // User-entered filter values
    createdFrom = '';
    createdTo = '';
    searchKey = '';

    // Only applied values are passed to Apex
    appliedCreatedFrom = null;
    appliedCreatedTo = null;

    wiredResult;

    @wire(getExpenses, {
        createdFrom: '$appliedCreatedFrom',
        createdTo: '$appliedCreatedTo'
    })
    wiredExpenses(result) {

        this.wiredResult = result;

        const { data, error } = result;

        if (data) {
            this.expenses = data;
            this.error = undefined;
            this.isLoading = false;

        } else if (error) {
            this.expenses = [];
            this.error = error;
            this.isLoading = false;
        }
    }

    // Show / Hide filters
    toggleFilters() {
        this.isFilterVisible = !this.isFilterVisible;
    }

    get filterButtonLabel() {
        return this.isFilterVisible
            ? 'Hide Filters'
            : 'Filters';
    }

    get hasActiveFilters() {
        return !!(
            this.appliedCreatedFrom ||
            this.appliedCreatedTo ||
            this.searchKey
        );
    }

    handleCreatedFrom(event) {
        this.createdFrom = event.target.value;
    }

    handleCreatedTo(event) {
        this.createdTo = event.target.value;
    }

    handleSearch(event) {
        this.searchKey = event.target.value;
    }

    // Apply date filters
    handleApplyFilters() {

        if (
            this.createdFrom &&
            this.createdTo &&
            this.createdFrom > this.createdTo
        ) {
            this.error = {
                body: {
                    message: 'Start Date cannot be greater than End Date.'
                }
            };
            return;
        }

        this.error = undefined;
        this.isLoading = true;

        this.appliedCreatedFrom = this.createdFrom || null;
        this.appliedCreatedTo = this.createdTo || null;

        this.isFilterVisible = false;
    }

    // Reset filters and show all records
    async handleReset() {

        this.createdFrom = '';
        this.createdTo = '';
        this.searchKey = '';

        this.appliedCreatedFrom = null;
        this.appliedCreatedTo = null;

        this.error = undefined;
        this.isLoading = true;
        this.isFilterVisible = false;

        await this.refreshReport();
    }

    async handleRefresh() {
        this.isLoading = true;
        await this.refreshReport();
    }

    async refreshReport() {
        try {
            await refreshApex(this.wiredResult);
        } catch (error) {
            this.error = error;
        } finally {
            this.isLoading = false;
        }
    }

    // Search filtering
    get filteredExpenses() {

        if (!this.searchKey) {
            return this.expenses;
        }

        const search = this.searchKey.toLowerCase();

        return this.expenses.filter(exp =>
            (exp.expenseName || '').toLowerCase().includes(search) ||
            (exp.proposalName || '').toLowerCase().includes(search) ||
            (exp.expenseMonth || '').toLowerCase().includes(search)
        );
    }

    createEmptyTotals() {
        return {
            employerContribution: 0,
            leaveEncashment: 0,
            ltc: 0,
            otherBenefits: 0,
            totalDeduction: 0
        };
    }

    addTotals(totals, exp) {

        totals.employerContribution +=
            Number(exp.employerContribution || 0);

        totals.leaveEncashment +=
            Number(exp.leaveEncashment || 0);

        totals.ltc += Number(exp.ltc || 0);

        totals.otherBenefits +=
            Number(exp.otherBenefits || 0);

        totals.totalDeduction +=
            Number(exp.totalDeduction || 0);
    }

    // Proposal -> Expense Month grouping
    get groupedProposals() {

        const proposalMap = new Map();

        this.filteredExpenses.forEach(exp => {

            const proposalKey = exp.proposalId || 'NO_PROPOSAL';

            if (!proposalMap.has(proposalKey)) {

                proposalMap.set(proposalKey, {
                    proposalId: proposalKey,
                    proposalName: exp.proposalName,
                    months: new Map(),
                    totals: this.createEmptyTotals()
                });
            }

            const proposal = proposalMap.get(proposalKey);

            const monthKey = exp.expenseMonth || 'Unknown';

            if (!proposal.months.has(monthKey)) {

                proposal.months.set(monthKey, {
                    monthName: monthKey,
                    monthNumber: exp.monthNumber,
                    records: [],
                    totals: this.createEmptyTotals()
                });
            }

            const month = proposal.months.get(monthKey);

            month.records.push(exp);

            this.addTotals(month.totals, exp);
            this.addTotals(proposal.totals, exp);
        });

        return Array.from(proposalMap.values()).map(proposal => {

            const months = Array.from(proposal.months.values());

            // Alphabetical order, matching CDF1 text grouping
            months.sort((a, b) =>
                a.monthName.localeCompare(b.monthName)
            );

            return {
                ...proposal,
                headerKey: proposal.proposalId + '-header',
                subtotalKey: proposal.proposalId + '-subtotal',

                months: months.map(month => ({
                    ...month,
                    headerKey:
                        proposal.proposalId + '-' +
                        month.monthName + '-header',

                    subtotalKey:
                        proposal.proposalId + '-' +
                        month.monthName + '-subtotal'
                }))
            };
        });
    }

    get grandTotals() {

        const totals = this.createEmptyTotals();

        this.filteredExpenses.forEach(exp => {
            this.addTotals(totals, exp);
        });

        return totals;
    }

    get recordCount() {
        return this.filteredExpenses.length;
    }

    get hasRecords() {
        return this.recordCount > 0;
    }

    get hasError() {
        return !!this.error;
    }

    get errorMessage() {
        return this.error?.body?.message ||
            'Unable to load the report. Please check your access and try refreshing.';
    }

    get isEmpty() {
        return !this.isLoading &&
            !this.hasRecords &&
            !this.hasError;
    }

    get formattedTotal() {
        return new Intl.NumberFormat('en-IN', {
            style: 'currency',
            currency: 'INR',
            maximumFractionDigits: 2
        }).format(this.grandTotals.totalDeduction);
    }

    // CSV Export - same seven columns
    handleExport() {

        const headers = [
            'Expense Name',
            'Expense Date',
            'Employer Contribution NPS PF',
            'Leave Encashment',
            'LTC',
            'Other Irregular Benefits',
            'Total Deduction'
        ];

        const rows = [headers];

        this.filteredExpenses.forEach(exp => {

            rows.push([
                exp.expenseName,
                exp.expenseDate || '',
                exp.employerContribution,
                exp.leaveEncashment,
                exp.ltc,
                exp.otherBenefits,
                exp.totalDeduction
            ]);
        });

        const csv = rows.map(row =>
            row.map(value =>
                '"' + String(value ?? '').replace(/"/g, '""') + '"'
            ).join(',')
        ).join('\r\n');

        const blob = new Blob(
            ['\uFEFF' + csv],
            { type: 'text/csv;charset=utf-8;' }
        );

        const url = URL.createObjectURL(blob);
        const link = document.createElement('a');

        link.href = url;
        link.download = 'Monthly_Salary_Statement.csv';

        document.body.appendChild(link);
        link.click();
        document.body.removeChild(link);

        URL.revokeObjectURL(url);
    }
}