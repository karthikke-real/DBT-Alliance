import { LightningElement, api } from 'lwc';
import getCcgAttachments from '@salesforce/apex/CollaborativeApplicationFormController.getCcgAttachments';

// Labels mirror CCG_ATTACHMENTS / CDG_ATTACHMENTS (CCG|CDG/attachmentCategories.js).
const FELLOWSHIP_AWARD = {
    key: 'fellowshipAward',
    label: 'Sanction/award letter for mentored Postdoctoral Fellowship (Optional)'
};

const CATEGORIES = [
    {
        key: 'collaborator',
        label: 'Letter of support from the Collaborators confirming their support and access to any specialised sample source or access to cohort of study population as mentioned in the application.'
    },
    { key: 'consent', label: 'Draft Informed Consent form' }
];

const SALARY_LETTER_DESCRIPTION =
    'Letter of Support from the Host Institution confirming that your employment contract requires you to raise your salary from extramural funding.';

const toDocs = (list) => (list || []).map((doc) => ({ key: doc.recordId, name: doc.name, url: doc.url }));

/*
 * CCG / CDG 15. Attachments - read-only staff view of DocumentUploads.jsx with the
 * per-PI Host Institution Support Letters (PISalaryLetters.jsx).
 */
export default class CollaborativeCcgAttachments extends LightningElement {
    @api heading = '15. Attachments';
    @api scheme = 'ccg'; // ccg | cdg (cdg adds the fellowship award letter)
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
            this.data = await getCcgAttachments({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Attachments.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    get salaryLetterDescription() {
        return SALARY_LETTER_DESCRIPTION;
    }

    get piLetters() {
        return (this.data?.salaryLetters || []).map((pi) => {
            const docs = toDocs(pi.letters);
            return {
                key: pi.associationId,
                heading: pi.name + (pi.institution ? ' | ' + pi.institution : ''),
                docs,
                hasDocs: docs.length > 0,
                statusText: docs.length ? 'Uploaded' : pi.required ? 'Required - missing' : 'Not required',
                statusClass: 'cca-status ' + (docs.length ? 'cca-status_ok' : 'cca-status_warn'),
                retained: !pi.required && docs.length > 0
            };
        });
    }

    get hasPiLetters() {
        return this.piLetters.length > 0;
    }

    get noPiLetters() {
        return !this.hasPiLetters;
    }

    get legacyLetters() {
        return toDocs(this.data?.legacySalaryLetters);
    }

    get hasLegacyLetters() {
        return this.legacyLetters.length > 0;
    }

    get categories() {
        const list = String(this.scheme).toLowerCase() === 'cdg' ? [FELLOWSHIP_AWARD, ...CATEGORIES] : CATEGORIES;
        return list.map((category, index) => {
            const docs = toDocs(this.data?.[category.key]);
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