import { LightningElement, api } from 'lwc';
import getDataManagementPlan from '@salesforce/apex/CollaborativeApplicationFormController.getDataManagementPlan';

/*
 * 10. Data Management - read-only staff view of DataManagement.jsx (MCG).
 */
export default class CollaborativeApplicationFormDataManagement extends LightningElement {
    @api heading = '10. Data Management';
    _recordId;
    plan;
    loaded = false;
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
            this.plan = await getDataManagementPlan({ proposalId: this._recordId });
            this.loaded = true;
        } catch (e) {
            this.loaded = false;
            this.error = e?.body?.message || e?.message || 'Unable to load Data Management.';
        } finally {
            this.isLoading = false;
        }
    }

    handleRetry() {
        this.load();
    }
}