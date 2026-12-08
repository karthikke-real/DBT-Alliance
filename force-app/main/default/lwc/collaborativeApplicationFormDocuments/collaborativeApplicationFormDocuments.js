import { LightningElement, api } from 'lwc';
import getFinalDocuments from '@salesforce/apex/CollaborativeApplicationFormController.getFinalDocuments';

// Labels mirror MCGDocumentUploads.jsx.
const CATEGORIES = [
    { key: 'equipment', label: 'Quotation for Equipment (if worth more than ₹ 50 Lakhs)' },
    {
        key: 'salary',
        label: 'Letter of Support from the Host Institution confirming that your employment contract requires you to raise your salary from extramural funding, (if Team PI salary is requested)'
    },
    {
        key: 'collaborator',
        label: 'Letter of support from clinical Collaborator or collaborator providing access to any particular cohort or population'
    },
    { key: 'consent', label: 'Human participation informed consent form template' }
];

/*
 * 16. Document Uploads - read-only staff view of DocumentUploads.jsx (MCG).
 */
export default class CollaborativeApplicationFormDocuments extends LightningElement {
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
            this.data = await getFinalDocuments({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Document Uploads.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    get categories() {
        return CATEGORIES.map((category, index) => {
            const docs = (this.data?.[category.key] || []).map((doc) => ({
                key: doc.recordId,
                name: doc.name,
                url: doc.url
            }));
            return {
                key: category.key,
                heading: String.fromCharCode(97 + index) + '. ' + category.label,
                docs,
                hasDocs: docs.length > 0,
                multiple: docs.length > 1
            };
        });
    }

    handleRetry() {
        this.load();
    }
}