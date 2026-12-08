import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getDetails from '@salesforce/apex/CollabPreInterviewDetailsCtrl.getDetails';
import moveToPostInterview from '@salesforce/apex/InterviewDocumentsV2Controller.moveToPostInterview';

// Column definitions per table: [label, row field, kind]. Every table ends with the read-only
// "Added at Pre-Interview" checkbox (addedInPreInterview). The first column of every row links to the record
// (objectApiName), opened in a new browser tab.
const TABLES = [
    {
        key: 'publications', title: 'Publications', icon: 'utility:knowledge_base', source: 'publications', objectApiName: 'Publications__c',
        columns: [
            ['Title of publication', 'title'], ['Author names', 'authorNames'], ['Applicant role', 'applicantRole'],
            ['Journal name', 'journalName'], ['Number of citations', 'numberOfCitations', 'number'], ['PMID / DOI / URL', 'pmidDoiUrl']
        ]
    },
    {
        key: 'patents', title: 'Patents', icon: 'utility:light_bulb', source: 'patents', objectApiName: 'Patents__c',
        columns: [
            ['Title', 'title'], ['Patent Number', 'patentNumber'], ['Inventors', 'inventors'], ['Filing / Granted Date', 'filingGrantedDate', 'date'],
            ['Country and agency', 'grantingAgencyCountry'], ['Status', 'status']
        ]
    },
    {
        key: 'previousGrants', title: 'Previous Grants', icon: 'utility:record', source: 'previousDbtGrants', objectApiName: 'Other_Grants__c',
        columns: [
            ['ID', 'name'], ['Reference Number', 'previousReferenceNumber'], ['Scheme', 'previousScheme'],
            ['Project Title', 'previousProjectTitle'], ['Decision', 'previousDecision'],
            ['Key Differences From Previous Application', 'keyDifferences']
        ]
    },
    {
        key: 'otherGrants', title: 'Other Ongoing Grants', icon: 'utility:file', source: 'otherGrants', objectApiName: 'Other_Grants__c',
        columns: [
            ['ID', 'name'], ['Funding Agency & Scheme', 'fundingAgencyAndScheme'], ['Project Title', 'ongoingProjectTitle'],
            ['Abstract', 'ongoingAbstract'], ['Overlap With Current Application', 'overlap'],
            ['Type of Funding', 'typeOfFunding'], ['Your Role', 'roleOnApplication'],
            ['Expected Date of Decision', 'expectedDecisionDate', 'date']
        ]
    },
    {
        key: 'existingGrants', title: 'Existing Grants', icon: 'utility:moneybag', source: 'existingGrants', objectApiName: 'Existing_Grants__c',
        columns: [
            ['Funding Source', 'fundingSource'], ['Project Title', 'title'], ['Start Date', 'startDate', 'date'], ['End Date', 'endDate', 'date'],
            ['Amount', 'amount', 'number'], ['Currency', 'currencyName'], ['Your role in the project', 'roleInProject']
        ]
    }
];

const numberFormat = new Intl.NumberFormat('en-IN');
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function formatDate(value) {
    const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(value || '');
    return match ? `${match[3]} ${MONTHS[Number(match[2]) - 1]} ${match[1]}` : '';
}

function formatCell(record, field, kind) {
    const value = record[field];
    if (value === null || value === undefined || value === '') {
        return '';
    }
    if (kind === 'date') {
        return formatDate(value);
    }
    if (kind === 'number') {
        return numberFormat.format(value);
    }
    return String(value);
}

// Read-only view of the Publications, Patents, Previous Grants, Other Ongoing Grants and Existing Grants of every
// applicant, one tab per applicant. A table with no records is not shown. The Close button fires 'close' for the
// parent to hide the modal.
export default class CollaborativePreInterviewDocs extends NavigationMixin(LightningElement) {
    _recordId;
    applicants = [];
    isLoading = true;
    isMoving = false;
    error;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value) {
            this.load(value);
        }
    }

    get hasApplicants() {
        return this.applicants.length > 0;
    }

    async load(proposalId) {
        this.isLoading = true;
        this.error = undefined;
        try {
            const result = await getDetails({ proposalId });
            const applicants = (result || []).map((applicant) => this.buildApplicant(applicant));
            await this.addRecordLinks(applicants);
            this.applicants = applicants;
        } catch (error) {
            this.applicants = [];
            this.error = (error && error.body && error.body.message) || (error && error.message) || 'Unable to load the details.';
        } finally {
            this.isLoading = false;
        }
    }

    // The first cell of every row becomes a link to the record. The URLs are generated up front (not on click) so the
    // browser opens them in a new tab as a normal link.
    async addRecordLinks(applicants) {
        const jobs = [];
        applicants.forEach((applicant) => applicant.tables.forEach((table) => table.rows.forEach((row) => {
            if (!row.recordId) {
                return;
            }
            jobs.push(this[NavigationMixin.GenerateUrl]({
                type: 'standard__recordPage',
                attributes: { recordId: row.recordId, objectApiName: table.objectApiName, actionName: 'view' }
            }).then((url) => {
                row.url = url;
                row.cells[0].isLink = true;
                row.cells[0].value = row.cells[0].value || 'Open record';
            }).catch(() => {}));
        })));
        await Promise.all(jobs);
    }

    buildApplicant(applicant) {
        return {
            key: applicant.apaId,
            tabLabel: applicant.contactName || 'Applicant',
            hasTables: TABLES.some((table) => (applicant[table.source] || []).length > 0),
            tables: TABLES.filter((table) => (applicant[table.source] || []).length > 0).map((table) => {
                const records = applicant[table.source] || [];
                return {
                    key: applicant.apaId + '-' + table.key,
                    title: table.title + ' (' + records.length + ')',
                    icon: table.icon,
                    objectApiName: table.objectApiName,
                    columns: table.columns.map(([label]) => ({ key: label, label })),
                    rows: records.map((record, index) => ({
                        key: record.id || String(index),
                        recordId: record.id,
                        url: undefined,
                        cells: table.columns.map(([label, field, kind]) => ({ key: label, value: formatCell(record, field, kind), isLink: false })),
                        added: record.addedInPreInterview === true
                    }))
                };
            })
        };
    }

    // Same as the old Verify Docs screen: sets Interview_Stage__c = 'Post-Interview' (InterviewDocumentsV2Controller.moveToPostInterview),
    // then tells the parent ('movecomplete') to close the modal and refresh the list.
    async handleMoveToPreAward() {
        if (!this._recordId || this.isMoving) {
            return;
        }
        this.isMoving = true;
        try {
            await moveToPostInterview({ proposalId: this._recordId });
            this.dispatchEvent(new ShowToastEvent({ title: 'Moved to Pre-Award', message: 'Interview stage updated to Post-Interview.', variant: 'success' }));
            this.dispatchEvent(new CustomEvent('movecomplete'));
        } catch (error) {
            const message = (error && error.body && error.body.message) || (error && error.message) || 'Unable to move to Pre-Award.';
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message, variant: 'error' }));
        } finally {
            this.isMoving = false;
        }
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}