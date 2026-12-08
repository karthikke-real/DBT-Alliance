import { LightningElement, api } from 'lwc';
import getCollaboration from '@salesforce/apex/CollaborativeApplicationFormController.getCollaboration';
import { toRichText } from 'c/cafUtils';

const TITLES_NEEDING_DOT = ['Dr', 'Mr', 'Ms', 'Mrs', 'Prof'];
const REQUIRED = ['Title', 'First Name', 'Last Name', 'Current Position', 'Organisation', 'Email Address'];

/*
 * 14. Collaboration - read-only staff view of MCGCollabration.jsx. Collaborators are
 * Additional_Partcipant__c rows with the Collaborator role.
 */
export default class CollaborativeApplicationFormCollaboration extends LightningElement {
    @api heading = '14. Collaboration';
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
            this.data = await getCollaboration({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Collaboration.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    get yesClass() {
        return 'cac-seg cac-seg_yes' + (this.data?.collaborates ? ' cac-seg_on' : '');
    }

    get noClass() {
        return 'cac-seg' + (this.data?.collaborates ? '' : ' cac-seg_on');
    }

    get yesSelected() {
        return this.data?.collaborates === true;
    }

    get noSelected() {
        return this.data?.collaborates === false;
    }

    get showCollaborators() {
        return this.data?.collaborates === true;
    }

    notificationStatus(contact) {
        if (!contact.notified) {
            return 'Not notified';
        }
        return contact.emailSent ? 'Email sent' : 'Notification requested; sending not confirmed';
    }

    get collaborators() {
        return (this.data?.collaborators || []).map((contact, index) => {
            const title = TITLES_NEEDING_DOT.includes(contact.title) ? contact.title + '.' : contact.title;
            const fields = [
                ['Title', title],
                ['First Name', contact.firstName],
                ['Last Name', contact.lastName],
                ['Current Position', contact.currentPosition],
                ['Organisation', contact.organisation],
                ['Email Address', contact.email],
                ['Nationality', contact.nationality],
                ['Gender', contact.gender],
                ['Department', contact.department],
                ['City/Town', contact.cityTown],
                ['District', contact.district],
                ['State', contact.state],
                ['Pincode', contact.pincode],
                ['Telephone No.', contact.telephone],
                ['Expertise', toRichText(contact.expertise)],
                [
                    'Years of experience as independent PI',
                    contact.yearsExperience === null || contact.yearsExperience === undefined ? '' : String(contact.yearsExperience)
                ]
            ];
            const sent = contact.notified && contact.emailSent;
            return {
                key: contact.recordId,
                heading: 'Collaborator ' + (index + 1),
                fields: fields.map(([label, value]) => ({
                    key: label,
                    label,
                    value,
                    required: REQUIRED.includes(label),
                    isRich: label === 'Expertise'
                })),
                extent: toRichText(contact.extentOfCollaboration),
                mta: toRichText(contact.mtaRequired),
                statusText: this.notificationStatus(contact),
                statusClass: 'cac-status' + (sent ? ' cac-status_sent' : ''),
                // View button: opens the collaborator's User Document link
                documentUrl: contact.documentUrl,
                hasDocument: !!contact.documentUrl
            };
        });
    }

    get noCollaborators() {
        return (this.data?.collaborators || []).length === 0;
    }

    handleRetry() {
        this.load();
    }
}