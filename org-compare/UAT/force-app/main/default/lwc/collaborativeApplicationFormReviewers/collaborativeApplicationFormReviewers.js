import { LightningElement, api } from 'lwc';
import getReviewers from '@salesforce/apex/CollaborativeApplicationFormController.getReviewers';

/*
 * 15. Reviewers - read-only staff view of Reviewers.jsx (MCG): Suggested_Reviewer__c
 * rows of type Suggest (potential) and Restrict (restricted).
 */
export default class CollaborativeApplicationFormReviewers extends LightningElement {
    @api heading = '15. Reviewers';
    _recordId;
    data;
    isLoading = false;
    error;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        if (value && value !== this._recordId) {
            this._recordId = value;
            this.load();
        }
    }

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            this.data = await getReviewers({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Reviewers.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    rows(list) {
        return (list || []).map((row, index) => ({
            key: row.recordId,
            number: index + 1,
            name: row.name,
            email: row.email,
            affiliation: row.affiliation,
            expertise: row.expertise,
            reason: row.reason
        }));
    }

    get potentialRows() {
        return this.rows(this.data?.potential);
    }

    get restrictedRows() {
        return this.rows(this.data?.restricted);
    }

    get noPotential() {
        return (this.data?.potential || []).length === 0;
    }

    get noRestricted() {
        return (this.data?.restricted || []).length === 0;
    }

    get wantsRestricted() {
        return this.data?.wantsRestricted === true;
    }

    get boxClass() {
        return 'car-checkbox' + (this.wantsRestricted ? ' car-checkbox_on' : '');
    }

    handleRetry() {
        this.load();
    }
}