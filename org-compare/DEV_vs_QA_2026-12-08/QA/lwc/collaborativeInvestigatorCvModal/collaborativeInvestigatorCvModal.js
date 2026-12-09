import { LightningElement, api } from 'lwc';
import { formatDate, roleLabel } from 'c/cafUtils';

/*
 * Read-only investigator CV popup - mirrors InvestigatorCV.jsx (labels, column
 * order, section letters) in view-only mode.
 */
export default class CollaborativeInvestigatorCvModal extends LightningElement {
    @api member;

    get heading() {
        return roleLabel(this.member) + ' — ' + (this.member?.name || '');
    }

    get tables() {
        const m = this.member || {};
        return [
            this.buildTable({
                key: 'work',
                label: 'a. Work experience (List the three most recent positions that demonstrate your suitability/eligibility for this scheme.)',
                columns: ['From', 'To', 'Position', 'Organisation', 'Reporting to', 'Currently working here'],
                rows: (m.work || []).map((row) => [
                    formatDate(row.fromDate),
                    row.currentlyWorking && !row.toDate ? 'Present' : formatDate(row.toDate),
                    row.position,
                    row.organisation,
                    row.reportingTo,
                    row.currentlyWorking ? 'Yes' : 'No'
                ]),
                recordIds: (m.work || []).map((row) => row.recordId)
            }),
            this.buildTable({
                key: 'publications',
                label: 'b. Publications (up to 5 most significant with an emphasis on impact and on work relevant to the proposal)',
                columns: ['Title of publication', 'Author names', 'Applicant role', 'Journal name', 'Number of citations', 'PMID / DOI / URL'],
                rows: (m.publications || []).map((row) => [
                    row.title,
                    row.authorNames,
                    row.applicantRole,
                    row.journalName,
                    row.citations,
                    row.pmidDoiUrl
                ]),
                recordIds: (m.publications || []).map((row) => row.recordId)
            }),
            this.buildTable({
                key: 'patents',
                label: 'c. Patents or patent applications that have resulted from your research',
                columns: ['Title', 'Patent Number', 'Inventors', 'Filing / Granted Date', 'Country and agency', 'Status (granted/filed/pending)'],
                rows: (m.patents || []).map((row) => [
                    row.title,
                    row.patentNumber,
                    row.inventors,
                    formatDate(row.filingDate),
                    row.agency,
                    row.status
                ]),
                recordIds: (m.patents || []).map((row) => row.recordId),
                noPatents: m.noPatents === true
            }),
            this.buildTable({
                key: 'grants',
                label: 'e. Grants and awards relevant to this proposal',
                help: 'List up to two sources of financial support (research grants, fellowships, commercial grant etc.), relevant to this proposal, with the most recent first. For active awards, indicate hours per week committed in your role description.',
                columns: ['Funding Source', 'Project Title', 'Start Date', 'End Date', 'Amount', 'Currency', 'Your role in the project'],
                rows: (m.grants || []).map((row) => [
                    row.source,
                    row.projectTitle,
                    formatDate(row.startDate),
                    formatDate(row.endDate),
                    row.amount,
                    row.currencyCode,
                    row.role
                ]),
                recordIds: (m.grants || []).map((row) => row.recordId)
            })
        ];
    }

    buildTable({ key, label, help, columns, rows, recordIds, noPatents = false }) {
        return {
            key,
            label,
            help,
            noPatents,
            showNoPatentsFlag: key === 'patents',
            showTable: !noPatents,
            hasRows: rows.length > 0,
            columns: columns.map((column) => ({ key: column, label: column })),
            colSpan: columns.length,
            rows: rows.map((cells, rowIndex) => ({
                key: recordIds[rowIndex] || key + '-' + rowIndex,
                cells: cells.map((value, cellIndex) => ({
                    key: key + '-' + rowIndex + '-' + cellIndex,
                    value: value === null || value === undefined ? '' : value
                }))
            }))
        };
    }

    get textFields() {
        const m = this.member || {};
        return [
            { key: 'orcid', label: 'f. ORCID ID', value: m.orcid },
            { key: 'scholar', label: 'g. Google scholar link', value: m.scholar },
            { key: 'salary', label: 'h. Source of personal salary support', value: m.salarySupport },
            { key: 'affiliations', label: 'i. Other affiliations in any other organization', value: m.otherAffiliations }
        ];
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    handleKeyDown(event) {
        if (event.key === 'Escape') {
            this.handleClose();
        }
    }
}